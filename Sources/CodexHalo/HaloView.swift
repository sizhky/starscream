import AppKit
import QuartzCore

final class HaloView: NSView {
    private let glowLayer = CAShapeLayer()
    private let coreLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        glowLayer.fillColor = NSColor.clear.cgColor
        glowLayer.strokeColor = NSColor(
            calibratedRed: 0,
            green: 1,
            blue: 0.30,
            alpha: 0.62
        ).cgColor
        glowLayer.lineWidth = 24
        glowLayer.shadowColor = NSColor.systemGreen.cgColor
        glowLayer.shadowRadius = 54
        glowLayer.shadowOpacity = 1
        glowLayer.shadowOffset = .zero

        coreLayer.fillColor = NSColor.clear.cgColor
        coreLayer.strokeColor = NSColor(
            calibratedRed: 0.18,
            green: 1,
            blue: 0.38,
            alpha: 1
        ).cgColor
        coreLayer.lineWidth = 12
        coreLayer.shadowColor = NSColor.systemGreen.cgColor
        coreLayer.shadowRadius = 24
        coreLayer.shadowOpacity = 1
        coreLayer.shadowOffset = .zero

        layer?.addSublayer(glowLayer)
        layer?.addSublayer(coreLayer)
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
        animation.values = [0.18, 1, 0.38, 1, 0.18]
        animation.keyTimes = [0, 0.18, 0.5, 0.82, 1]
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeIn),
        ]
        return animation
    }
}
