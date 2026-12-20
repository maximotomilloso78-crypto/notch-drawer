import Foundation

/// Settings, saved in UserDefaults.
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let store: UserDefaults

    // Pages in the drawer (Files is always there).
    @Published var showMusic: Bool { didSet { store.set(showMusic, forKey: "showMusic") } }
    @Published var showSchedule: Bool { didSet { store.set(showSchedule, forKey: "showSchedule") } }
    @Published var showTimer: Bool { didSet { store.set(showTimer, forKey: "showTimer") } }
    @Published var showMirror: Bool { didSet { store.set(showMirror, forKey: "showMirror") } }

    // Beside the closed notch.
    @Published var showLiveActivity: Bool { didSet { store.set(showLiveActivity, forKey: "showLiveActivity") } }
    @Published var classReminder: Bool { didSet { store.set(classReminder, forKey: "classReminder") } }
    @Published var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    @Published var powerAlerts: Bool { didSet { store.set(powerAlerts, forKey: "powerAlerts") } }
    @Published var songPeek: Bool { didSet { store.set(songPeek, forKey: "songPeek") } }

    // On the Lock Screen.
    @Published var lockScreenMusic: Bool { didSet { store.set(lockScreenMusic, forKey: "lockScreenMusic") } }

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [
            "showMusic": true, "showSchedule": true, "showTimer": true, "showMirror": true,
            "showLiveActivity": true, "classReminder": true, "haptics": true, "powerAlerts": true,
            "songPeek": true,
            "lockScreenMusic": true,
        ])
        showMusic = store.bool(forKey: "showMusic")
        showSchedule = store.bool(forKey: "showSchedule")
        showTimer = store.bool(forKey: "showTimer")
        showMirror = store.bool(forKey: "showMirror")
        showLiveActivity = store.bool(forKey: "showLiveActivity")
        classReminder = store.bool(forKey: "classReminder")
        haptics = store.bool(forKey: "haptics")
        powerAlerts = store.bool(forKey: "powerAlerts")
        songPeek = store.bool(forKey: "songPeek")
        lockScreenMusic = store.bool(forKey: "lockScreenMusic")
    }
}
