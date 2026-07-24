import AppKit
import CodexHaloCore
import QuartzCore

final class HaloView: NSView {
    private let glowLayer = CAShapeLayer()
    private let coreLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        glowLayer.fillColor = NSColor.clear.cgColor
        glowLayer.lineWidth = 24
        glowLayer.shadowRadius = 54
        glowLayer.shadowOpacity = 1
        glowLayer.shadowOffset = .zero

        coreLayer.fillColor = NSColor.clear.cgColor
        coreLayer.lineWidth = 12
        coreLayer.shadowRadius = 24
        coreLayer.shadowOpacity = 1
        coreLayer.shadowOffset = .zero

        layer?.addSublayer(glowLayer)
        layer?.addSublayer(coreLayer)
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
        [glowLayer, coreLayer].forEach {
            $0.removeAllAnimations()
            $0.opacity = 0
            $0.add(opacityAnimation(duration: duration), forKey: "halo")
        }
    }

    func setColor(_ color: NSColor) {
        let rgb = color.usingColorSpace(.deviceRGB) ?? .systemGreen
        glowLayer.strokeColor = rgb.withAlphaComponent(0.62).cgColor
        glowLayer.shadowColor = rgb.cgColor
        coreLayer.strokeColor = rgb.cgColor
        coreLayer.shadowColor = rgb.cgColor
    }

    func stop() {
        [glowLayer, coreLayer].forEach {
            $0.removeAllAnimations()
            $0.opacity = 0
        }
    }

    private func updatePaths() {
        let inset: CGFloat = 8
        let path = CGPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            cornerWidth: 18,
            cornerHeight: 18,
            transform: nil
        )
        [glowLayer, coreLayer].forEach {
            $0.frame = bounds
            $0.path = path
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
}
