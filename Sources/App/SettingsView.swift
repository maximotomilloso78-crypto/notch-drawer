import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Text("Move your pointer to the notch to open the drawer. Swipe sideways with two fingers, or click the dots, to change page. Drag files onto the notch to keep them on the shelf.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Music", isOn: $prefs.showMusic)
                Toggle("Schedule", isOn: $prefs.showSchedule)
                    .disabled(!TimetableReader.isAvailable)
                    .help(TimetableReader.isAvailable ? "Your classes from Timetable Widget" : "Needs the Timetable Widget app")
                Toggle("Timer", isOn: $prefs.showTimer)
                Toggle("Mirror", isOn: $prefs.showMirror)
            } header: {
                Text("Pages")
            } footer: {
                Text("Files is always there, for drag and drop.").font(.caption).foregroundStyle(.secondary)
            }

            Section("Beside the notch") {
                Toggle("Show the song that's playing", isOn: $prefs.showLiveActivity)
                Toggle("Show a new song's name for a moment", isOn: $prefs.songPeek)
                Toggle("Remind me 10 minutes before a class", isOn: $prefs.classReminder)
                    .disabled(!TimetableReader.isAvailable)
                Toggle("Show the charge when you plug in", isOn: $prefs.powerAlerts)
                    .help("Also warns you when the battery drops to 20, 10 and 5 percent")
                Toggle("Tap feedback on the trackpad", isOn: $prefs.haptics)
            }

            Section {
                Toggle("Show the song on the Lock Screen", isOn: $prefs.lockScreenMusic)
            } header: {
                Text("Lock Screen")
            } footer: {
                Text("Anyone at your Mac can see the song and use the buttons while it's locked.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Lyrics") {
                Text("Lyrics come from LRCLIB, a free lyrics library. When you turn lyrics on, the song's name and artist are sent to it to find them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                HStack {
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit Notch Drawer") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 600)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}
