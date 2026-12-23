// Liquid Glass under the cards of the glass look. A web page cannot sample the apps behind the panel, so AppKit draws each pane and the page draws only the words.
import AppKit

/// One pane as the page reports it (web/glass.ts): its centre and size in page points, and its turn in degrees, clockwise.
struct Pane: Equatable {
    /// `sheet` is the whole card, and what lies behind it stays in sight. A `band` on it has the colour of what happened.
    /// Glass on glass turns solid, so no other part of a card has a pane.
    enum Role: String { case sheet, band }
    let id: String, role: Role
    var x, y, w, h, radius, turn: Double
    var tint: String?

    init?(_ body: Any?) {
        guard let body = body as? [String: Any], let id = body["id"] as? String, let role = (body["role"] as? String).flatMap(Role.init) else { return nil }
        let number = { (key: String) in (body[key] as? NSNumber)?.doubleValue ?? 0 }
        self.id = id
        self.role = role
        (x, y, w, h) = (number("x"), number("y"), number("w"), number("h"))
        (radius, turn) = (number("radius"), number("turn"))
        tint = body["tint"] as? String
    }
}

@MainActor
final class GlassHost: NSView {
    private var views: [String: (pane: Pane, view: NSGlassEffectView)] = [:]

    /// Draws exactly these panes, the first one at the back. The page sends them on each frame of a move.
    func show(_ panes: [Pane]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ids = Set(panes.map(\.id))
        for (id, old) in views where !ids.contains(id) {
            old.view.removeFromSuperview()
            views[id] = nil
        }
        var below: NSView?
        for pane in panes {
            let old = views[pane.id], view = old?.view ?? NSGlassEffectView()
            if old?.pane != pane { draw(pane, in: view) }
            if old == nil {
                addSubview(view, positioned: below == nil ? .below : .above, relativeTo: below)
                // The page fades its words in as well (desk.css, desk-in).
                view.alphaValue = 0
                NSAnimationContext.runAnimationGroup { $0.duration = 0.2; view.animator().alphaValue = 1 }
            }
            views[pane.id] = (pane, view)
            below = view
        }
        CATransaction.commit()
    }

    private func draw(_ pane: Pane, in view: NSGlassEffectView) {
        // Regular glass blurs what lies behind to a flat grey. Clear glass burns the colour of a band.
        view.style = pane.role == .sheet ? .clear : .regular
        view.tintColor = switch pane.role {
        case .sheet: Self.veil
        case .band: pane.tint.flatMap(Self.colour)
        }
        view.cornerRadius = min(pane.radius, pane.w / 2, pane.h / 2)
        view.frameCenterRotation = 0  // A turned view would take the frame as its turned outline.
        view.frame = NSRect(x: pane.x - pane.w / 2, y: bounds.height - pane.y - pane.h / 2, width: pane.w, height: pane.h)
        view.frameCenterRotation = -pane.turn
    }

    /// Keeps text on the card readable over a white app in dark mode, and over a black app in light mode.
    /// At 0.6 the dark one made a card over a dark app look solid (30 against 31 of 255). The sheen and the shade of the words in desk.css make up for less.
    private static let veil = NSColor(name: nil) { look in
        look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.06, green: 0.07, blue: 0.11, alpha: 0.4) : NSColor(white: 1, alpha: 0.5)
    }

    /// "#5ee29a" as a colour.
    nonisolated static func colour(_ hex: String) -> NSColor? {
        let digits = hex.trimmingCharacters(in: .whitespaces).dropFirst()
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        return NSColor(srgbRed: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255, alpha: 0.75)
    }
}
