import AppKit
import Combine
import SwiftUI

/// A panel that can take clicks without bringing the app to the front.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Stay at the very top of the screen, over the menu bar, where macOS would normally push windows down.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Buttons react to the first click even though the app is in the background.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// An invisible patch over the closed notch (and the bubble beside it). It only hears the
/// pointer while the pointer is on it, so the app sleeps while you use the rest of the screen.
final class SensorView: NSView {
    var onHover: (Bool) -> Void = { _ in }
    var onClick: () -> Void = {}
    var onDragEnter: () -> Void = {}
    var onDrop: ([URL]) -> Void = { _ in }
    private var area: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.01).cgColor  // can't be seen, but catches the pointer
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        self.area = area
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
    override func mouseDown(with event: NSEvent) { onClick() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragEnter()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        onDrop(urls)
        return !urls.isEmpty
    }
}

/// Places the drawer over the notch, and opens and closes it as the pointer comes and goes.
///
/// The drawer window is a fixed, transparent rectangle at the top of the screen. While it's
/// closed it ignores the mouse, so the menu bar under it works as usual, and a small sensor
/// window sits on the notch itself to notice the pointer or dragged files arriving. While the
/// drawer is open, a slow timer checks whether the pointer has left, and two-finger sideways
/// swipes switch pages.
final class NotchController {
    let model: NotchModel

    private var panel: NotchPanel!
    private var sensor: NotchPanel!
    private var midX: CGFloat = 0
    private var topY: CGFloat = 0
    private var scrollMonitor: Any?
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var pendingOpen: DispatchWorkItem?
    private var outsideSince: Date?
    private var holdUntil: Date?
    private var openedByDrag = false
    private var swipeTotal: CGFloat = 0
    private var swipeUsed = false
    private var watchers: Set<AnyCancellable> = []

    static let windowSize = CGSize(width: 1100, height: 300)

    init(model: NotchModel) {
        self.model = model
        buildPanel()
        buildSensor()
        reposition()
        // The sensor follows the notch as it widens for music, a battery flash or a bubble.
        Publishers.MergeMany(model.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                             model.media.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                             model.timer.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
                             model.prefs.objectWillChange.map { _ in () }.eraseToAnyPublisher())
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.placeSensor() }
            .store(in: &watchers)
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.model.isOpen, event.window === self.panel else { return event }
            return self.handleScroll(event) ? nil : event
        }
        let tick = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.model.tick() }
        tick.tolerance = 15
        RunLoop.main.add(tick, forMode: .common)
        tickTimer = tick
        model.tick()
    }

    deinit {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
    }

    private func buildPanel() {
        let panel = NotchPanel(
            contentRect: NSRect(origin: .zero, size: Self.windowSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)  // above the menu bar
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none

        let root = NotchRootView(model: model, media: model.media, prefs: model.prefs, timer: model.timer)
        let host = FirstClickHostingView(rootView: root)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: Self.windowSize)
        panel.contentView = host
        self.panel = panel
    }

    private func buildSensor() {
        let sensor = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        sensor.isOpaque = false
        sensor.backgroundColor = .clear
        sensor.hasShadow = false
        sensor.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        sensor.isMovable = false
        sensor.hidesOnDeactivate = false
        sensor.animationBehavior = .none
        sensor.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)  // just above the drawer
        sensor.ignoresMouseEvents = false
        let view = SensorView(frame: sensor.contentLayoutRect)
        view.autoresizingMask = [.width, .height]
        view.onHover = { [weak self] inside in
            guard let self else { return }
            if inside { self.scheduleOpen() } else { self.cancelOpen() }
        }
        view.onClick = { [weak self] in self?.open(page: self?.pageUnderPointer) }
        view.onDragEnter = { [weak self] in self?.open(page: .files, byDrag: true) }
        view.onDrop = { [weak self] urls in self?.model.tray.add(urls) }
        sensor.contentView = view
        self.sensor = sensor
    }

    /// Puts the window over the notch of the built-in screen (or the top middle of the main screen).
    func reposition() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        else { return }
        let frame = screen.frame
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            // These areas may be given relative to the screen or in global coordinates.
            let base = left.minX == frame.minX ? 0 : frame.minX
            model.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            midX = base + (left.maxX + right.minX) / 2
        } else {
            model.notch = CGSize(width: 185, height: max(24, NSStatusBar.system.thickness))
            midX = frame.midX
        }
        topY = frame.maxY
        let width = min(Self.windowSize.width, frame.width)
        panel.setFrame(NSRect(x: midX - width / 2, y: topY - Self.windowSize.height,
                              width: width, height: Self.windowSize.height), display: true)
        panel.orderFrontRegardless()
        placeSensor()
    }

    /// Covers the closed notch and its bubble; steps aside while the drawer is open.
    private func placeSensor() {
        guard !model.isOpen else {
            if sensor.isVisible { sensor.orderOut(nil) }
            return
        }
        var zone = rect(for: model.closedSize).insetBy(dx: -6, dy: 0)
        zone.size.height += 4  // reach past the top edge, where the pointer stops
        if let pill = pillZone { zone = zone.union(pill) }
        if sensor.frame != zone { sensor.setFrame(zone, display: false) }
        if !sensor.isVisible { sensor.orderFrontRegardless() }
    }

    // MARK: Where things are, in screen coordinates

    private func rect(for size: CGSize) -> CGRect {
        CGRect(x: midX - size.width / 2, y: topY - size.height, width: size.width, height: size.height)
    }

    /// The bubble beside the notch (timer or class reminder).
    private var pillZone: CGRect? {
        guard let pill = model.pill else { return nil }
        let center = midX + model.pillOffset(pill)
        return CGRect(x: center - pill.width / 2 - 4, y: topY - model.notch.height,
                      width: pill.width + 8, height: model.notch.height + 4)
    }

    /// Pointing at the bubble opens its page; pointing at the notch opens the last one.
    private var pageUnderPointer: Page? {
        guard let pill = model.pill, pillZone?.contains(NSEvent.mouseLocation) == true else { return nil }
        return pill.page
    }

    // MARK: Opening

    /// Opens after a short pause, so passing through on the way to the menu bar doesn't trigger it.
    private func scheduleOpen() {
        guard pendingOpen == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingOpen = nil
            if self.sensor.frame.contains(NSEvent.mouseLocation) {
                self.open(page: self.pageUnderPointer)
            }
        }
        pendingOpen = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func cancelOpen() {
        pendingOpen?.cancel()
        pendingOpen = nil
    }

    func open(page: Page? = nil, byDrag: Bool = false, holdFor seconds: TimeInterval? = nil) {
        cancelOpen()
        openedByDrag = byDrag
        holdUntil = seconds.map { Date().addingTimeInterval($0) }
        outsideSince = nil
        if model.isOpen {
            if let page { withAnimation(.page) { model.go(to: page) } }
            return
        }
        model.willOpen(to: page)
        panel.ignoresMouseEvents = false
        model.isOpen = true
        sensor.orderOut(nil)
        if model.prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        startPolling()
    }

    func close() {
        guard model.isOpen else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        openedByDrag = false
        holdUntil = nil
        model.isOpen = false
        model.didClose()
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow {
            // Hand the keyboard back to the app you were using.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        placeSensor()
    }

    /// Saves what the window currently shows (only its own content, no screen recording needed).
    func snapshot(to url: URL) {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: Swiping between pages

    /// Two-finger sideways swipes on the trackpad turn the page. Returns true when it used the event.
    private func handleScroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        // A long Files shelf scrolls sideways itself.
        if model.page == .files && model.tray.files.count > FilesPage.maxTiles { return false }
        if event.phase == .began || event.phase == .mayBegin {
            swipeTotal = 0
            swipeUsed = false
        }
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        if !event.momentumPhase.isEmpty { return sideways }  // swallow the glide after a swipe
        guard sideways || swipeTotal != 0 else { return false }
        swipeTotal += event.scrollingDeltaX
        if !swipeUsed, abs(swipeTotal) > 40 {
            swipeUsed = true
            withAnimation(.page) { model.step(swipeTotal < 0 ? 1 : -1) }
        }
        if event.phase == .ended || event.phase == .cancelled {
            swipeTotal = 0
            swipeUsed = false
        }
        return true
    }

    // MARK: Closing

    private func startPolling() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 12, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func poll() {
        if let holdUntil, Date() < holdUntil { return }
        let point = NSEvent.mouseLocation
        let inside = rect(for: model.openSize).insetBy(dx: -14, dy: -14).contains(point) || model.dropTargeted
        if inside {
            outsideSince = nil
            return
        }
        // A button is held outside the drawer: probably dragging a file out of the shelf or
        // scrubbing the song. Wait for it to land. (Files dragged *in* and then away close it right away.)
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        if pressed && !openedByDrag {
            outsideSince = nil
            return
        }
        let now = Date()
        if outsideSince == nil { outsideSince = now }
        if let since = outsideSince, now.timeIntervalSince(since) > (openedByDrag ? 0.15 : 0.3) {
            close()
        }
    }
}
