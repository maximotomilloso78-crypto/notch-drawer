import AppKit
import Combine
import SwiftUI

/// Puts a window into a layer of the screen that macOS draws above the Lock Screen.
///
/// This uses private parts of macOS, looked up while the app runs (the same trick as the
/// open-source SkyLightWindow project). If a macOS update removes them, nothing shows.
final class SkyLight {
    static let shared = SkyLight()

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let addWindows: AddWindows

    private init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let mainConnection = dlsym(library, "SLSMainConnectionID"),
              let spaceCreate = dlsym(library, "SLSSpaceCreate"),
              let setLevel = dlsym(library, "SLSSpaceSetAbsoluteLevel"),
              let showSpaces = dlsym(library, "SLSShowSpaces"),
              let addWindows = dlsym(library, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        connection = unsafeBitCast(mainConnection, to: MainConnection.self)()
        space = unsafeBitCast(spaceCreate, to: SpaceCreate.self)(connection, 1, 0)
        guard space != 0 else { return nil }
        // 400: the level macOS uses for notifications on the Lock Screen.
        _ = unsafeBitCast(setLevel, to: SpaceSetLevel.self)(connection, space, 400)
        _ = unsafeBitCast(showSpaces, to: ShowSpaces.self)(connection, [space] as CFArray)
        self.addWindows = unsafeBitCast(addWindows, to: AddWindows.self)
    }

    /// Returns macOS's answer: 0 means it worked.
    @discardableResult
    func show(_ window: NSWindow) -> Int32 {
        addWindows(connection, space, [window.windowNumber] as CFArray, 7)
    }
}


/// What the Lock Screen player shows above its card.
enum LockMode {
    case card, cover, lyrics
}

final class LockState: ObservableObject {
    @Published var mode: LockMode = .card
}

extension Animation {
    static let lockMorph = Animation.spring(response: 0.5, dampingFraction: 0.82)
}

/// While the Mac is locked and a song is on, shows a small player on the Lock Screen.
/// Opening the cover or the lyrics blurs the wallpaper behind it and lights it in the
/// album's colors; clicking anywhere else closes them. The windows only exist while showing.
final class LockScreenController {
    static let size = CGSize(width: 960, height: 440)

    private let model: NotchModel
    private let state = LockState()
    private var window: NotchPanel?
    private var backdrop: NotchPanel?
    private var locked = false
    private var previewing = false
    private var observers: [NSObjectProtocol] = []
    private var watchers: Set<AnyCancellable> = []

    init(model: NotchModel) {
        self.model = model
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) {
            [weak self] _ in self?.setLocked(true)
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) {
            [weak self] _ in self?.setLocked(false)
        })
        // A song starting or ending while locked, or the setting changing. (The title is set
        // again each time the player says anything, so only a real change counts.)
        model.media.$title.map { !$0.isEmpty }.removeDuplicates().map { _ in () }
            .merge(with: model.prefs.$lockScreenMusic.removeDuplicates().map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.update() }
            .store(in: &watchers)
        state.$mode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in self?.modeChanged(mode) }
            .store(in: &watchers)
    }

    deinit {
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
    }

    private func setLocked(_ value: Bool) {
        locked = value
        if value {
            state.mode = .card  // each time, start small
            model.media.refresh(askPermission: false)  // where the song is right now
        }
        update()
    }

    private func update() {
        let show = previewing || (locked && model.prefs.lockScreenMusic && model.media.hasTrack)
        if show { present() } else { dismiss() }
    }

    private var screenFrame: NSRect? { (NSScreen.screens.first ?? NSScreen.main)?.frame }

    private func present() {
        // Already up: leave it be, so a click or drag in progress isn't cut off.
        if let window, window.isVisible { return }
        let window = self.window ?? makeWindow(size: Self.size, level: Int(Int32.max) - 2,
                                               content: LockScreenPlayer(media: model.media, state: state))
        self.window = window
        if let frame = screenFrame {
            window.setFrame(NSRect(x: frame.midX - Self.size.width / 2, y: frame.minY + frame.height * 0.25,
                                   width: Self.size.width, height: Self.size.height), display: true)
        }
        SkyLight.shared?.show(window)
        window.orderFrontRegardless()
        setBackdrop(state.mode != .card)
    }

    private func dismiss() {
        guard window != nil || backdrop != nil else { return }
        window?.orderOut(nil)
        window = nil
        backdrop?.orderOut(nil)
        backdrop = nil
        if state.mode != .card { state.mode = .card }
        Memory.trimSoon()
    }

    private func modeChanged(_ mode: LockMode) {
        let media = model.media
        if mode == .lyrics {
            media.lyricsWanted = true
            media.loadLyricsIfNeeded()
        } else {
            media.lyricsWanted = model.showLyrics
        }
        if window != nil { setBackdrop(mode != .card) }
    }

    /// The blurred, album-lit wallpaper behind the big cover and the lyrics. Fades in and out.
    private func setBackdrop(_ visible: Bool) {
        if visible {
            let fresh = backdrop == nil
            let backdrop = self.backdrop ?? makeWindow(size: screenFrame?.size ?? Self.size, level: Int(Int32.max) - 3,
                                                       content: LockBackdrop(media: model.media) { [weak self] in
                                                           withAnimation(.lockMorph) { self?.state.mode = .card }
                                                       })
            self.backdrop = backdrop
            guard fresh || backdrop.alphaValue < 1 else { return }
            if let frame = screenFrame { backdrop.setFrame(frame, display: true) }
            if fresh { backdrop.alphaValue = 0 }
            SkyLight.shared?.show(backdrop)
            backdrop.orderFrontRegardless()
            window?.orderFrontRegardless()  // the player stays on top
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.45
                backdrop.animator().alphaValue = 1
            }
        } else if let backdrop {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.35
                backdrop.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, self.state.mode == .card, self.backdrop === backdrop else { return }
                backdrop.orderOut(nil)
                self.backdrop = nil
            })
        }
    }

    private func makeWindow<Content: View>(size: CGSize, level: Int, content: Content) -> NotchPanel {
        let window = NotchPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.canBecomeVisibleWithoutLogin = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.level = NSWindow.Level(rawValue: level)
        let host = FirstClickHostingView(rootView: content)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        window.contentView = host
        return window
    }

    /// Shows the player for a few seconds as if the Mac were locked, to check how it looks.
    func preview(seconds: TimeInterval, mode: LockMode = .card, snapshot: URL?) {
        previewing = true
        model.media.refresh(askPermission: true)
        update()
        if let window {
            let answer = SkyLight.shared.map { "\($0.show(window))" } ?? "unavailable"
            FileHandle.standardError.write(Data("lock preview: SkyLight answer \(answer), window \(window.windowNumber)\n".utf8))
        }
        if mode != .card {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                withAnimation(.lockMorph) { self?.state.mode = mode }
            }
        }
        if let snapshot {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let view = self?.window?.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: snapshot)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.previewing = false
            self?.update()
        }
    }
}

// MARK: - The player

/// Sizes of the open player.
enum LockLayout {
    static let cover: CGFloat = 280
    static let card: CGFloat = 340
    static let lyricsWidth: CGFloat = 460
    static let gap: CGFloat = 56
    static let column: CGFloat = 430  // cover + space + card
}

/// The whole screen in the album's colors, with the date and time on top (macOS's own clock
/// is underneath). It's still, so it costs macOS almost nothing to show.
struct LockBackdrop: View {
    @ObservedObject var media: MediaController
    var date: Date? = nil
    let close: () -> Void

    var body: some View {
        let colors = media.palette.isEmpty ? [media.tint ?? NSColor(white: 0.5, alpha: 1)] : media.palette
        ZStack {
            Color(nsColor: Self.base(colors[0]))
            Aurora(colors: colors, intensity: 0.5, moving: false)
            RadialGradient(colors: [Color(nsColor: colors[0]).opacity(0.28), .clear],
                           center: UnitPoint(x: 0.5, y: 0.55), startRadius: 0, endRadius: 520)
            LinearGradient(colors: [.clear, .black.opacity(0.3)], startPoint: .center, endPoint: .bottom)
            LockClock(tint: colors[0], fixed: date)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .animation(.easeInOut(duration: 1.2), value: media.palette)
    }

    /// The album's main color, deep and dark enough for white text.
    static func base(_ color: NSColor) -> NSColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        (color.usingColorSpace(.sRGB) ?? color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(0.9, s * 0.9), brightness: 0.3, alpha: 1)
    }
}

/// The date and the time, drawn where macOS draws its own Lock Screen clock, the same size
/// and in the same words, so one fades into the other without a jump. Lightly tinted by the album.
struct LockClock: View {
    let tint: NSColor
    var fixed: Date? = nil

    /// macOS's clock on a MacBook, measured from the top of the screen.
    private static let dateMiddle: CGFloat = 106
    private static let digitsTop: CGFloat = 137
    private static let dateFont = NSFont.systemFont(ofSize: 26, weight: .semibold)
    private static let timeFont = NSFont.systemFont(ofSize: 132, weight: .semibold)

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = fixed ?? context.date
            ZStack(alignment: .top) {
                Text(Self.dateText.string(from: now))
                    .font(Font(Self.dateFont))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.top, Self.dateMiddle - Self.dateFont.ascender + Self.dateFont.capHeight / 2)
                Text(Self.timeText.string(from: now))
                    .font(Font(Self.timeFont))
                    .tracking(-3)
                    .foregroundStyle(Color(nsColor: Self.light(tint)))
                    .padding(.top, Self.digitsTop - Self.timeFont.ascender + Self.timeFont.capHeight)
            }
            .fixedSize()
            .shadow(color: .black.opacity(0.15), radius: 12)
        }
    }

    /// "4:09" in a 12-hour region, "16:09" in a 24-hour one, never with AM or PM.
    private static let timeText: DateFormatter = {
        let pattern = (DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current) ?? "h:mm")
            .replacingOccurrences(of: "a", with: "")
            .trimmingCharacters(in: .whitespaces)
        let formatter = DateFormatter()
        formatter.dateFormat = pattern
        return formatter
    }()

    /// "Sun Dec 20", without the comma, like the Lock Screen.
    private static let dateText: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = (DateFormatter.dateFormat(fromTemplate: "EEEMMMd", options: 0, locale: .current) ?? "EEE MMM d")
            .replacingOccurrences(of: ",", with: "")
        return formatter
    }()

    /// Mostly white, with a little of the album's color.
    static func light(_ color: NSColor) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color
        return NSColor(srgbRed: 0.72 + 0.28 * c.redComponent, green: 0.72 + 0.28 * c.greenComponent,
                       blue: 0.72 + 0.28 * c.blueComponent, alpha: 0.92)
    }
}

/// The player on the Lock Screen. Closed, it's a small frosted card. Click the cover button
/// (or the small cover) and the cover rises out of the card as a row of bars that merge into
/// it, while the screen turns the album's colors. The lyrics button slides the cover to the
/// left and brings the lyrics in beside it.
struct LockScreenPlayer: View {
    @ObservedObject var media: MediaController
    @ObservedObject var state: LockState
    /// For still pictures: how far the cover has risen (0 to 1).
    var reveal: Double? = nil
    /// For still pictures: how far the lyrics have come in (0 to 1).
    var lyricsReveal: Double? = nil
    @Environment(\.isStill) private var isStill
    /// The big cover stays on screen while it sinks back into the card.
    @State private var coverShown = false
    @State private var rise: Double = 0

    private var accent: Color { Color(nsColor: media.palette.first ?? media.tint ?? .white) }
    private var accent2: Color { Color(nsColor: media.palette.dropFirst().first ?? media.tint ?? .white) }
    private var expanded: Bool { state.mode != .card }
    private var showsCover: Bool { isStill ? expanded : coverShown }

    var body: some View {
        HStack(alignment: .bottom, spacing: LockLayout.gap) {
            if media.hasTrack {
                VStack(spacing: 22) {
                    if showsCover {
                        bigCover
                    }
                    card
                }
                if state.mode == .lyrics {
                    LockLyrics(media: media)
                        .frame(width: LockLayout.lyricsWidth, height: LockLayout.column)
                        .modifier(StillFade(amount: lyricsReveal))
                        .transition(.asymmetric(
                            insertion: .blur(16).combined(with: .opacity).combined(with: .offset(x: 40))
                                .animation(.easeOut(duration: 0.55).delay(0.12)),
                            removal: .blur(10).combined(with: .opacity).animation(.easeIn(duration: 0.2))))
                }
            }
        }
        .frame(width: LockScreenController.size.width, height: LockScreenController.size.height, alignment: .bottom)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.8), value: media.palette)
        .onAppear {
            if expanded { coverShown = true; rise = 1 }
        }
        .onChange(of: expanded) { _, open in
            if open { raiseCover() } else { lowerCover() }
        }
    }

    private var bigCover: some View {
        CoverImage(image: media.artwork)
            .frame(width: LockLayout.cover, height: LockLayout.cover)
            .modifier(PillReveal(progress: isStill ? (reveal ?? 1) : rise))
            .contentShape(Rectangle())
            .onTapGesture { set(.card) }
            .help("Put the cover away")
            .transition(.identity)
    }

    /// The cover goes in as flat bars first, and rises on the next frame, so the animation
    /// starts right away (an animated transition here sat still for a second first).
    private func raiseCover() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            if !coverShown { rise = 0 }
            coverShown = true
        }
        DispatchQueue.main.async {
            guard expanded else { return }
            withAnimation(.timingCurve(0.2, 0.85, 0.25, 1, duration: 0.85)) { rise = 1 }
        }
    }

    /// The bars sink back into the card, then the cover goes.
    private func lowerCover() {
        withAnimation(.easeIn(duration: 0.3)) {
            rise = 0
        } completion: {
            if !expanded { coverShown = false }
        }
    }

    /// The cover button opens or closes everything; the lyrics button flips between the
    /// lyrics and the plain cover.
    private func set(_ mode: LockMode) {
        let next: LockMode
        switch mode {
        case .card: next = .card
        case .cover: next = expanded ? .card : .cover
        case .lyrics: next = state.mode == .lyrics ? .cover : .lyrics
        }
        withAnimation(.lockMorph) { state.mode = next }
    }

    private var card: some View {
        VStack(spacing: 9) {
            HStack(spacing: 11) {
                if !expanded {
                    Button { set(.cover) } label: {
                        CoverImage(image: media.artwork)
                            .frame(width: 42, height: 42)
                    }
                    .buttonStyle(PressStyle())
                    .help("Show the cover")
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(media.title)
                        .font(.system(size: 13.5, weight: .bold))
                        .lineLimit(1)
                    Text(media.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Style.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                // No moving bars here: over the frosted glass, every frame of them costs macOS
                // a lot of drawing. The player's icon says where the music comes from instead.
                if let url = media.app?.appURL {
                    Image(nsImage: Icons.icon(for: url))
                        .resizable()
                        .frame(width: 18, height: 18)
                        .opacity(0.9)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 2)
                }
            }
            .frame(height: 42)
            PlaybackBar(media: media, timesUnderBar: true) {
                toggle(.cover, on: expanded, icon: "photo.fill", help: expanded ? "Put the cover away" : "Show the cover")
            } trailing: {
                toggle(.lyrics, on: state.mode == .lyrics, icon: "quote.bubble.fill",
                       help: state.mode == .lyrics ? "Hide lyrics" : "Show lyrics")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 9)
        .frame(width: LockLayout.card)
        .background { glass }
    }

    private func toggle(_ mode: LockMode, on: Bool, icon: String, help: String) -> some View {
        Button { set(mode) } label: {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 28, height: 22)
                .background(Capsule().fill(on ? Color.white.opacity(0.92) : Style.fill))
                .foregroundStyle(on ? Color.black : Style.secondary)
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .help(help)
    }

    @ViewBuilder private var glass: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        ZStack {
            if isStill {
                shape.fill(Color(white: 0.15).opacity(0.62))
            } else {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.black.opacity(0.16))
            }
            shape.fill(LinearGradient(colors: [accent.opacity(0.24), accent2.opacity(0.06)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.3), Color.white.opacity(0.06)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.25), radius: 22, y: 10)
    }
}

// MARK: - The cover rising out of the card

/// Shows the cover through a row of rounded bars: at 0 they're short and narrow, sitting on
/// the card like the bars of an equalizer; they grow up, widen and merge into the whole cover at 1.
struct PillReveal: ViewModifier, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask(PillsShape(progress: progress))
            .opacity(min(1, progress * 5))
    }
}

struct PillsShape: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// How tall each bar gets while it's still a bar, like a frozen equalizer.
    private static let heights: [Double] = [0.5, 0.78, 0.62, 1, 0.7, 0.86, 0.56]

    func path(in rect: CGRect) -> Path {
        guard progress < 1 else { return Path(rect) }
        let count = Self.heights.count
        let slot = rect.width / CGFloat(count)
        var path = Path()
        for i in 0..<count {
            // The middle bars go first; the outer ones follow a moment later.
            let fromMiddle = abs(Double(i) - Double(count - 1) / 2) / (Double(count - 1) / 2)
            let local = Self.clamp((progress - 0.14 * fromMiddle) / 0.86)
            let rise = Self.ease(Self.clamp(local / 0.62))
            let merge = Self.ease(Self.clamp((local - 0.5) / 0.5))
            let barHeight = Self.heights[i] + (1 - Self.heights[i]) * merge
            let height = rect.height * CGFloat((0.1 + 0.9 * rise) * barHeight)
            let width = slot * CGFloat(0.6 + 0.4 * merge) + (merge > 0.98 ? 1 : 0)
            let radius = (width / 2) * CGFloat(1 - merge)
            let frame = CGRect(x: rect.minX + slot * CGFloat(i) + (slot - width) / 2, y: rect.maxY - height,
                               width: width, height: height)
            path.addRoundedRect(in: frame, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        }
        return path
    }

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}

// MARK: - Covers and lyrics

/// A cover that fills whatever space it's given, its corners rounder as it grows.
struct CoverImage: View {
    let image: NSImage?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Style.fill
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.36, weight: .semibold))
                        .foregroundStyle(Style.tertiary)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: min(24, max(9, side * 0.085)), style: .continuous))
        }
    }
}

/// Lyrics beside the cover: big, left-aligned, long lines wrapping. The line being sung is
/// bright and in focus; the ones still to come wait softly out of focus.
struct LockLyrics: View {
    @ObservedObject var media: MediaController

    var body: some View {
        Group {
            switch media.lyrics {
            case .idle, .loading:
                message("Finding lyrics…")
            case .missing:
                message("No lyrics for this song")
            case .plain(let lines):
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lines.prefix(9).enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .synced(let lines):
                FlowingLyrics(lines: lines, media: media, width: LockLayout.lyricsWidth)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                     .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(Color.white.opacity(0.55))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Synced lyrics whose lines may wrap: each line's height is measured once, so the strip
/// can slide by exactly the right amount as the song goes on.
struct FlowingLyrics: View {
    let lines: [LyricLine]
    @ObservedObject var media: MediaController
    let width: CGFloat
    var fontSize: CGFloat = 25
    var spacing: CGFloat = 16

    var body: some View {
        let heights = LyricMetrics.heights(of: lines.map(\.text), width: width, fontSize: fontSize)
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let now = media.position(at: context.date) + 0.2
            let current = lines.lastIndex(where: { $0.time <= now }) ?? -1
            let focus = max(current, 0)
            let above = heights.prefix(focus).reduce(0) { $0 + $1 + spacing }
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        let distance = i - focus
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: fontSize, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: width, height: heights[i], alignment: .leading)
                            .foregroundStyle(Color.white.opacity(i == current ? 1 : (distance < 0 ? 0.32 : 0.45)))
                            .blur(radius: i == current ? 0 : min(4, CGFloat(abs(distance)) * (distance < 0 ? 0.7 : 1.1)))
                            .scaleEffect(i == current ? 1 : 0.97, anchor: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { media.seek(to: line.time) }
                    }
                }
                .offset(y: geo.size.height * 0.4 - above - heights[focus] / 2)
                .animation(.spring(response: 0.7, dampingFraction: 0.86), value: current)
            }
            .clipped()
        }
    }
}

/// Measures how tall each lyric line is when wrapped, once per song.
enum LyricMetrics {
    private static var cache: [String: [CGFloat]] = [:]

    static func heights(of texts: [String], width: CGFloat, fontSize: CGFloat) -> [CGFloat] {
        let key = "\(width)|\(fontSize)|\(texts.count)|\(texts.first ?? "")|\(texts.last ?? "")"
        if let known = cache[key] { return known }
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let measured = texts.map { text -> CGFloat in
            let string = NSAttributedString(string: text.isEmpty ? "♪" : text, attributes: [.font: font])
            let box = string.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading])
            return ceil(box.height) + 2
        }
        if cache.count > 6 { cache.removeAll() }
        cache[key] = measured
        return measured
    }
}

/// In still pictures, a step of the lyrics coming in: blurred, faded and further right at 0.
private struct StillFade: ViewModifier {
    let amount: Double?

    func body(content: Content) -> some View {
        if let amount {
            content
                .opacity(amount)
                .blur(radius: (1 - amount) * 16)
                .offset(x: (1 - amount) * 40)
        } else {
            content
        }
    }
}
