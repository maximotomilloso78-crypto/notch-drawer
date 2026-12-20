import AppKit
import SwiftUI

/// Draws the drawer with made-up data into PNGs, so the design can be checked and shown in the README.
@MainActor
enum PreviewRenderer {
    static func render(into folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let prefs = Preferences(store: UserDefaults(suiteName: "notchdrawer.preview")!)
        prefs.showMusic = true
        prefs.showSchedule = true
        prefs.showTimer = true
        prefs.showMirror = true
        prefs.showLiveActivity = true
        prefs.classReminder = true

        let media = MediaController.preview(title: "Sunset Drive", artist: "Nova Lane", artwork: sampleArtwork(),
                                            duration: 194, position: 52, lyrics: sampleLyrics)
        let timer = TimerModel(persists: false)
        let tray = TrayStore(persists: false)
        let model = NotchModel(prefs: prefs, media: media, tray: tray, camera: CameraController(), timer: timer)
        model.notch = CGSize(width: 180, height: 32)
        model.hasTimetable = true
        model.plan = samplePlan()
        model.isOpen = true

        func shot(_ name: String, height: CGFloat? = nil) {
            save(model, media, prefs, timer, to: folder.appendingPathComponent(name), height: height)
        }

        model.page = .music
        shot("drawer-music.jpg")
        model.showLyrics = true
        shot("drawer-lyrics.jpg")
        model.showLyrics = false
        model.page = .schedule
        shot("drawer-schedule.png")
        timer.minutes = 15
        model.page = .timer
        shot("drawer-timer.png")
        model.page = .mirror
        shot("drawer-mirror.png")
        tray.setPreview(["/Applications/Safari.app", "/System/Library/CoreServices/Finder.app",
                         NSHomeDirectory() + "/Downloads", NSHomeDirectory() + "/Documents"].map { URL(fileURLWithPath: $0) })
        model.page = .files
        shot("drawer-files.png")

        model.isOpen = false
        timer.preview(remaining: 12 * 60 + 59, total: 15 * 60)
        shot("notch-closed.png", height: 60)
        timer.reset()
        model.peek = true
        shot("notch-song.png", height: 84)
        model.peek = false
        model.showPower(PowerFlash(percent: 84, charging: true, pluggedIn: true), for: 1)
        shot("notch-charging.png", height: 60)

        lockShot(media, mode: .card, to: folder.appendingPathComponent("lock-card.jpg"))
        lockShot(media, mode: .cover, reveal: 0.42, to: folder.appendingPathComponent("lock-reveal.jpg"))
        lockShot(media, mode: .cover, to: folder.appendingPathComponent("lock-cover.jpg"))
        lockShot(media, mode: .lyrics, to: folder.appendingPathComponent("lock-lyrics.jpg"))
        print("Rendered previews into \(folder.path)")
    }

    /// A made-up Lock Screen at 9:41: the wallpaper and clock, the player where it sits on screen.
    private static func lockShot(_ media: MediaController, mode: LockMode, reveal: Double? = nil, to url: URL) {
        let screen = CGSize(width: 1470, height: 956)  // a 13- or 14-inch MacBook screen
        let state = LockState()
        state.mode = mode
        let time = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()
        let view = ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.32), Color(red: 0.36, green: 0.22, blue: 0.42),
                                    Color(red: 0.78, green: 0.45, blue: 0.38)],
                           startPoint: .top, endPoint: .bottom)
            if mode == .card {
                // macOS's own clock over the wallpaper.
                LockClock(tint: .white, fixed: time)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                LockBackdrop(media: media, date: time) {}
            }
            LockScreenPlayer(media: media, state: state, reveal: reveal)
                .padding(.bottom, screen.height * 0.25)
        }
        .frame(width: screen.width, height: screen.height)
        .environment(\.isStill, true)
        write(view, to: url, scale: 1.25)
    }

    private static func save(_ model: NotchModel, _ media: MediaController, _ prefs: Preferences, _ timer: TimerModel,
                             to url: URL, height: CGFloat? = nil) {
        let size = model.isOpen ? model.openSize : model.closedSize
        let canvas = CGSize(width: model.isOpen ? size.width + 120 : 520, height: height ?? size.height + 60)
        let view = ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.93, green: 0.88, blue: 0.98), Color(red: 0.98, green: 0.86, blue: 0.9)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            NotchRootView(model: model, media: media, prefs: prefs, timer: timer)
        }
        .frame(width: canvas.width, height: canvas.height)
        .environment(\.isStill, true)
        write(view, to: url)
    }

    private static func write<V: View>(_ view: V, to url: URL, scale: CGFloat = 2) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        // JPEG for the big soft pictures (a PNG of them is many megabytes), PNG for the small ones.
        let jpeg = url.pathExtension == "jpg"
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(
                  using: jpeg ? .jpeg : .png, properties: jpeg ? [.compressionFactor: 0.88] : [:]) else {
            print("Couldn't render \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
    }

    /// Made-up lines for a made-up song.
    private static let sampleLyrics: [LyricLine] = [
        LyricLine(time: 34, text: "Headlights painting lines across the sea"),
        LyricLine(time: 40, text: "Radio low, it's only you and me"),
        LyricLine(time: 46, text: "Every mile a little brighter now"),
        LyricLine(time: 50, text: "Chasing gold until the sun goes down"),
        LyricLine(time: 56, text: "Sunset drive, don't let it end"),
        LyricLine(time: 61, text: "Take the long way round again"),
        LyricLine(time: 67, text: "Windows down and nowhere to be"),
    ]

    /// A made-up school day, tomorrow.
    private static func samplePlan() -> DayPlan {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        func at(_ h: Int, _ m: Int) -> Date { calendar.date(byAdding: .minute, value: h * 60 + m, to: day)! }
        let classes = [
            UpNext(name: "Chemistry", room: "Lab 2", colorIndex: 4, start: at(9, 30), end: at(10, 45)),
            UpNext(name: "English", room: "B104", colorIndex: 0, start: at(11, 0), end: at(12, 15)),
            UpNext(name: "History", room: "C201", colorIndex: 6, start: at(13, 15), end: at(14, 30)),
            UpNext(name: "Math", room: "A112", colorIndex: 1, start: at(14, 45), end: at(16, 0)),
        ]
        return DayPlan(day: day, classes: classes, featured: classes[0])
    }

    private static func sampleArtwork() -> NSImage {
        let size = NSSize(width: 160, height: 160)
        return NSImage(size: size, flipped: false) { rect in
            let gradient = NSGradient(colors: [NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.3, alpha: 1),
                                               NSColor(calibratedRed: 0.93, green: 0.3, blue: 0.5, alpha: 1),
                                               NSColor(calibratedRed: 0.45, green: 0.25, blue: 0.75, alpha: 1)])
            gradient?.draw(in: rect, angle: -60)
            NSColor(calibratedWhite: 1, alpha: 0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: 50, y: 70, width: 60, height: 60)).fill()
            return true
        }
    }
}
