import AppKit
import UniformTypeIdentifiers

/// Files you dropped on the notch. Only their locations are kept: the files stay where they are.
final class TrayStore: ObservableObject {
    @Published private(set) var files: [URL] = []

    private let key = "trayFiles"
    private let persists: Bool

    init(persists: Bool = true) {
        self.persists = persists
        guard persists else { return }
        files = (UserDefaults.standard.stringArray(forKey: key) ?? []).map { URL(fileURLWithPath: $0) }
        prune()
    }

    func add(_ urls: [URL]) {
        var changed = false
        for url in urls {
            let file = ((url as NSURL).filePathURL ?? url).standardizedFileURL
            guard file.isFileURL, !files.contains(file) else { continue }
            files.append(file)
            changed = true
        }
        if changed { save() }
    }

    func remove(_ url: URL) {
        files.removeAll { $0 == url }
        save()
    }

    func clear() {
        files.removeAll()
        save()
    }

    /// Forgets files that were moved or deleted since.
    func prune() {
        let kept = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        if kept != files {
            files = kept
            save()
        }
    }

    private func save() {
        guard persists else { return }
        UserDefaults.standard.set(files.map(\.path), forKey: key)
    }

    // MARK: Helpers

    /// Reads the file locations out of a drop.
    static func fileURLs(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let value = item as? URL {
                    url = value
                }
                if let url {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(urls) }
    }

    static func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: urls)
    }

    func setPreview(_ urls: [URL]) { files = urls }
}
