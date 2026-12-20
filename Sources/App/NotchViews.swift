import SwiftUI
import UniformTypeIdentifiers

extension Animation {
    static let drawerOpen = Animation.spring(response: 0.42, dampingFraction: 0.8)
    static let drawerClose = Animation.spring(response: 0.34, dampingFraction: 0.92)
    static let page = Animation.spring(response: 0.36, dampingFraction: 0.86)
}

enum Style {
    static let fill = Color.white.opacity(0.07)
    static let fillHover = Color.white.opacity(0.13)
    static let line = Color.white.opacity(0.12)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.32)
    static let timer = Color(red: 1.0, green: 0.62, blue: 0.2)
    static let airDrop = Color(red: 0.35, green: 0.65, blue: 1)
    static let now = Color(red: 1, green: 0.27, blue: 0.23)
    static let charge = Color(red: 0.2, green: 0.86, blue: 0.4)
}

/// True when drawing still images for the README, where AppKit-backed views can't be captured.
private struct StillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var isStill: Bool {
        get { self[StillKey.self] }
        set { self[StillKey.self] = newValue }
    }
}

/// Accepts dropped files (left out of still images, which can't draw drop zones).
private struct FileDrop: ViewModifier {
    let isTargeted: Binding<Bool>
    let perform: ([NSItemProvider]) -> Bool
    @Environment(\.isStill) private var isStill

    func body(content: Content) -> some View {
        if isStill {
            content
        } else {
            content.onDrop(of: [.fileURL], isTargeted: isTargeted, perform: perform)
        }
    }
}

extension View {
    func fileDrop(isTargeted: Binding<Bool>, perform: @escaping ([NSItemProvider]) -> Bool) -> some View {
        modifier(FileDrop(isTargeted: isTargeted, perform: perform))
    }
}

/// The notch outline: square top corners that curve out into the menu bar, rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = topRadius
        let b = max(0, min(bottomRadius, (rect.width - 2 * t) / 2, rect.height - t))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY), control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b), control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Root

struct NotchRootView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: MediaController
    @ObservedObject var prefs: Preferences
    @ObservedObject var timer: TimerModel

    var body: some View {
        let open = model.isOpen
        let size = model.currentSize
        let top: CGFloat = open ? 10 : 6
        let bottom: CGFloat = open ? 24 : (model.peek && model.power == nil ? 16 : 10)
        let pill = open ? nil : model.pill

        ZStack(alignment: .top) {
            NotchShape(topRadius: top, bottomRadius: bottom)
                .fill(Color.black)
                .frame(width: size.width + top * 2, height: size.height)
                .shadow(color: open ? .black.opacity(0.45) : (glow?.opacity(0.55) ?? .clear),
                        radius: open ? 16 : 9, y: open ? 8 : 2)

            ZStack(alignment: .top) {
                // The album's colors drift softly behind the music page.
                if open, model.page == .music, media.hasTrack, !media.palette.isEmpty {
                    Aurora(colors: media.palette, intensity: 0.34, bottomRadius: bottom)
                        .transition(.opacity)
                }
                if open {
                    DrawerContent(model: model, media: media, prefs: prefs, tray: model.tray,
                                  camera: model.camera, timer: timer)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .blur(10))
                                .animation(.easeOut(duration: 0.28).delay(0.06)),
                            removal: .opacity.combined(with: .blur(6)).animation(.easeIn(duration: 0.1))))
                } else if let power = model.power {
                    PowerActivity(power: power, notchWidth: model.notch.width)
                        .transition(.opacity)
                } else if model.showsLiveActivity || model.peek {
                    VStack(spacing: 0) {
                        LiveActivity(media: media, notchWidth: model.notch.width)
                            .frame(height: model.notch.height)
                        if model.peek {
                            SongPeek(media: media)
                                .transition(.blur(6).combined(with: .opacity).animation(.easeOut(duration: 0.3).delay(0.08)))
                        }
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: bottom, bottomTrailingRadius: bottom))

            if let pill {
                LivePill(pill: pill, timer: timer)
                    .frame(width: pill.width, height: NotchModel.pillHeight)
                    .offset(x: model.pillOffset(pill), y: (model.notch.height - NotchModel.pillHeight) / 2)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(open ? .drawerOpen : .drawerClose, value: open)
        .animation(.drawerOpen, value: size)
        .animation(.drawerOpen, value: pill)
        .animation(.easeInOut(duration: 0.6), value: media.tint)
        .animation(.easeInOut(duration: 0.6), value: glow)
        .environment(\.colorScheme, .dark)
    }

    /// The closed notch glows a little: green while charging, the album's color while music plays.
    private var glow: Color? {
        if model.isOpen { return nil }
        if let power = model.power { return PowerActivity.color(for: power) }
        if model.showsLiveActivity || model.peek, let color = media.palette.first ?? media.tint {
            return Color(nsColor: color)
        }
        return nil
    }
}

/// Under the notch for a moment when a new song starts: its name and artist.
struct SongPeek: View {
    @ObservedObject var media: MediaController

    var body: some View {
        HStack(spacing: 5) {
            Text(media.title)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .layoutPriority(1)
            Text(media.artist)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Style.secondary)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: NotchModel.peekHeight - 6)
    }
}

/// Closed, with music playing: the cover on the left of the notch, moving bars on the right.
struct LiveActivity: View {
    @ObservedObject var media: MediaController
    let notchWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Artwork(image: media.artwork, size: 20, radius: 5)
                .frame(width: NotchModel.liveSide, alignment: .center)
            Spacer(minLength: notchWidth)
            Equalizer(playing: media.isPlaying, color: media.tint.map { Color(nsColor: $0) } ?? .white)
                .frame(width: 16, height: 12)
                .frame(width: NotchModel.liveSide, alignment: .center)
        }
        .frame(maxHeight: .infinity)
    }
}

/// Just plugged in (or running low): the battery filling up on the left, the charge rolling
/// up on the right, and the notch glowing in the same color.
struct PowerActivity: View {
    let power: PowerFlash
    let notchWidth: CGFloat
    @Environment(\.isStill) private var isStill
    @State private var filled = false

    var body: some View {
        let done = filled || isStill
        HStack(spacing: 0) {
            BatteryGlyph(level: done ? Double(power.percent) / 100 : 0.02, color: tint, bolt: power.pluggedIn && done)
                .frame(width: NotchModel.powerSide, alignment: .center)
            Spacer(minLength: notchWidth)
            Text("\(done ? power.percent : 0)%")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(done ? power.percent : 0)))
                .foregroundStyle(tint)
                .frame(width: NotchModel.powerSide, alignment: .center)
        }
        .frame(maxHeight: .infinity)
        .onAppear { withAnimation(.spring(response: 1.0, dampingFraction: 0.9).delay(0.15)) { filled = true } }
    }

    private var tint: Color { Self.color(for: power) }

    static func color(for power: PowerFlash) -> Color {
        power.pluggedIn ? Style.charge : (power.percent <= 10 ? Style.now : Style.timer)
    }
}

struct BatteryGlyph: View {
    let level: Double
    let color: Color
    let bolt: Bool

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(1.5, 20 * CGFloat(min(1, max(0, level)))), height: 8)
                    .padding(.leading, 2)
            }
            .frame(width: 24, height: 12)
            .overlay {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.7), radius: 1)
                    .scaleEffect(bolt ? 1 : 0.2)
                    .opacity(bolt ? 1 : 0)
            }
            RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.35)).frame(width: 1.5, height: 4)
        }
    }
}

/// Four bars that bounce while music plays. macOS's graphics system moves them on its own,
/// so the app doesn't wake up for every frame.
struct Equalizer: View {
    let playing: Bool
    let color: Color
    @Environment(\.isStill) private var isStill

    var body: some View {
        if isStill {
            HStack(alignment: .center, spacing: 2) {
                ForEach([0.45, 1, 0.3, 0.7], id: \.self) { level in
                    Capsule().fill(color).frame(width: 2.5, height: 3 + 9 * level)
                }
            }
        } else {
            EqualizerBars(playing: playing, color: NSColor(color))
        }
    }
}

private struct EqualizerBars: NSViewRepresentable {
    let playing: Bool
    let color: NSColor

    func makeNSView(context: Context) -> EqualizerView { EqualizerView() }
    func updateNSView(_ view: EqualizerView, context: Context) { view.update(playing: playing, color: color) }
}

final class EqualizerView: NSView {
    private let bars = (0..<4).map { _ in CALayer() }
    private var animating = false
    private static let rest: CGFloat = 0.25
    private static let periods: [CFTimeInterval] = [0.43, 0.57, 0.36, 0.5]

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for bar in bars {
            bar.cornerRadius = 1.25
            bar.transform = CATransform3DMakeScale(1, Self.rest, 1)
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width: CGFloat = 2.5, spacing: CGFloat = 2
        let total = width * 4 + spacing * 3
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: (bounds.width - total) / 2 + CGFloat(i) * (width + spacing) + width / 2,
                                   y: bounds.midY)
        }
        CATransaction.commit()
    }

    func update(playing: Bool, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bars.forEach { $0.backgroundColor = color.cgColor }
        CATransaction.commit()
        guard playing != animating else { return }
        animating = playing
        let now = CACurrentMediaTime()
        for (i, bar) in bars.enumerated() {
            if playing {
                let bounce = CABasicAnimation(keyPath: "transform.scale.y")
                bounce.fromValue = Self.rest
                bounce.toValue = 1
                bounce.duration = Self.periods[i]
                bounce.autoreverses = true
                bounce.repeatCount = .infinity
                bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bounce.beginTime = now - Double(i) * 0.17
                bounce.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                bar.add(bounce, forKey: "bounce")
            } else {
                bar.removeAnimation(forKey: "bounce")
            }
        }
    }
}

/// The bubble beside the closed notch: a running timer, "Time's up", or a class about to start.
struct LivePill: View {
    let pill: Pill
    @ObservedObject var timer: TimerModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: refresh)) { context in
            HStack(spacing: 6) {
                switch pill {
                case .timer:
                    Ring(progress: timer.progress(at: context.date), color: Style.timer)
                        .frame(width: 11, height: 11)
                    Text(TimerModel.format(timer.remaining(at: context.date)))
                        .foregroundStyle(Style.timer)
                case .timerDone:
                    Image(systemName: "bell.fill")
                        .foregroundStyle(Style.timer)
                    Text("Time's up")
                        .foregroundStyle(Style.timer)
                case .classSoon(let next):
                    Circle()
                        .fill(next.color)
                        .frame(width: 6, height: 6)
                    Text(next.name)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(next.countdown(from: context.date))
                        .foregroundStyle(next.color)
                        .fixedSize()
                }
            }
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(Color.black))
            .overlay(Capsule().strokeBorder(accent.opacity(0.45), lineWidth: 1))
        }
    }

    private var accent: Color {
        if case .classSoon(let next) = pill { return next.color }
        return Style.timer
    }

    /// A countdown in seconds needs a tick a second; minutes and "Time's up" hardly any.
    private var refresh: TimeInterval {
        switch pill {
        case .timer: return 1
        case .classSoon: return 15
        case .timerDone: return 3600
        }
    }
}

struct Ring: View {
    let progress: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, progress))))
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Open drawer

struct DrawerContent: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: MediaController
    @ObservedObject var prefs: Preferences
    @ObservedObject var tray: TrayStore
    @ObservedObject var camera: CameraController
    @ObservedObject var timer: TimerModel

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: model.notch.height)
            ZStack(alignment: .top) {
                pageView
                    .id(model.page)
                    .transition(.asymmetric(
                        insertion: .offset(x: 26 * model.direction).combined(with: .opacity).combined(with: .blur(6)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
            .frame(maxWidth: .infinity)
            .frame(height: NotchModel.contentHeight + (model.lyricsVisible ? NotchModel.lyricsHeight : 0), alignment: .top)
            .padding(.top, NotchModel.gap)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NotchModel.padding)
        .foregroundStyle(.white)
        .fileDrop(isTargeted: Binding(
            get: { model.dropTargeted },
            set: { targeted in
                model.dropTargeted = targeted
                if targeted { withAnimation(.page) { model.go(to: .files) } }
            }
        )) { providers in
            TrayStore.fileURLs(from: providers) { tray.add($0) }
            return true
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            IconButton(icon: "gearshape.fill", help: "Settings") { model.openSettings() }
            if model.page == .files && !tray.files.isEmpty {
                IconButton(icon: "trash.fill", help: "Clear the shelf") { tray.clear() }
            }
            Spacer()
            PageDots(pages: model.pages, current: model.page) { page in
                withAnimation(.page) { model.go(to: page) }
            }
        }
        .padding(.horizontal, -6)
        .padding(.top, 2)
    }

    @ViewBuilder private var pageView: some View {
        switch model.page {
        case .music: MusicPage(media: media, model: model)
        case .schedule: SchedulePage(plan: model.plan)
        case .timer: TimerPage(timer: timer, haptics: prefs.haptics)
        case .mirror: MirrorPage(camera: camera)
        case .files: FilesPage(tray: tray, targeted: model.dropTargeted)
        }
    }
}

struct PageDots: View {
    let pages: [Page]
    let current: Page
    let select: (Page) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(pages) { page in
                Capsule()
                    .fill(page == current ? Color.white : Style.tertiary)
                    .frame(width: page == current ? 14 : 5, height: 5)
                    .frame(height: 18)
                    .padding(.horizontal, 1)
                    .contentShape(Rectangle())
                    .onTapGesture { select(page) }
                    .help(page.title)
            }
        }
        .padding(.trailing, 6)
        .animation(.page, value: current)
    }
}

struct IconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 22)
                .foregroundStyle(hover ? Color.white : Style.tertiary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
    }
}

struct PillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.25 : 0.14)))
            .foregroundStyle(.white)
    }
}

/// Finder icons, kept after the first look-up.
enum Icons {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(for url: URL) -> NSImage {
        let key = url.path as NSString
        if let icon = cache.object(forKey: key) { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(icon, forKey: key)
        return icon
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Style.fill
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(Style.tertiary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Music

struct MusicPage: View {
    @ObservedObject var media: MediaController
    @ObservedObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if media.blocked {
                    Placeholder(icon: "lock.fill", title: "Music needs permission",
                                subtitle: "Let Notch Drawer control your music app.",
                                button: "Open Settings", action: MediaController.openAutomationSettings)
                } else if media.hasTrack {
                    player
                } else {
                    Placeholder(icon: "music.note", title: "Nothing playing",
                                subtitle: "Play a song and it shows up here.",
                                button: MusicApp.spotify.appURL != nil ? "Open Spotify" : "Open Music",
                                action: media.openPlayer)
                }
            }
            .frame(height: NotchModel.contentHeight)
            if model.lyricsVisible {
                LyricsView(media: media)
                    .frame(height: NotchModel.lyricsHeight)
                    .transition(.opacity)
            }
        }
    }

    private var player: some View {
        HStack(spacing: 14) {
            Artwork(image: media.artwork, size: 84, radius: 16)
                .shadow(color: Color(nsColor: media.tint ?? .black).opacity(0.55), radius: 14, y: 5)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(media.title)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                        Text(media.artist)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Style.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        withAnimation(.drawerOpen) { model.showLyrics.toggle() }
                    } label: {
                        Image(systemName: "quote.bubble.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 26, height: 20)
                            .background(Capsule().fill(model.showLyrics ? Color.white.opacity(0.92) : Style.fill))
                            .foregroundStyle(model.showLyrics ? Color.black : Style.secondary)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .help(model.showLyrics ? "Hide lyrics" : "Show lyrics")
                    if let url = media.app?.appURL {
                        Image(nsImage: Icons.icon(for: url))
                            .resizable()
                            .frame(width: 18, height: 18)
                            .padding(.top, 1)
                    }
                }
                Spacer(minLength: 4)
                PlaybackBar(media: media)
            }
            .padding(.vertical, 4)
        }
    }
}

struct Placeholder: View {
    let icon: String
    let title: String
    let subtitle: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Style.fill)
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Style.tertiary)
            }
            .frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Style.secondary)
                    .lineLimit(2)
                Button(button, action: action)
                    .buttonStyle(PillStyle())
                    .padding(.top, 5)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The progress bar (drag it to jump), times, and play/pause/skip. On the Lock Screen the
/// times sit under the bar and two small buttons flank the controls.
struct PlaybackBar<Leading: View, Trailing: View>: View {
    @ObservedObject var media: MediaController
    var timesUnderBar = false
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    /// Where you're dragging to. It goes back to nil by itself when the drag ends or is cut
    /// off, so the bar can never stay stuck.
    @GestureState private var scrub: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = media.duration
            let position = scrub ?? media.position(at: context.date)
            VStack(spacing: timesUnderBar ? 3 : 4) {
                if duration > 0 {
                    bar(position: position, duration: duration)
                }
                if timesUnderBar {
                    HStack {
                        Text(duration > 0 ? Self.format(position) : "")
                        Spacer()
                        Text(duration > 0 ? "-" + Self.format(max(0, duration - position)) : "")
                    }
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Style.secondary)
                    HStack(spacing: 0) {
                        leading.frame(width: 44, alignment: .leading)
                        Spacer(minLength: 0)
                        controls
                        Spacer(minLength: 0)
                        trailing.frame(width: 44, alignment: .trailing)
                    }
                    .padding(.top, 1)
                } else {
                    HStack(spacing: 0) {
                        Text(duration > 0 ? Self.format(position) : "")
                            .frame(width: 44, alignment: .leading)
                        Spacer(minLength: 0)
                        controls
                        Spacer(minLength: 0)
                        Text(duration > 0 ? "-" + Self.format(max(0, duration - position)) : "")
                            .frame(width: 44, alignment: .trailing)
                    }
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Style.secondary)
                }
            }
        }
    }

    private func bar(position: Double, duration: Double) -> some View {
        GeometryReader { geo in
            let fraction = CGFloat(min(1, max(0, position / duration)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule().fill(Color.white).frame(width: max(5, geo.size.width * fraction))
            }
            .frame(height: scrub == nil ? 4 : 7)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($scrub) { drag, scrub, _ in
                    scrub = Self.time(at: drag.location.x, width: geo.size.width, duration: duration)
                }
                .onEnded { drag in
                    media.seek(to: Self.time(at: drag.location.x, width: geo.size.width, duration: duration))
                })
        }
        .frame(height: 10)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: scrub == nil)
    }

    private var controls: some View {
        HStack(spacing: 22) {
            control("backward.fill", size: 12, action: media.previous)
            control(media.isPlaying ? "pause.fill" : "play.fill", size: 18, action: media.playPause)
                .contentTransition(.symbolEffect(.replace.downUp))
                .animation(.snappy(duration: 0.25), value: media.isPlaying)
            control("forward.fill", size: 12, action: media.next)
        }
    }

    private func control(_ icon: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private static func time(at x: CGFloat, width: CGFloat, duration: Double) -> Double {
        Double(min(1, max(0, x / max(1, width)))) * duration
    }

    static func format(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

extension PlaybackBar where Leading == EmptyView, Trailing == EmptyView {
    init(media: MediaController) {
        self.init(media: media, timesUnderBar: false, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

struct LyricsView: View {
    @ObservedObject var media: MediaController

    var body: some View {
        Group {
            switch media.lyrics {
            case .idle, .loading:
                message("Finding lyrics…")
            case .missing:
                message("No lyrics for this song")
            case .plain(let lines):
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Style.secondary)
                        }
                    }
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .synced(let lines):
                SyncedLyrics(lines: lines, media: media)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.04), .init(color: .black, location: 0.32),
                                     .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Style.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Lyrics that follow the song: the line being sung sits in the middle, bright; the others
/// fade (and, with `depth`, soften out of focus) the further away they are. The strip slides
/// up as the song goes on. Click a line to jump to it.
struct SyncedLyrics: View {
    let lines: [LyricLine]
    @ObservedObject var media: MediaController
    var centered = false
    var fontSize: CGFloat = 14
    var rowHeight: CGFloat = 23
    var depth = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let now = media.position(at: context.date) + 0.2
            let current = lines.lastIndex(where: { $0.time <= now }) ?? -1
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        let distance = abs(i - max(current, 0))
                        Text(line.text)
                            .font(.system(size: fontSize, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(i == current ? Color.white : Color.white.opacity(fade(distance, past: i < current)))
                            .scaleEffect(i == current ? 1 : 0.93, anchor: centered ? .center : .leading)
                            .blur(radius: depth && i != current ? min(3.5, CGFloat(distance) * 0.9) : 0)
                            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                            .frame(height: rowHeight)
                            .contentShape(Rectangle())
                            .onTapGesture { media.seek(to: line.time) }
                    }
                }
                .offset(y: geo.size.height * (centered ? 0.5 : 0.42) - (CGFloat(max(current, 0)) + 0.5) * rowHeight)
                .animation(.spring(response: 0.6, dampingFraction: 0.86), value: current)
            }
            .clipped()
        }
    }

    /// How bright a line is, by how far it is from the one being sung.
    private func fade(_ distance: Int, past: Bool) -> Double {
        let near = past ? 0.42 : 0.62
        return max(0.16, near - 0.1 * Double(distance - 1))
    }
}

// MARK: - Schedule

struct SchedulePage: View {
    let plan: DayPlan?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let plan {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top, spacing: 16) {
                        FeaturedClass(info: plan.featured, now: context.date)
                            .frame(width: 200, height: 62)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(plan.laterTitle(now: context.date))
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(Style.tertiary)
                            if plan.later.isEmpty {
                                Text("Nothing after this")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Style.secondary)
                            }
                            ForEach(Array(plan.later.prefix(3).enumerated()), id: \.offset) { _, item in
                                HStack(spacing: 7) {
                                    Text(item.startTime)
                                        .font(.system(size: 10, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(Style.secondary)
                                        .frame(width: 50, alignment: .leading)
                                    Capsule().fill(item.color).frame(width: 2.5, height: 11)
                                    Text(item.name)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    DayTimeline(plan: plan, now: context.date)
                        .frame(height: 21)
                }
            } else {
                VStack(spacing: 4) {
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.system(size: 15, weight: .bold))
                    Text("No classes coming up")
                        .font(.system(size: 12))
                        .foregroundStyle(Style.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct FeaturedClass: View {
    let info: UpNext
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(info.color).frame(width: 6, height: 6)
                Text(info.when(from: now))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(info.color)
                    .lineLimit(1)
            }
            Text(info.name)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(info.room.isEmpty ? info.timeRange : "\(info.timeRange) · \(info.room)")
                .font(.system(size: 11))
                .foregroundStyle(Style.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(info.color.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(info.color.opacity(0.3), lineWidth: 1))
    }
}

/// The day as a line: each class a colored stretch, a red dot for now.
struct DayTimeline: View {
    let plan: DayPlan
    let now: Date

    var body: some View {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: plan.day)
        let hours = { (date: Date) in date.timeIntervalSince(dayStart) / 3600 }
        let first = floor(plan.classes.map { hours($0.start) }.min() ?? hours(plan.featured.start))
        let last = max(first + 1, ceil(plan.classes.map { hours($0.end) }.max() ?? hours(plan.featured.end)))
        let step = (last - first) > 7 ? 2 : 1
        let labels = Array(stride(from: Int(first), through: Int(last), by: step))
        let isToday = calendar.isDate(plan.day, inSameDayAs: now)

        GeometryReader { geo in
            let width = geo.size.width
            let x = { (h: Double) in CGFloat((h - first) / (last - first)) * width }
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.white.opacity(0.1))
                    .frame(width: width, height: 4)
                ForEach(Array(plan.classes.enumerated()), id: \.offset) { _, item in
                    Capsule()
                        .fill(item.color.opacity(item.end <= now ? 0.35 : 1))
                        .frame(width: max(3, x(hours(item.end)) - x(hours(item.start)) - 2), height: 4)
                        .offset(x: x(hours(item.start)) + 1)
                }
                ForEach(labels, id: \.self) { hour in
                    Text(Self.hourLabel(hour, dayStart: dayStart))
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(Style.tertiary)
                        .fixedSize()
                        .position(x: min(max(x(Double(hour)), 14), width - 14), y: 15)
                }
                if isToday, hours(now) >= first, hours(now) <= last {
                    Circle()
                        .fill(Style.now)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
                        .position(x: x(hours(now)), y: 2)
                }
            }
        }
    }

    private static func hourLabel(_ hour: Int, dayStart: Date) -> String {
        dayStart.addingTimeInterval(TimeInterval(hour) * 3600).formatted(.dateTime.hour())
    }
}

// MARK: - Timer

struct TimerPage: View {
    @ObservedObject var timer: TimerModel
    let haptics: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let left = timer.remaining(at: context.date)
            VStack(spacing: 4) {
                Ruler(value: timer.isActive ? left / 60 : Double(timer.minutes), editable: !timer.isActive) { minutes in
                    guard minutes != timer.minutes else { return }
                    timer.minutes = minutes
                    if haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                }
                .frame(height: 46)
                HStack(alignment: .center, spacing: 8) {
                    Button(timer.isRunning ? "Pause" : (timer.isActive ? "Resume" : "Start")) {
                        if timer.isRunning { timer.pause() } else { timer.start() }
                    }
                    .buttonStyle(TimerButtonStyle(primary: true))
                    if timer.isActive {
                        Button("Reset", action: timer.reset)
                            .buttonStyle(TimerButtonStyle(primary: false))
                    }
                    Spacer(minLength: 0)
                    Text(TimerModel.format(left))
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Style.timer)
                }
            }
        }
    }
}

/// A ruler of minutes, 0 to 60: drag along it to set the timer. While running it drains.
struct Ruler: View {
    let value: Double
    let editable: Bool
    let set: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 6
            let step = (geo.size.width - inset * 2) / 60
            let x = { (minutes: Double) in inset + CGFloat(minutes) * step }
            ZStack(alignment: .topLeading) {
                ForEach(0...60, id: \.self) { minute in
                    let on = minute > 0 && Double(minute) <= value + 0.0001
                    let major = minute % 5 == 0
                    Capsule()
                        .fill(on ? Style.timer : Color.white.opacity(major ? 0.3 : 0.16))
                        .frame(width: 2, height: major ? 20 : 13)
                        .position(x: x(Double(minute)), y: major ? 26 : 29.5)
                    if major {
                        Text("\(minute)")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(on ? Style.timer : Style.tertiary)
                            .position(x: x(Double(minute)), y: 6)
                    }
                }
                Image(systemName: "arrowtriangle.up.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(Style.timer)
                    .position(x: x(min(60, max(0, value))), y: 42)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let minutes = Int(((drag.location.x - inset) / step).rounded())
                set(min(60, max(1, minutes)))
            })
            .allowsHitTesting(editable)
        }
    }
}

struct TimerButtonStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Capsule().fill(primary
                ? Style.timer.opacity(configuration.isPressed ? 0.7 : 0.95)
                : Color.white.opacity(configuration.isPressed ? 0.2 : 0.12)))
            .foregroundStyle(primary ? Color.black : Color.white)
    }
}

// MARK: - Mirror

struct MirrorPage: View {
    @ObservedObject var camera: CameraController
    @Environment(\.isStill) private var isStill

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Style.fill)
            if camera.isOn && !isStill {
                CameraPreview(layer: camera.previewLayer, cornerRadius: 22)
            } else if let problem = camera.problem {
                VStack(spacing: 6) {
                    Image(systemName: "video.slash.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Style.secondary)
                    Text(problem == .denied ? "Camera is off for Notch Drawer" : "No camera found")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Style.secondary)
                    if problem == .denied {
                        Button("Open Settings", action: CameraController.openPrivacySettings)
                            .buttonStyle(PillStyle())
                    }
                }
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Style.tertiary)
            }
        }
        .frame(width: 164, height: NotchModel.contentHeight)
        .frame(maxWidth: .infinity)
        .onAppear { if !isStill { camera.start() } }
        .onDisappear { camera.stop() }
    }
}

// MARK: - Files

struct FilesPage: View {
    @ObservedObject var tray: TrayStore
    let targeted: Bool
    @Environment(\.isStill) private var isStill

    /// How many fit before the shelf scrolls.
    static let maxTiles = 5

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(targeted ? Color.white.opacity(0.12) : Style.fill)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(targeted ? Color.white.opacity(0.55) : Style.line, lineWidth: targeted ? 1.5 : 1)
                if tray.files.isEmpty {
                    VStack(spacing: 3) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(targeted ? Color.white : Style.secondary)
                        Text("Drop files here")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("They wait on this shelf until you need them")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Style.secondary)
                    }
                } else if tray.files.count <= Self.maxTiles || isStill {
                    HStack(spacing: 4) {
                        tiles(Array(tray.files.prefix(Self.maxTiles)))
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) { tiles(tray.files) }
                            .padding(6)
                    }
                }
            }
            AirDropTarget(files: tray.files)
                .frame(width: 104)
        }
    }

    private func tiles(_ files: [URL]) -> some View {
        ForEach(files, id: \.self) { url in
            FileTile(url: url) { tray.remove(url) }
        }
    }
}

struct AirDropTarget: View {
    let files: [URL]
    @State private var targeted = false

    var body: some View {
        Button {
            TrayStore.airDrop(files)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(targeted ? Color.white : Style.airDrop)
                Text("AirDrop")
                    .font(.system(size: 12, weight: .semibold))
                Text(files.isEmpty ? "Drop to send" : "Send all")
                    .font(.system(size: 10))
                    .foregroundStyle(Style.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(targeted ? Style.airDrop.opacity(0.35) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                .foregroundStyle(targeted ? Style.airDrop : Color.white.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(files.isEmpty && !targeted)
        .fileDrop(isTargeted: $targeted) { providers in
            TrayStore.fileURLs(from: providers) { TrayStore.airDrop($0) }
            return true
        }
        .help("Send with AirDrop")
    }
}

struct FileTile: View {
    let url: URL
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: Icons.icon(for: url))
                .resizable()
                .frame(width: 36, height: 36)
            Text(url.lastPathComponent)
                .font(.system(size: 9.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 54)
        }
        .frame(width: 58, height: 80)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Style.fillHover : Color.clear))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
                .padding(3)
                .help("Take off the shelf")
            }
        }
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Take off the Shelf", action: remove)
        }
        .help(url.path)
    }
}
