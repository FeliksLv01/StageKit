#if canImport(UIKit)
import UIKit

@MainActor
final class PageLayoutRow: UIView {
    private weak var content: UIView?
    private var style: PagePlacementStyle?
    private var installed: [NSLayoutConstraint] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    override func willRemoveSubview(_ subview: UIView) {
        if content === subview { clearStyle() }
        super.willRemoveSubview(subview)
    }

    isolated deinit { NSLayoutConstraint.deactivate(installed) }

    func detach() {
        if let content, content.superview === self { content.removeFromSuperview() }
        else { clearStyle() }
    }

    private func clearStyle() {
        NSLayoutConstraint.deactivate(installed)
        installed.removeAll()
        content = nil
        style = nil
    }

    func configure(_ view: UIView, style: PagePlacementStyle) -> Bool {
        let mounting = content !== view || view.superview !== self
        guard mounting || self.style != style else { return false }
        if mounting {
            detach()
            (view.superview as? PageLayoutRow)?.detach()
            addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            content = view
        } else {
            NSLayoutConstraint.deactivate(installed)
        }
        self.style = style
        var rules = [
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        let sized = style.width != nil || style.widthFraction != nil || style.maxWidth != nil
        switch style.alignment ?? (sized ? .center : .fill) {
        case .fill where !sized:
            rules += [view.leadingAnchor.constraint(equalTo: leadingAnchor), view.trailingAnchor.constraint(equalTo: trailingAnchor)]
        case .leading: rules.append(view.leadingAnchor.constraint(equalTo: leadingAnchor))
        case .trailing: rules.append(view.trailingAnchor.constraint(equalTo: trailingAnchor))
        case .center, .fill: rules.append(view.centerXAnchor.constraint(equalTo: centerXAnchor))
        }
        if let width = style.width { rules.append(view.widthAnchor.constraint(equalToConstant: width)) }
        if let fraction = style.widthFraction {
            let width = view.widthAnchor.constraint(equalTo: widthAnchor, multiplier: fraction)
            if style.maxWidth != nil { width.priority = .defaultHigh }
            rules.append(width)
        }
        if let max = style.maxWidth { rules.append(view.widthAnchor.constraint(lessThanOrEqualToConstant: max)) }
        if let height = style.height { rules.append(view.heightAnchor.constraint(equalToConstant: height)) }
        if let ratio = style.aspectRatio { rules.append(view.widthAnchor.constraint(equalTo: view.heightAnchor, multiplier: ratio)) }
        for rule in rules { rule.identifier = "PageComponentKit.placement" }
        installed = rules
        NSLayoutConstraint.activate(rules)
        return mounting
    }
}
#endif
