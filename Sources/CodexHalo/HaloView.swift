import AppKit
import CodexHaloCore
import QuartzCore

final class HaloView: NSView {
    private static let falloffStopCount = 32
    /// How far the glow reaches inward, as a share of the SHORTER screen edge.
    /// One share of one dimension gives all four edges the same depth. A share
    /// of each edge's own length made the sides twice as deep on a wide screen.
    private static let bloomFraction: CGFloat = 0.05
    /// Share of the band held at full alpha before the fade starts. A solid rim
    /// raises brightness without pushing the glow further toward the centre.
    private static let solidHoldFraction = 0.25
    private static let peakAlpha = 0.95

    /// Alpha at `progress` through the band, where 0 is the bezel and 1 is the
    /// inner limit set by `bloomFraction`.
    private static func alpha(atDepth progress: Double) -> Double {
        guard progress > solidHoldFraction else { return peakAlpha }
        let fade = (progress - solidHoldFraction) / (1 - solidHoldFraction)
        // Raised cosine, as in HaloPulse: slope is zero at both ends, so the
        // solid rim joins the fade without a corner and the tail reaches zero
        // smoothly. A power curve would kink where the solid band ends.
        return peakAlpha * (1 + cos(Double.pi * fade)) / 2
    }

    /// Seconds an unanswered halo takes to reach full intensity.
    private static let rampDuration: TimeInterval = 300

    private let glowLayers = (0..<4).map { _ in CAGradientLayer() }
    /// Holds the build-up animation. It outlives per-cycle `show` calls, so a
    /// rotation between applications does not restart the ramp.
    private let rampLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        layer?.addSublayer(rampLayer)
        glowLayers.forEach { rampLayer.addSublayer($0) }
        setColor(
            NSColor(calibratedRed: 0.18, green: 1, blue: 0.38, alpha: 1)
        )
        updatePaths()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func layout() {
        super.layout()
        updatePaths()
    }

    func show(duration: TimeInterval) {
        if rampLayer.animation(forKey: "ramp") == nil {
            rampLayer.add(rampAnimation(), forKey: "ramp")
        }
        glowLayers.forEach {
            $0.removeAllAnimations()
            $0.opacity = 0
            $0.add(opacityAnimation(duration: duration), forKey: "halo")
        }
    }

    func setColor(_ color: NSColor) {
        let rgb = color.usingColorSpace(.deviceRGB) ?? .systemGreen
        // Three stops make two straight alpha ramps, so the eye sees a kink at
        // each joint. Sample one smooth curve instead.
        let stops = (0...Self.falloffStopCount).map { step in
            Self.alpha(atDepth: Double(step) / Double(Self.falloffStopCount))
        }
        glowLayers.forEach {
            $0.colors = stops.map { rgb.withAlphaComponent(CGFloat($0)).cgColor }
            $0.locations = (0...Self.falloffStopCount).map {
                NSNumber(value: Double($0) / Double(Self.falloffStopCount))
            }
        }
    }

    func stop() {
        rampLayer.removeAnimation(forKey: "ramp")
        glowLayers.forEach {
            $0.removeAllAnimations()
            $0.opacity = 0
        }
    }

    private func updatePaths() {
        rampLayer.frame = bounds
        let bloom = min(bounds.width, bounds.height) * Self.bloomFraction
        let gradientFrames = [
            CGRect(x: 0, y: 0, width: bounds.width, height: bloom),
            CGRect(x: 0, y: bounds.height - bloom, width: bounds.width, height: bloom),
            CGRect(x: 0, y: 0, width: bloom, height: bounds.height),
            CGRect(x: bounds.width - bloom, y: 0, width: bloom, height: bounds.height),
        ]
        let gradientDirections: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)),
            (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)),
            (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)),
            (CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5)),
        ]
        for (layer, frame) in zip(glowLayers, gradientFrames) {
            layer.frame = frame
        }
        for (layer, direction) in zip(glowLayers, gradientDirections) {
            (layer.startPoint, layer.endPoint) = direction
        }
    }

    private func opacityAnimation(duration: TimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        let values = HaloPulse.opacityValues()
        let sampleCount = values.count - 1
        animation.values = values
        animation.keyTimes = (0...sampleCount).map {
            NSNumber(value: Double($0) / Double(sampleCount))
        }
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.calculationMode = .linear
        return animation
    }

    private func rampAnimation() -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        let values = HaloPulse.rampValues()
        animation.values = values
        animation.keyTimes = (0..<values.count).map {
            NSNumber(value: Double($0) / Double(values.count - 1))
        }
        animation.duration = Self.rampDuration
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        animation.calculationMode = .linear
        return animation
    }
}
