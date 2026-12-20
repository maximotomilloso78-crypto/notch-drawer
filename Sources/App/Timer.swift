import AppKit

/// The countdown timer. It keeps running while the drawer is closed, with a bubble beside the notch.
final class TimerModel: ObservableObject {
    /// What the ruler is set to, 1 to 60 minutes.
    @Published var minutes: Int {
        didSet { if persists { UserDefaults.standard.set(minutes, forKey: "timerMinutes") } }
    }
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var total: TimeInterval = 0
    /// Set for a few seconds when it rings.
    @Published private(set) var finishedAt: Date?

    private let persists: Bool
    private var alarm: Timer?

    init(persists: Bool = true) {
        self.persists = persists
        let saved = persists ? UserDefaults.standard.integer(forKey: "timerMinutes") : 0
        minutes = (1...60).contains(saved) ? saved : 5
    }

    var isRunning: Bool { endDate != nil }
    var isActive: Bool { endDate != nil || pausedRemaining != nil }

    func remaining(at now: Date = Date()) -> TimeInterval {
        if let endDate { return max(0, endDate.timeIntervalSince(now)) }
        if let pausedRemaining { return pausedRemaining }
        return TimeInterval(minutes * 60)
    }

    /// 1 when it starts, 0 when it rings.
    func progress(at now: Date = Date()) -> Double {
        total > 0 ? remaining(at: now) / total : 0
    }

    func start() {
        finishedAt = nil
        if let paused = pausedRemaining {
            pausedRemaining = nil
            endDate = Date().addingTimeInterval(paused)
        } else {
            total = TimeInterval(minutes * 60)
            endDate = Date().addingTimeInterval(total)
        }
        scheduleAlarm()
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        self.endDate = nil
        alarm?.invalidate()
        alarm = nil
    }

    func reset() {
        endDate = nil
        pausedRemaining = nil
        finishedAt = nil
        alarm?.invalidate()
        alarm = nil
    }

    func dismissFinished() { finishedAt = nil }

    private func scheduleAlarm() {
        alarm?.invalidate()
        guard let endDate else { return }
        let timer = Timer(fire: endDate, interval: 0, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(timer, forMode: .common)
        alarm = timer
    }

    private func finish() {
        alarm = nil
        endDate = nil
        pausedRemaining = nil
        let now = Date()
        finishedAt = now
        NSSound(named: "Glass")?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            if self?.finishedAt == now { self?.finishedAt = nil }
        }
    }

    /// 754 → "12:34"
    static func format(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds).rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// For the README pictures.
    func preview(remaining: TimeInterval, total: TimeInterval) {
        self.total = total
        endDate = Date().addingTimeInterval(remaining)
    }
}
