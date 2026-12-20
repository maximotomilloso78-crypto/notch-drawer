import AppKit
import ImageIO

enum MusicApp: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var displayName: String { self == .spotify ? "Spotify" : "Music" }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
    }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }

    /// Both apps announce every play, pause and track change with one of these.
    var notificationName: Notification.Name {
        self == .spotify ? .init("com.spotify.client.PlaybackStateChanged") : .init("com.apple.Music.playerInfo")
    }
}

struct LyricLine: Equatable {
    let time: Double
    let text: String
}

enum Lyrics: Equatable {
    case idle
    case loading
    case synced([LyricLine])
    case plain([String])
    case missing
}

/// What's playing in Spotify or Apple Music, the buttons, the progress bar and the lyrics.
///
/// The song comes from the notifications both apps broadcast, which needs no permission.
/// The buttons (and reading the song when the drawer opens) use AppleScript, so the first
/// time macOS asks whether Notch Drawer may control the app.
final class MediaController: ObservableObject {
    @Published private(set) var app: MusicApp?
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    /// The cover's main color, for the glow.
    @Published private(set) var tint: NSColor?
    /// Three colors from the cover, for the moving light behind the player.
    @Published private(set) var palette: [NSColor] = []
    /// Seconds; 0 when unknown.
    @Published private(set) var duration: Double = 0
    @Published private(set) var positionBase: Double = 0
    @Published private(set) var positionDate = Date()
    @Published private(set) var lyrics: Lyrics = .idle
    /// macOS said no to controlling the player.
    @Published private(set) var blocked = false
    /// The lyrics are open, so fetch them for each new song.
    var lyricsWanted = false

    var hasTrack: Bool { !title.isEmpty }

    private var trackKey = ""
    private var observers: [NSObjectProtocol] = []
    /// Buttons and quiet checks each get their own line of scripts, so a slow check never
    /// holds up a button.
    private let commands = ScriptLine("notchdrawer.commands")
    private let reads = ScriptLine("notchdrawer.reads")

    init(listen: Bool = true) {
        guard listen else { return }
        let center = DistributedNotificationCenter.default()
        for player in MusicApp.allCases {
            observers.append(center.addObserver(forName: player.notificationName, object: nil, queue: .main) { [weak self] note in
                self?.apply(note.userInfo ?? [:], from: player)
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let quit = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let self, quit?.bundleIdentifier == self.app?.rawValue { self.clear() }
        })
    }

    /// Where the song is, in seconds, counting on from the last thing the player told us.
    func position(at now: Date = Date()) -> Double {
        let value = positionBase + (isPlaying ? now.timeIntervalSince(positionDate) : 0)
        return duration > 0 ? min(max(0, value), duration) : max(0, value)
    }

    // MARK: Reading

    private func apply(_ info: [AnyHashable: Any], from source: MusicApp) {
        let state = (info["Player State"] as? String ?? "").lowercased()
        if state == "stopped" {
            if app == source { clear() }
            return
        }
        // Another player is already playing: a paused one doesn't take over.
        if let app, app != source, isPlaying, state != "playing" { return }
        let lengthMS = (info[source == .spotify ? "Duration" : "Total Time"] as? NSNumber)?.doubleValue
        update(source, title: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "",
               playing: state == "playing", trackID: info["Track ID"] as? String, artworkURL: nil,
               position: (info["Playback Position"] as? NSNumber)?.doubleValue,
               duration: lengthMS.map { $0 / 1000 })
        // Music doesn't say where in the song it is, so ask (only if already allowed).
        if source == .music { refresh(askPermission: false) }
    }

    private func update(_ source: MusicApp, title: String, artist: String, playing: Bool, trackID: String?,
                        artworkURL: String?, position: Double?, duration: Double?) {
        let key = "\(source.rawValue)|\(title)|\(artist)"
        let sameTrack = key == trackKey
        let now = Date()
        let resolved = position ?? (sameTrack ? self.position(at: now) : 0)
        app = source
        self.title = title
        self.artist = artist
        if let duration, duration > 0 {
            self.duration = duration
        } else if !sameTrack {
            self.duration = 0
        }
        positionBase = resolved
        positionDate = now
        isPlaying = playing
        blocked = false
        guard !sameTrack else { return }
        trackKey = key
        artwork = nil
        tint = nil
        palette = []
        lyrics = .idle
        loadArtwork(source, key: key, trackID: trackID, artworkURL: artworkURL)
        if lyricsWanted { loadLyricsIfNeeded() }
    }

    private func clear() {
        app = nil
        title = ""
        artist = ""
        isPlaying = false
        artwork = nil
        tint = nil
        palette = []
        duration = 0
        positionBase = 0
        lyrics = .idle
        trackKey = ""
    }

    /// Asks the running player what's on and where it is.
    func refresh(askPermission: Bool) {
        let running = MusicApp.allCases.filter(\.isRunning)
        guard !running.isEmpty else {
            if hasTrack { clear() }
            return
        }
        let target = app.flatMap { running.contains($0) ? $0 : nil } ?? running[0]

        let script: String
        switch target {
        case .spotify:
            script = """
            tell application id "com.spotify.client"
                if player state is stopped then return {"stopped"}
                set t to current track
                return {player state as text, name of t, artist of t, id of t, artwork url of t, player position, (duration of t) / 1000}
            end tell
            """
        case .music:
            script = """
            tell application id "com.apple.Music"
                if player state is stopped then return {"stopped"}
                set t to current track
                return {player state as text, name of t, artist of t, "", "", player position, duration of t}
            end tell
            """
        }
        run(script, on: target, onlyIfAllowed: !askPermission) { [weak self] result in
            guard let self, let result else { return }
            if result.numberOfItems == 1, result.atIndex(1)?.stringValue == "stopped" {
                if self.app == target { self.clear() }
                return
            }
            guard result.numberOfItems >= 7 else { return }
            let text = { (i: Int) in result.atIndex(i)?.stringValue ?? "" }
            let number = { (i: Int) in result.atIndex(i)?.doubleValue }
            self.update(target, title: text(2), artist: text(3), playing: text(1) == "playing",
                        trackID: text(4).isEmpty ? nil : text(4), artworkURL: text(5).isEmpty ? nil : text(5),
                        position: number(6), duration: number(7))
        }
    }

    // MARK: Artwork

    private func loadArtwork(_ source: MusicApp, key: String, trackID: String?, artworkURL: String?) {
        switch source {
        case .spotify:
            if let artworkURL, let url = URL(string: artworkURL) {
                fetchImage(url, key: key)
                return
            }
            // Spotify's public oEmbed endpoint returns the cover for a track link.
            guard let link = trackID.flatMap(Self.spotifyLink),
                  var request = URLComponents(string: "https://open.spotify.com/oembed") else { return }
            request.queryItems = [URLQueryItem(name: "url", value: link)]
            guard let url = request.url else { return }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let thumb = (json["thumbnail_url"] as? String).flatMap(URL.init(string:)) else { return }
                self?.fetchImage(thumb, key: key)
            }.resume()
        case .music:
            // Only ask Music for its artwork once we're allowed to, so no dialog pops up out of nowhere.
            run(#"tell application id "com.apple.Music" to get data of artwork 1 of current track"#,
                on: .music, onlyIfAllowed: true) { [weak self] result in
                guard let data = result?.data, let image = Self.cover(from: data) else { return }
                self?.setArtwork(image, key: key)
            }
        }
    }

    /// "spotify:track:abc" → "https://open.spotify.com/track/abc"
    static func spotifyLink(_ id: String) -> String? {
        let parts = id.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else { return nil }
        return "https://open.spotify.com/\(parts[1])/\(parts[2])"
    }

    private func fetchImage(_ url: URL, key: String) {
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let image = Self.cover(from: data) else { return }
            DispatchQueue.main.async { self?.setArtwork(image, key: key) }
        }.resume()
    }

    /// Decodes a cover no bigger than it's ever shown (Music's can be thousands of pixels wide).
    static func cover(from data: Data, maxPixels: Int = 560) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private func setArtwork(_ image: NSImage, key: String) {
        guard trackKey == key else { return }
        artwork = image
        tint = Self.tint(of: image)
        palette = Self.palette(of: image, tint: tint)
    }

    /// Three colors from different parts of the cover, the most colorful first, made bright
    /// enough to glow. Falls back to shades of the main color for plain covers.
    static func palette(of image: NSImage, tint: NSColor?) -> [NSColor] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let side = 3
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        struct Swatch { var hue, saturation, brightness: CGFloat }
        var swatches: [Swatch] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let color = NSColor(srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                                blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            swatches.append(Swatch(hue: h, saturation: s, brightness: b))
        }
        swatches.sort { $0.saturation * $0.brightness > $1.saturation * $1.brightness }
        var picked: [Swatch] = []
        for swatch in swatches where swatch.saturation > 0.12 {
            let distinct = picked.allSatisfy { other in
                let d = abs(swatch.hue - other.hue)
                return min(d, 1 - d) > 0.06
            }
            if distinct { picked.append(swatch) }
            if picked.count == 3 { break }
        }
        // Plain or grey covers: shades around the main color.
        if let base = picked.first ?? tint.map({ color -> Swatch in
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return Swatch(hue: h, saturation: s, brightness: b)
        }) {
            var shift: CGFloat = 0.07
            while picked.count < 3 {
                picked.append(Swatch(hue: (base.hue + shift + 1).truncatingRemainder(dividingBy: 1),
                                     saturation: base.saturation, brightness: base.brightness))
                shift = -shift * 1.6
            }
        }
        return picked.prefix(3).map {
            NSColor(hue: $0.hue, saturation: min(1, max(0.35, $0.saturation * 1.25)),
                    brightness: min(0.95, max(0.7, $0.brightness * 1.1)), alpha: 1)
        }
    }

    /// The cover's most colorful average, brightened so it glows on black.
    static func tint(of image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, weight = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let pr = Double(pixels[i]) / 255, pg = Double(pixels[i + 1]) / 255, pb = Double(pixels[i + 2]) / 255
            let high = max(pr, pg, pb), low = min(pr, pg, pb)
            let saturation = high > 0 ? (high - low) / high : 0
            let w = saturation * high + 0.04  // colorful, bright pixels count most
            r += pr * w; g += pg * w; b += pb * w; weight += w
        }
        guard weight > 0 else { return nil }
        let average = NSColor(srgbRed: r / weight, green: g / weight, blue: b / weight, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: min(1, saturation * 1.25), brightness: max(0.8, brightness), alpha: 1)
    }

    // MARK: Lyrics

    /// Looks the song up on LRCLIB, a free lyrics library (only when the lyrics are open).
    func loadLyricsIfNeeded() {
        guard hasTrack, lyrics == .idle else { return }
        lyrics = .loading
        let key = trackKey
        var exact = URLComponents(string: "https://lrclib.net/api/get")!
        exact.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if duration > 0 {
            exact.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        let searchURL = search.url
        fetchLyrics(exact.url) { [weak self] found in
            if let found {
                self?.finishLyrics(found, key: key)
            } else {
                self?.fetchLyrics(searchURL) { found in self?.finishLyrics(found ?? .missing, key: key) }
            }
        }
    }

    private func fetchLyrics(_ url: URL?, completion: @escaping (Lyrics?) -> Void) {
        guard let url else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("NotchDrawer/2.2", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            var result: Lyrics?
            if let data, (response as? HTTPURLResponse)?.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) {
                let records = (json as? [[String: Any]]) ?? [json as? [String: Any]].compactMap { $0 }
                result = records.lazy.compactMap(Self.parseLyrics).first
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private func finishLyrics(_ value: Lyrics, key: String) {
        guard trackKey == key else { return }
        lyrics = value
    }

    static func parseLyrics(_ record: [String: Any]) -> Lyrics? {
        if let synced = record["syncedLyrics"] as? String {
            let lines = parseLRC(synced)
            if !lines.isEmpty { return .synced(lines) }
        }
        if let plain = record["plainLyrics"] as? String, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .plain(plain.components(separatedBy: .newlines))
        }
        return nil
    }

    /// "[01:02.50] words" lines → timed lines.
    static func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                let parts = tag.split(separator: ":")
                if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) {
                    times.append(minutes * 60 + seconds)
                }
                rest = rest[rest.index(after: close)...]
            }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for time in times { lines.append(LyricLine(time: time, text: words.isEmpty ? "♪" : words)) }
        }
        return lines.sorted { $0.time < $1.time }
    }

    // MARK: Buttons

    func playPause() {
        command("playpause")
        guard hasTrack else { return }
        positionBase = position()
        positionDate = Date()
        isPlaying.toggle()
    }

    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(to seconds: Double) {
        guard let target = app, target.isRunning else { return }
        positionBase = seconds
        positionDate = Date()
        run(String(format: "tell application id \"%@\" to set player position to %.2f", target.rawValue, seconds),
            on: target) { _ in }
    }

    /// Opens Spotify if it's installed, else Apple Music.
    func openPlayer() {
        guard let url = (MusicApp.spotify.appURL ?? MusicApp.music.appURL) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    private func command(_ verb: String) {
        guard let target = app ?? MusicApp.allCases.first(where: \.isRunning), target.isRunning else { return }
        run("tell application id \"\(target.rawValue)\" to \(verb)", on: target) { _ in }
    }

    // MARK: AppleScript

    /// Runs a script off the main thread (it waits while macOS asks for permission).
    /// With `onlyIfAllowed`, it only runs once controlling the player has worked in this
    /// version of the app, so a quiet check never makes a permission dialog pop up.
    private func run(_ source: String, on player: MusicApp, onlyIfAllowed: Bool = false,
                     completion: @escaping (NSAppleEventDescriptor?) -> Void) {
        if onlyIfAllowed && !Self.isAllowed(player) { return }
        (onlyIfAllowed ? reads : commands).run { [weak self] in
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let refused = (error?[NSAppleScript.errorNumber] as? Int) == -1743  // errAEEventNotPermitted
            if error == nil || refused { Self.remember(player, allowed: !refused) }
            DispatchQueue.main.async {
                if refused { self?.blocked = true }
                completion(error == nil ? result : nil)
            }
        }
    }

    /// Whether controlling the player has worked before (in this build: macOS asks again after
    /// each update of an app that isn't signed by a developer account).
    private static func allowedKey(_ player: MusicApp) -> String {
        "allowed.\(player.rawValue).\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")"
    }

    /// Only what we've seen work. (macOS's own "may I?" check can hang for good, and
    /// everything waiting behind it with it, so it isn't used.)
    private static func isAllowed(_ player: MusicApp) -> Bool {
        UserDefaults.standard.object(forKey: allowedKey(player)) as? Bool ?? false
    }

    private static func remember(_ player: MusicApp, allowed: Bool) {
        UserDefaults.standard.set(allowed, forKey: allowedKey(player))
    }

    // MARK: Previews

    static func preview(title: String, artist: String, artwork: NSImage?, duration: Double, position: Double,
                        lyrics: [LyricLine]) -> MediaController {
        let media = MediaController(listen: false)
        media.app = .spotify
        media.title = title
        media.artist = artist
        media.isPlaying = true
        media.artwork = artwork
        media.tint = artwork.flatMap(tint(of:))
        media.palette = artwork.map { palette(of: $0, tint: media.tint) } ?? []
        media.duration = duration
        media.positionBase = position
        media.positionDate = Date()
        media.lyrics = .synced(lyrics)
        media.trackKey = "preview"
        return media
    }
}

/// Runs scripts one after another. If one hangs (talking to another app can wait forever),
/// the next one starts on a fresh line instead of waiting behind it.
final class ScriptLine: @unchecked Sendable {
    private let label: String
    private let patience: TimeInterval
    private let lock = NSLock()
    private var queue: DispatchQueue
    private var busySince: Date?

    init(_ label: String, patience: TimeInterval = 3) {
        self.label = label
        self.patience = patience
        queue = DispatchQueue(label: label)
    }

    func run(_ work: @escaping () -> Void) {
        lock.lock()
        if let busySince, Date().timeIntervalSince(busySince) > patience {
            queue = DispatchQueue(label: label)  // leave the stuck one behind
            self.busySince = nil
        }
        let line = queue
        lock.unlock()
        line.async { [self] in
            mark(line, busy: true)
            work()
            mark(line, busy: false)
        }
    }

    private func mark(_ line: DispatchQueue, busy: Bool) {
        lock.lock()
        if queue === line { busySince = busy ? Date() : nil }
        lock.unlock()
    }
}
