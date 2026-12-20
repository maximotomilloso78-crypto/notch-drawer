import AppKit
import SwiftUI

@main
enum NotchDrawerMain {
    static func main() {
        let args = CommandLine.arguments
        // `NotchDrawer --render <folder>` draws the drawer with sample data into PNGs (for the README).
        if let i = args.firstIndex(of: "--render"), args.indices.contains(i + 1) {
            _ = NSApplication.shared
            MainActor.assumeIsolated {
                PreviewRenderer.render(into: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)  // no Dock icon: it lives in the notch
        app.delegate = AppDelegate.shared
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()

    private let prefs = Preferences.shared
    private lazy var media = MediaController()
    private lazy var tray = TrayStore()
    private lazy var camera = CameraController()
    private lazy var timer = TimerModel()
    private var notch: NotchController?
    private var power: PowerMonitor?
    private var lockScreen: LockScreenController?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = NotchModel(prefs: prefs, media: media, tray: tray, camera: camera, timer: timer)
        let controller = NotchController(model: model)
        model.openSettings = { [weak self, weak controller] in
            controller?.close()
            self?.showSettings()
        }
        notch = controller

        let power = PowerMonitor()
        power.onChange = { [weak model] new, old in model?.powerChanged(to: new, from: old) }
        self.power = power
        lockScreen = LockScreenController(model: model)
        Memory.trimSoon(after: 5)  // what starting up needed and no longer does

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak controller] _ in controller?.reposition() }

        let args = CommandLine.arguments
        if args.contains("--charging") {
            // For checking the design: `--charging [percent]` shows the plugged-in flash.
            let percent = args.firstIndex(of: "--charging").flatMap { args.indices.contains($0 + 1) ? Int(args[$0 + 1]) : nil }
            model.showPower(PowerFlash(percent: percent ?? power.state?.percent ?? 84, charging: true, pluggedIn: true), for: 6)
        } else if args.contains("--lock-preview") {
            // For checking the design: shows the Lock Screen player for 10 seconds as if the Mac were
            // locked. `--lock-preview cover` or `--lock-preview lyrics` opens that after a moment.
            let next = args.firstIndex(of: "--lock-preview").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
            let mode: LockMode = next == "cover" ? .cover : (next == "lyrics" ? .lyrics : .card)
            lockScreen?.preview(seconds: 10, mode: mode, snapshot: args.firstIndex(of: "--snapshot").flatMap {
                args.indices.contains($0 + 1) ? URL(fileURLWithPath: args[$0 + 1]) : nil
            })
        } else if args.contains("--open") {
            // For checking the design without hovering: `--open [--page timer] [--snapshot file.png]`.
            let page = args.firstIndex(of: "--page").flatMap { args.indices.contains($0 + 1) ? Page(rawValue: args[$0 + 1]) : nil }
            controller.open(page: page, holdFor: 15)
            if let i = args.firstIndex(of: "--snapshot"), args.indices.contains(i + 1) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    controller.snapshot(to: URL(fileURLWithPath: args[i + 1]))
                }
            }
        } else if !UserDefaults.standard.bool(forKey: "launchedBefore") {
            UserDefaults.standard.set(true, forKey: "launchedBefore")
            showSettings()
            controller.open(holdFor: 2.5)  // show where it lives
        }
    }

    /// Opening the app again (from Finder or Spotlight) shows its settings, since it has no Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 600),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered, defer: false)
            window.title = "Notch Drawer"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(prefs: prefs))
            window.center()
            settingsWindow = window
            // Let it go when closed, so it takes no memory until it's opened again.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) {
                [weak self] _ in
                DispatchQueue.main.async { self?.settingsWindow = nil }
            }
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
