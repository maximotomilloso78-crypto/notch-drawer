import Combine
import SwiftUI

/// The drawer shows one page at a time.
enum Page: String, CaseIterable, Identifiable {
    case music, schedule, timer, mirror, files

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: return "Music"
        case .schedule: return "Schedule"
        case .timer: return "Timer"
        case .mirror: return "Mirror"
        case .files: return "Files"
        }
    }
}

/// A little bubble beside the closed notch.
enum Pill: Equatable {
    case timer
    case timerDone
    case classSoon(UpNext)

    /// Where hovering over it takes you.
    var page: Page {
        switch self {
        case .timer, .timerDone: return .timer
        case .classSoon: return .schedule
        }
    }

    var width: CGFloat {
        switch self {
        case .timer: return 78
        case .timerDone: return 96
        case .classSoon: return 118
        }
    }
}

/// What the drawer shows and how big it is.
final class NotchModel: ObservableObject {
    @Published var isOpen = false
    @Published var page: Page = .music
    /// +1 when moving to a page on the right, -1 to the left (for the slide).
    @Published var direction: CGFloat = 1
    /// The notch cut-out, or a stand-in on screens without one.
    @Published var notch = CGSize(width: 185, height: 32)
    @Published var hasTimetable = false
    @Published var plan: DayPlan?
    /// A class starting in the next 10 minutes.
    @Published var classSoon: UpNext?
    /// Files are being dragged over the open drawer.
    @Published var dropTargeted = false
    /// Shown for a moment beside the closed notch: just plugged in, or the battery is low.
    @Published var power: PowerFlash?
    /// A new song just started: its name shows under the notch for a moment.
    @Published var peek = false
    @Published var showLyrics = false {
        didSet {
            media.lyricsWanted = showLyrics
            if showLyrics { media.loadLyricsIfNeeded() }
        }
    }

    let prefs: Preferences
    let media: MediaController
    let tray: TrayStore
    let camera: CameraController
    let timer: TimerModel
    var openSettings: () -> Void = {}
    private var powerHide: DispatchWorkItem?
    private var peekHide: DispatchWorkItem?
    private var watchers: Set<AnyCancellable> = []

    static let width: CGFloat = 460
    static let contentHeight: CGFloat = 92
    static let lyricsHeight: CGFloat = 104
    static let padding: CGFloat = 16
    static let gap: CGFloat = 6
    static let bottomInset: CGFloat = 14
    /// How far the "now playing" strip reaches past each side of the notch.
    static let liveSide: CGFloat = 38
    /// The same, for the battery when you plug in.
    static let powerSide: CGFloat = 48
    static let pillHeight: CGFloat = 22
    /// How far the notch reaches down to show a new song's name.
    static let peekHeight: CGFloat = 30
    static let pillGap: CGFloat = 8

    init(prefs: Preferences, media: MediaController, tray: TrayStore, camera: CameraController, timer: TimerModel) {
        self.prefs = prefs
        self.media = media
        self.tray = tray
        self.camera = camera
        self.timer = timer
        hasTimetable = TimetableReader.isAvailable
        // Read once the player's whole update has landed, so "is it playing" is current.
        media.$title
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] title in self?.songChanged(title) }
            .store(in: &watchers)
    }

    var pages: [Page] {
        var list: [Page] = []
        if prefs.showMusic { list.append(.music) }
        if prefs.showSchedule && hasTimetable { list.append(.schedule) }
        if prefs.showTimer { list.append(.timer) }
        if prefs.showMirror { list.append(.mirror) }
        list.append(.files)
        return list
    }

    var lyricsVisible: Bool { page == .music && showLyrics && media.hasTrack && !media.blocked }

    var openSize: CGSize {
        CGSize(width: Self.width,
               height: notch.height + Self.gap + Self.contentHeight + (lyricsVisible ? Self.lyricsHeight : 0) + Self.bottomInset)
    }

    var showsLiveActivity: Bool {
        prefs.showLiveActivity && media.hasTrack && media.isPlaying
    }

    var closedSize: CGSize {
        if power != nil { return CGSize(width: notch.width + Self.powerSide * 2, height: notch.height) }
        if peek { return CGSize(width: notch.width + Self.liveSide * 2 + 24, height: notch.height + Self.peekHeight) }
        return showsLiveActivity ? CGSize(width: notch.width + Self.liveSide * 2, height: notch.height) : notch
    }

    var currentSize: CGSize { isOpen ? openSize : closedSize }

    var pill: Pill? {
        if timer.finishedAt != nil { return .timerDone }
        if timer.isActive { return .timer }
        if prefs.classReminder, let classSoon { return .classSoon(classSoon) }
        return nil
    }

    /// From the middle of the notch to the middle of the bubble.
    func pillOffset(_ pill: Pill) -> CGFloat {
        closedSize.width / 2 + Self.pillGap + pill.width / 2
    }

    // MARK: Pages

    func go(to target: Page) {
        let list = pages
        guard target != page, let to = list.firstIndex(of: target) else { return }
        direction = (list.firstIndex(of: page) ?? 0) < to ? 1 : -1
        page = target
    }

    func step(_ delta: Int) {
        let list = pages
        guard let i = list.firstIndex(of: page) else {
            page = list.first ?? .files
            return
        }
        let j = i + delta
        guard list.indices.contains(j) else { return }
        direction = delta > 0 ? 1 : -1
        page = list[j]
    }

    // MARK: Opening and closing

    /// Fresh data each time the drawer opens.
    func willOpen(to requested: Page?) {
        hidePeek()
        hasTimetable = TimetableReader.isAvailable
        plan = hasTimetable ? TimetableReader.plan() : nil
        tray.prune()
        if timer.finishedAt != nil {
            timer.dismissFinished()
            page = .timer
        } else if let requested {
            page = requested
        }
        // The mirror turns the camera on, so the drawer never opens straight onto it by itself.
        if !pages.contains(page) || (page == .mirror && requested != .mirror) {
            page = pages.first ?? .files
        }
        if prefs.showMusic { media.refresh(askPermission: true) }
    }

    func didClose() {
        camera.stop()
        dropTargeted = false
        Memory.trimSoon()
    }

    // MARK: New song

    private func songChanged(_ title: String) {
        guard !title.isEmpty, !isOpen, prefs.songPeek, media.isPlaying else { return }
        peek = true
        peekHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.hidePeek() }
        peekHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4, execute: hide)
    }

    func hidePeek() {
        peekHide?.cancel()
        peekHide = nil
        if peek { peek = false }
    }

    // MARK: Battery

    /// Plugging in shows the charge for a moment; so does the battery dropping to 20, 10 and 5 %.
    func powerChanged(to new: PowerState, from old: PowerState) {
        guard prefs.powerAlerts else { return }
        let flash = PowerFlash(percent: new.percent, charging: new.charging, pluggedIn: new.onAC)
        if new.onAC && !old.onAC {
            showPower(flash, for: 3.2)
        } else if power != nil {
            // Already showing: keep it current (charging often starts a moment after plugging in).
            if new.onAC == power?.pluggedIn { power = flash } else { hidePower() }
        } else if !new.onAC, [20, 10, 5].contains(where: { new.percent <= $0 && old.percent > $0 }) {
            showPower(flash, for: 4.5)
        }
    }

    func showPower(_ flash: PowerFlash, for seconds: TimeInterval) {
        power = flash
        powerHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.hidePower() }
        powerHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: hide)
    }

    private func hidePower() {
        powerHide?.cancel()
        powerHide = nil
        power = nil
    }

    /// Checks every so often whether a class is about to start.
    func tick(now: Date = Date()) {
        hasTimetable = TimetableReader.isAvailable
        var soon: UpNext?
        if prefs.classReminder, hasTimetable, let next = TimetableReader.next(after: now), !next.isLive(at: now) {
            let minutes = next.start.timeIntervalSince(now) / 60
            if minutes > 0 && minutes <= 10 { soon = next }
        }
        if soon != classSoon { classSoon = soon }
    }
}
