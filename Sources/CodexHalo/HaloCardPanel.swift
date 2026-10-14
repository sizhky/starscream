import AppKit

struct HaloCard {
    let key: String
    let label: String
    let color: NSColor
    let snoozeMinutes: Int
}

/// Pending halos as cards at the top centre of a screen.
/// Collapsed: the current card in front, up to two cards peeking below it.
/// Hover: every card in one column, in pending order, so the cycle does not
/// move a card under the pointer.
/// `nonactivatingPanel` lets a click run a button without taking focus.
final class HaloCardPanel: NSPanel {
    var onGo: ((String) -> Void)?
    var onDismiss: ((String) -> Void)?
    var onSnooze: ((String) -> Void)?

    /// Distance from the top edge; clears the menu bar and the tmux status line.
    private static let topInset: CGFloat = 64
    private static let cardHeight: CGFloat = 40
    private static let gap: CGFloat = 8
    private static let peek: CGFloat = 7
    private static let peekInset: CGFloat = 14
    private static let maxPeeks = 2

    private let container = FlippedView()
    private var views: [String: HaloCardView] = [:]
    private var order: [String] = []
    private var currentKey: String?
    private var cardWidth: CGFloat = 0
    private var expanded = false
    private var screenFrame = NSRect.zero

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        contentView = container
        container.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override var canBecomeMain: Bool { false }

    func show(cards: [HaloCard], currentKey: String?, on screen: NSScreen) {
        guard !cards.isEmpty else {
            orderOut(nil)
            return
        }
        screenFrame = screen.frame
        self.currentKey = currentKey
        order = cards.map(\.key)
        for key in Set(views.keys).subtracting(order) {
            views.removeValue(forKey: key)?.removeFromSuperview()
        }
        for card in cards {
            let view = views[card.key] ?? {
                let view = HaloCardView()
                view.onGo = { [weak self] in self?.onGo?(card.key) }
                view.onDismiss = { [weak self] in self?.onDismiss?(card.key) }
                view.onSnooze = { [weak self] in self?.onSnooze?(card.key) }
                container.addSubview(view)
                views[card.key] = view
                return view
            }()
            view.update(label: card.label, color: card.color, snoozeMinutes: card.snoozeMinutes)
        }
        let maximum = screen.frame.width - 80
        cardWidth = min(maximum, order.compactMap { views[$0]?.fittingWidth }.max() ?? 0)
        layoutCards(animated: false)
        orderFrontRegardless()
    }

    override func mouseEntered(with event: NSEvent) {
        expanded = true
        layoutCards(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        expanded = false
        layoutCards(animated: true)
    }

    private func layoutCards(animated: Bool) {
        let count = CGFloat(order.count)
        let height = expanded
            ? count * Self.cardHeight + (count - 1) * Self.gap
            : Self.cardHeight + Self.peek * CGFloat(min(order.count - 1, Self.maxPeeks))
        // Grow before the cards open; shrink after they close.
        let panelFrame = NSRect(
            x: screenFrame.midX - cardWidth / 2,
            y: screenFrame.maxY - Self.topInset - height,
            width: cardWidth,
            height: height
        )
        if expanded || !animated { setFrame(panelFrame, display: true) }

        let start = order.firstIndex(of: currentKey ?? "") ?? 0
        let depthOrder = Array(order[start...] + order[..<start])
        // Front card last, so it draws on top.
        container.subviews = depthOrder.reversed().compactMap { views[$0] }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = animated ? 0.18 : 0
            context.allowsImplicitAnimation = true
            for (depth, key) in depthOrder.enumerated() {
                guard let view = views[key] else { continue }
                let index = expanded ? order.firstIndex(of: key) ?? depth : depth
                let target = animated ? view.animator() : view
                target.frame = cardFrame(index: index)
                target.alphaValue = expanded || depth <= Self.maxPeeks
                    ? 1 - (expanded ? 0 : 0.22 * CGFloat(depth))
                    : 0
                view.showsContent = expanded || depth == 0
                view.isCurrent = key == currentKey
            }
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.expanded, animated else { return }
                self.setFrame(panelFrame, display: true)
            }
        })
    }

    private func cardFrame(index: Int) -> NSRect {
        guard !expanded else {
            return NSRect(
                x: 0,
                y: CGFloat(index) * (Self.cardHeight + Self.gap),
                width: cardWidth,
                height: Self.cardHeight
            )
        }
        let depth = CGFloat(min(index, Self.maxPeeks))
        return NSRect(
            x: Self.peekInset * depth,
            y: Self.peek * depth,
            width: cardWidth - 2 * Self.peekInset * depth,
            height: Self.cardHeight
        )
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class HaloCardView: NSView {
    var onGo: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onSnooze: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let stack = NSStackView()
    private let snooze = NSButton(title: "Snooze", target: nil, action: nil)

    var showsContent = true {
        didSet { stack.isHidden = !showsContent }
    }

    var isCurrent = false {
        didSet { layer?.borderWidth = isCurrent ? 2.5 : 1 }
    }

    var fittingWidth: CGFloat { stack.fittingSize.width }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.92).cgColor

        label.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let go = NSButton(title: "Go", target: self, action: #selector(goPressed))
        snooze.target = self
        snooze.action = #selector(snoozePressed)
        let dismiss = NSButton(title: "Dismiss", target: self, action: #selector(dismissPressed))
        // Gravity areas keep the buttons at the right edge on a wide card.
        stack.setViews([label], in: .leading)
        stack.setViews([go, snooze, dismiss], in: .trailing)
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func update(label text: String, color: NSColor, snoozeMinutes: Int) {
        label.stringValue = text
        snooze.title = "Snooze \(snoozeMinutes)m"
        layer?.borderColor = color.cgColor
    }

    @objc private func goPressed() { onGo?() }
    @objc private func snoozePressed() { onSnooze?() }
    @objc private func dismissPressed() { onDismiss?() }
}
