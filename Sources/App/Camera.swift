import AVFoundation
import SwiftUI

/// The mirror: the built-in camera, only running while the Mirror page is showing.
final class CameraController: ObservableObject {
    enum Problem { case denied, noCamera }

    @Published private(set) var isOn = false
    @Published private(set) var problem: Problem?

    /// Made the first time you open the Mirror, so the camera parts of macOS stay unloaded until then.
    private(set) lazy var session: AVCaptureSession = {
        let session = AVCaptureSession()
        errorObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] _ in
            self?.sync()  // start again if it's meant to be on
        }
        return session
    }()
    /// One preview for the app's whole life. Making and dropping a new one on every visit
    /// could leave the mirror black after a few goes.
    private(set) lazy var previewLayer: AVCaptureVideoPreviewLayer = {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }()

    private let queue = DispatchQueue(label: "notchdrawer.camera")
    private let lock = NSLock()
    private var wanted = false
    private var configured = false
    private var errorObserver: NSObjectProtocol?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            turn(on: true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { granted ? self.turn(on: true) : (self.problem = .denied) }
            }
        default:
            problem = .denied
        }
    }

    func stop() {
        guard isOn else { return }
        turn(on: false)
    }

    private func turn(on: Bool) {
        if on {
            guard configure() else {
                problem = .noCamera
                return
            }
            problem = nil
        }
        isOn = on
        lock.lock()
        wanted = on
        lock.unlock()
        sync()
    }

    /// Brings the camera in line with the latest request. Requests run in order on one queue
    /// and each looks at the newest wish, so quick on/off/on can't leave it stuck.
    private func sync() {
        guard configured else { return }
        let session = self.session
        queue.async { [self] in
            lock.lock()
            let want = wanted
            lock.unlock()
            if want && !session.isRunning {
                session.startRunning()
            } else if !want && session.isRunning {
                session.stopRunning()
            }
        }
    }

    private func configure() -> Bool {
        if configured { return true }
        // Prefer the Mac's own camera over an iPhone used as a webcam.
        let builtIn = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified
        ).devices.first
        guard let device = builtIn ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return false }
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        session.commitConfiguration()
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        configured = true
        return true
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Shows the camera's one preview layer, flipped like a mirror, with rounded corners.
struct CameraPreview: NSViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> PreviewView { PreviewView(preview: layer, cornerRadius: cornerRadius) }
    func updateNSView(_ view: PreviewView, context: Context) {}

    final class PreviewView: NSView {
        private let preview: AVCaptureVideoPreviewLayer

        init(preview: AVCaptureVideoPreviewLayer, cornerRadius: CGFloat) {
            self.preview = preview
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.cornerRadius = cornerRadius
            layer?.cornerCurve = .continuous
            layer?.addSublayer(preview)  // moves it here from wherever it was shown last
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        /// Clicks go to the drawer, not the video.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview.frame = bounds
            CATransaction.commit()
        }
    }
}
