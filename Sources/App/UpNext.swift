import SwiftUI

/// One class, from the Timetable Widget app's schedule.
struct UpNext: Equatable {
    let name: String
    let room: String
    let colorIndex: Int
    let start: Date
    let end: Date

    func isLive(at now: Date) -> Bool { start <= now && now < end }

    /// "Now · until 10:45", "in 25 min", "at 2:30 PM", "Tomorrow 9:30 AM", "Mon 9:30 AM".
    func when(from now: Date = Date(), calendar: Calendar = .current) -> String {
        if isLive(at: now) { return "Now · until \(Self.time(end))" }
        if calendar.isDate(start, inSameDayAs: now) {
            let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
            if minutes < 60 { return "in \(max(1, minutes)) min" }
            return "at \(Self.time(start))"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(start, inSameDayAs: tomorrow) {
            return "Tomorrow \(Self.time(start))"
        }
        return "\(start.formatted(.dateTime.weekday(.abbreviated))) \(Self.time(start))"
    }

    /// "8m" for the bubble beside the notch.
    func countdown(from now: Date = Date()) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        return minutes <= 0 ? "now" : "\(minutes)m"
    }

    var startTime: String { Self.time(start) }
    var timeRange: String { "\(Self.time(start))–\(Self.time(end))" }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// The same colors Timetable Widget uses.
    var color: Color {
        let hex: [UInt32] = [0x4C8DF6, 0x7B6CF6, 0xE8618C, 0xEB5A4F, 0xF0913A, 0xE2B33C, 0x46B37B, 0x33AFC0, 0x8C929C]
        let value = hex[((colorIndex % hex.count) + hex.count) % hex.count]
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}

/// The next school day with classes left in it.
struct DayPlan: Equatable {
    let day: Date
    /// Every class that day, by start time.
    let classes: [UpNext]
    /// The class on now, or the next one.
    let featured: UpNext

    var later: [UpNext] { classes.filter { $0.start > featured.start } }

    func laterTitle(now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "LATER TODAY" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(day, inSameDayAs: tomorrow) {
            return "ALSO TOMORROW"
        }
        return "ALSO " + day.formatted(.dateTime.weekday(.wide)).uppercased()
    }
}

enum TimetableReader {
    private struct File: Decodable {
        struct Subject: Decodable {
            let id: UUID
            let name: String?
            let color: Int?
        }
        struct Slot: Decodable {
            let subjectID: UUID
            let weekday: Int?
            let start: Int?
            let end: Int?
            let room: String?
        }
        let subjects: [Subject]?
        let slots: [Slot]?
    }

    static var fileURL: URL {
        var home = FileManager.default.homeDirectoryForCurrentUser
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            home = URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return home.appendingPathComponent("Library/Application Support/Timetable Widget/timetable.json")
    }

    static var isAvailable: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    /// The first day, from today, that still has a class to come (or on now).
    static func plan(after now: Date = Date(), calendar: Calendar = .current) -> DayPlan? {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        let subjects = Dictionary((file.subjects ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let today = calendar.startOfDay(for: now)
        for offset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let weekday = ((calendar.component(.weekday, from: day) + 5) % 7) + 1  // 1 = Monday
            let classes: [UpNext] = (file.slots ?? []).compactMap { slot in
                guard slot.weekday == weekday, let s = slot.start, let e = slot.end, e > s,
                      let subject = subjects[slot.subjectID],
                      let start = calendar.date(byAdding: .minute, value: s, to: day),
                      let end = calendar.date(byAdding: .minute, value: e, to: day) else { return nil }
                return UpNext(name: subject.name ?? "Class", room: slot.room ?? "",
                              colorIndex: subject.color ?? 0, start: start, end: end)
            }.sorted { $0.start < $1.start }
            if let featured = classes.first(where: { $0.end > now }) {
                return DayPlan(day: day, classes: classes, featured: featured)
            }
        }
        return nil
    }

    /// The class on now, or the next one in the coming week.
    static func next(after now: Date = Date()) -> UpNext? { plan(after: now)?.featured }
}
