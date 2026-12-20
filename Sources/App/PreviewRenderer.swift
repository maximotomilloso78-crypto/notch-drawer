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
        lockMovie(media, to: folder.appendingPathComponent("lock-screen.gif"))
        print("Rendered previews into \(folder.path)")
    }

    /// A made-up Lock Screen at 9:41: the wallpaper and clock, the player where it sits on screen.
    private static func lockShot(_ media: MediaController, mode: LockMode, reveal: Double? = nil, to url: URL) {
        write(lockView(media, mode: mode, reveal: reveal), to: url, scale: 1.25)
    }

    /// The Lock Screen player in motion, for the top of the README: the card, the cover rising out
    /// of it, the lyrics sliding in, and back. Loops.
    private static func lockMovie(_ media: MediaController, to url: URL) {
        func still(_ mode: LockMode, reveal: Double? = nil, backdrop: Double = 1, lyrics: Double? = nil,
                   slide: CGFloat = 0) -> CGImage? {
            let renderer = ImageRenderer(content: lockView(media, mode: mode, reveal: reveal, backdrop: backdrop,
                                                           lyrics: lyrics, slide: slide))
            renderer.scale = 1
            return renderer.cgImage
        }
        func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2 }
        let slide: CGFloat = 258  // how far the cover moves left for the lyrics

        var frames: [(CGImage?, Double)] = [(still(.card), 1.2)]
        for i in 1...14 {  // the cover rises as the album's colors come in
            let t = Double(i) / 14
            frames.append((still(.cover, reveal: 1 - pow(1 - t, 3), backdrop: min(1, t * 2)), 0.05))
        }
        frames.append((still(.cover), 1.2))
        for i in 1...10 {  // the lyrics slide in
            let t = ease(Double(i) / 10)
            frames.append((still(.lyrics, lyrics: t, slide: CGFloat(1 - t) * slide), 0.05))
        }
        frames.append((still(.lyrics), 2.4))
        for i in 1...8 {  // and out
            let t = ease(Double(i) / 8)
            frames.append((still(.lyrics, lyrics: 1 - t, slide: CGFloat(t) * slide), 0.05))
        }
        frames.append((still(.cover), 0.6))
        for i in 1...10 {  // the cover sinks back into the card
            let t = Double(i) / 10
            frames.append((still(.cover, reveal: 1 - t * t, backdrop: 1 - t), 0.05))
        }

        let size = CGSize(width: 760, height: Int(760 * 0.86 * 956 / 1470))
        let small = frames.compactMap { frame in frame.0.flatMap { scaled($0, to: size) }.map { ($0, frame.1) } }
        GIF.write(small, to: url)
    }

    /// Shrinks a full-screen picture, keeping its top (the clock and the player) and leaving out
    /// the empty bottom.
    private static func scaled(_ image: CGImage, to size: CGSize) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        let height = size.width * CGFloat(image.height) / CGFloat(image.width)
        context.draw(image, in: CGRect(x: 0, y: size.height - height, width: size.width, height: height))
        return context.makeImage()
    }

    /// `backdrop` fades the album's colors in, `lyrics` brings the lyrics in, and `slide` moves the
    /// player right, for the in-between pictures of the animation.
    private static func lockView(_ media: MediaController, mode: LockMode, reveal: Double? = nil, backdrop: Double = 1,
                                 lyrics: Double? = nil, slide: CGFloat = 0) -> some View {
        let screen = CGSize(width: 1470, height: 956)  // a 13- or 14-inch MacBook screen
        let state = LockState()
        state.mode = mode
        let time = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()
        let view = ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.32), Color(red: 0.36, green: 0.22, blue: 0.42),
                                    Color(red: 0.78, green: 0.45, blue: 0.38)],
                           startPoint: .top, endPoint: .bottom)
            // macOS's own clock over the wallpaper.
            LockClock(tint: .white, fixed: time)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if mode != .card {
                LockBackdrop(media: media, date: time) {}
                    .opacity(backdrop)
            }
            LockScreenPlayer(media: media, state: state, reveal: reveal, lyricsReveal: lyrics)
                .offset(x: slide)
                .padding(.bottom, screen.height * 0.25)
        }
        .frame(width: screen.width, height: screen.height)
        .environment(\.isStill, true)
        return view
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

/// Writes a looping GIF. A GIF has only 256 colors, which turns soft gradients into stripes, so
/// all frames share one palette picked from their own colors, and are dithered with it.
enum GIF {
    static func write(_ frames: [(CGImage, Double)], to url: URL) {
        guard let first = frames.first?.0 else { return }
        let width = first.width, height = first.height
        let pixels = frames.map { rgba($0.0, width: width, height: height) }
        let palette = medianCut(pixels, colors: 255)
        let lookup = nearest(palette)
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames.count, nil)
        else { return }
        CGImageDestinationSetProperties(file, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (index, frame) in frames.enumerated() {
            guard let image = dither(pixels[index], width: width, height: height, palette: palette, lookup: lookup)
            else { continue }
            CGImageDestinationAddImage(file, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame.1]] as CFDictionary)
        }
        CGImageDestinationFinalize(file)
    }

    private static func rgba(_ image: CGImage, width: Int, height: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return bytes
    }

    /// Splits the colors into boxes, always cutting the widest box in half at its middle color,
    /// and takes each box's average.
    private static func medianCut(_ frames: [[UInt8]], colors: Int) -> [SIMD3<Int>] {
        var samples: [SIMD3<Int>] = []
        for frame in frames {
            var i = 0
            while i < frame.count {
                samples.append(SIMD3(Int(frame[i]), Int(frame[i + 1]), Int(frame[i + 2])))
                i += 4 * 9
            }
        }
        var boxes: [ArraySlice<SIMD3<Int>>] = [samples[...]]
        func spread(_ box: ArraySlice<SIMD3<Int>>) -> (Int, Int) {
            var low = SIMD3(255, 255, 255), high = SIMD3(0, 0, 0)
            for c in box { low = pointwiseMin(low, c); high = pointwiseMax(high, c) }
            let range = high &- low
            let channel = range.x >= range.y && range.x >= range.z ? 0 : (range.y >= range.z ? 1 : 2)
            return (range[channel] * Int(Double(box.count).squareRoot()), channel)
        }
        while boxes.count < colors {
            guard let (index, (score, channel)) = boxes.enumerated().map({ ($0.offset, spread($0.element)) })
                .max(by: { $0.1.0 < $1.1.0 }), score > 0, boxes[index].count > 1 else { break }
            let sorted = boxes[index].sorted { $0[channel] < $1[channel] }
            let middle = sorted.count / 2
            boxes[index] = sorted[..<middle]
            boxes.append(sorted[middle...])
        }
        return boxes.map { box in
            let sum = box.reduce(SIMD3(0, 0, 0), &+)
            return sum / max(1, box.count)
        }
    }

    /// For every color (at 6 bits a channel), the palette entry closest to it.
    private static func nearest(_ palette: [SIMD3<Int>]) -> [UInt8] {
        var table = [UInt8](repeating: 0, count: 64 * 64 * 64)
        for r in 0..<64 { for g in 0..<64 { for b in 0..<64 {
            let color = SIMD3(r * 4 + 2, g * 4 + 2, b * 4 + 2)
            var best = 0, bestDistance = Int.max
            for (i, entry) in palette.enumerated() {
                let d = color &- entry
                let distance = d.x * d.x + d.y * d.y + d.z * d.z
                if distance < bestDistance { bestDistance = distance; best = i }
            }
            table[(r << 12) | (g << 6) | b] = UInt8(best)
        } } }
        return table
    }

    /// Ordered dithering: a fine, fixed pattern of nudges spreads each gradient over the
    /// palette's nearby colors instead of stepping between them.
    private static func dither(_ pixels: [UInt8], width: Int, height: Int, palette: [SIMD3<Int>],
                               lookup: [UInt8]) -> CGImage? {
        let bayer: [Int] = [0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, 12, 44, 4, 36, 14, 46, 6, 38,
                            60, 28, 52, 20, 62, 30, 54, 22, 3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
                            15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21]
        var out = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let nudge = (bayer[(y & 7) * 8 + (x & 7)] - 32) / 6
                let r = min(255, max(0, Int(pixels[i]) + nudge)) >> 2
                let g = min(255, max(0, Int(pixels[i + 1]) + nudge)) >> 2
                let b = min(255, max(0, Int(pixels[i + 2]) + nudge)) >> 2
                let color = palette[Int(lookup[(r << 12) | (g << 6) | b])]
                out[i] = UInt8(color.x)
                out[i + 1] = UInt8(color.y)
                out[i + 2] = UInt8(color.z)
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
