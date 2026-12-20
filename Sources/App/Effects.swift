import AppKit
import SwiftUI

/// Hands memory the app has finished with back to macOS straight away, instead of whenever
/// macOS asks for it. Called a moment after the drawer or the Lock Screen player goes away.
enum Memory {
    private static var pending: DispatchWorkItem?

    static func trimSoon(after seconds: TimeInterval = 2) {
        pending?.cancel()
        let work = DispatchWorkItem { _ = malloc_zone_pressure_relief(nil, 0) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

// MARK: - Aurora

/// Soft light in the album's colors that slowly drifts, like the glow behind a song in
/// Apple Music. macOS's graphics system moves it on its own, so the app stays asleep, and it
/// holds still when "Reduce motion" is on.
struct Aurora: View {
    let colors: [NSColor]
    var intensity: Double = 1
    /// Rounds the bottom corners (the drawer's shape).
    var bottomRadius: CGFloat = 0
    /// Drifts slowly. Off over a blur: moving light makes macOS redo the blur on every frame.
    var moving = true
    @Environment(\.isStill) private var isStill

    var body: some View {
        if isStill {
            StillAurora(colors: colors)
                .opacity(intensity)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: bottomRadius, bottomTrailingRadius: bottomRadius))
        } else {
            // Its own layers do the fading and rounding, which works however SwiftUI hosts them.
            AuroraLayers(colors: colors, intensity: intensity, bottomRadius: bottomRadius, moving: moving)
        }
    }

    /// Where each patch of light sits, as a fraction of the space (top-left origin).
    fileprivate static let spots: [CGPoint] = [CGPoint(x: 0.18, y: 0.35), CGPoint(x: 0.82, y: 0.55), CGPoint(x: 0.5, y: 0.9)]
    fileprivate static let fallback = [NSColor(white: 0.5, alpha: 1)]
}

private struct StillAurora: View {
    let colors: [NSColor]

    var body: some View {
        GeometryReader { geo in
            let side = max(geo.size.width, geo.size.height) * 0.9
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let color = Color(nsColor: colors.isEmpty ? Aurora.fallback[0] : colors[i % colors.count])
                    Circle()
                        .fill(color.opacity(0.7))
                        .frame(width: side * 0.55, height: side * 0.55)
                        .blur(radius: side * 0.16)
                        .position(x: geo.size.width * Aurora.spots[i].x, y: geo.size.height * Aurora.spots[i].y)
                }
            }
        }
        .clipped()
    }
}

private struct AuroraLayers: NSViewRepresentable {
    let colors: [NSColor]
    let intensity: Double
    let bottomRadius: CGFloat
    let moving: Bool

    func makeNSView(context: Context) -> AuroraView { AuroraView(moving: moving) }

    func updateNSView(_ view: AuroraView, context: Context) {
        view.set(colors: colors)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.opacity = Float(intensity)
        view.layer?.cornerRadius = bottomRadius
        view.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]  // the bottom ones
        CATransaction.commit()
    }
}

final class AuroraView: NSView {
    private let blobs = (0..<3).map { _ in CAGradientLayer() }
    private var colors: [NSColor] = []
    private let allowedToMove: Bool
    private var moving = false

    /// The light moves so slowly that a few frames a second look smooth, and redrawing the
    /// screen (and the blur under it) less often saves a lot of energy.
    private static let slow = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)

    /// Seconds for one loop of each patch; different, so the pattern never quite repeats.
    private static let periods: [CFTimeInterval] = [17, 23, 29]

    init(moving: Bool = true) {
        allowedToMove = moving
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        for blob in blobs {
            blob.type = .radial
            blob.startPoint = CGPoint(x: 0.5, y: 0.5)
            blob.endPoint = CGPoint(x: 1, y: 1)
            blob.locations = [0, 0.45, 1]
            layer?.addSublayer(blob)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = max(bounds.width, bounds.height) * 0.9
        for (i, blob) in blobs.enumerated() {
            let spot = Aurora.spots[i]
            blob.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            blob.position = CGPoint(x: bounds.width * spot.x, y: bounds.height * (1 - spot.y))
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { startMoving() }
    }

    func set(colors new: [NSColor]) {
        guard new != colors else { return }
        let first = colors.isEmpty
        colors = new
        let list = new.isEmpty ? Aurora.fallback : new
        CATransaction.begin()
        CATransaction.setAnimationDuration(first ? 0 : 1.2)
        CATransaction.setDisableActions(first)
        for (i, blob) in blobs.enumerated() {
            let color = list[i % list.count]
            blob.colors = [color.withAlphaComponent(0.85).cgColor, color.withAlphaComponent(0.32).cgColor,
                           color.withAlphaComponent(0).cgColor]
        }
        CATransaction.commit()
    }

    /// Each patch wanders around its spot and breathes in and out. The wandering moves the
    /// layer's anchor, so it scales with the view and needs no restart when the size changes.
    private func startMoving() {
        guard allowedToMove, !moving, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        moving = true
        let now = CACurrentMediaTime()
        for (i, blob) in blobs.enumerated() {
            let wander = CAKeyframeAnimation(keyPath: "anchorPoint")
            let turn = i % 2 == 0 ? 1.0 : -1.0
            wander.values = [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5 + 0.16 * turn, y: 0.42),
                             CGPoint(x: 0.5 + 0.06 * turn, y: 0.32), CGPoint(x: 0.5 - 0.12 * turn, y: 0.4),
                             CGPoint(x: 0.5, y: 0.5)].map { NSValue(point: $0) }
            wander.duration = Self.periods[i]
            wander.calculationMode = .cubic
            wander.repeatCount = .infinity
            wander.beginTime = now - Double(i) * 4
            wander.preferredFrameRateRange = Self.slow
            blob.add(wander, forKey: "wander")

            let breathe = CABasicAnimation(keyPath: "transform.scale")
            breathe.fromValue = 0.85
            breathe.toValue = 1.12
            breathe.duration = Self.periods[i] / 2.6
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breathe.beginTime = now - Double(i) * 2
            breathe.preferredFrameRateRange = Self.slow
            blob.add(breathe, forKey: "breathe")
        }
    }
}

// MARK: - Transitions

private struct Blurred: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

extension AnyTransition {
    /// Comes into focus as it appears.
    static func blur(_ radius: CGFloat) -> AnyTransition {
        .modifier(active: Blurred(radius: radius), identity: Blurred(radius: 0))
    }
}
