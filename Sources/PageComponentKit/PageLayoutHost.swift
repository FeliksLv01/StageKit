#if canImport(UIKit)
import UIKit

/// Regions with the same column share one vertical stack.
public struct PageColumn: Hashable, Sendable {
    public enum Anchor: Hashable, Sendable { case fill, top, center, bottom }

    public let anchor: Anchor
    public let inset: CGFloat
    public let offsetY: CGFloat
    public let spacing: CGFloat
    public let safeArea: Bool
    public let zIndex: Int

    public init(_ anchor: Anchor, inset: CGFloat = 0, offsetY: CGFloat = 0, spacing: CGFloat = 0,
                safeArea: Bool = false, zIndex: Int = 0) {
        self.anchor = anchor
        self.inset = inset
        self.offsetY = offsetY
        self.spacing = spacing
        self.safeArea = safeArea
        self.zIndex = zIndex
    }
}

public struct PageRegionLayout {
    public let column: PageColumn
    public let order: Int

    public init(_ column: PageColumn, order: Int = 0) {
        self.column = column
        self.order = order
    }
}

@MainActor
public final class PageLayoutHost<Definition: PageDefinition>: UIView where Definition.Content == UIView {
    private let layout: (Definition.Region) -> PageRegionLayout
    private let minimumVerticalGap: CGFloat?
    private var columns: [PageColumn: HitThroughStack] = [:]
    private var rows: [PageComponentID: PageLayoutRow] = [:]
    private var mountActions: [PageComponentID: (PageRuntime<Definition>) -> Void] = [:]

    public init(minimumVerticalGap: CGFloat? = nil, regionLayout: @escaping (Definition.Region) -> PageRegionLayout) {
        self.minimumVerticalGap = minimumVerticalGap
        layout = regionLayout
        super.init(frame: .zero)
        layoutMargins = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func onMount<C: PageComponent>(_ component: C.Type, perform: @escaping (C.Content) -> Void)
    where C.State == Definition.State {
        mountActions[component.id] = { runtime in
            if let view = runtime.view(for: component) { perform(view) }
        }
    }

    public func render(_ runtime: PageRuntime<Definition>) {
        let placements = runtime.placements
        let ids = Set(placements.map(\.component))
        for id in rows.keys where !ids.contains(id) {
            let row = rows.removeValue(forKey: id)
            row?.detach()
            row?.removeFromSuperview()
        }

        var groups: [PageColumn: [(order: Int, placement: PagePlacement<Definition.Region>)]] = [:]
        var columnOrder: [PageColumn] = []
        for placement in placements {
            let region = layout(placement.region)
            if groups[region.column] == nil { columnOrder.append(region.column) }
            groups[region.column, default: []].append((region.order, placement))
        }
        for key in columns.keys where groups[key] == nil {
            columns.removeValue(forKey: key)?.removeFromSuperview()
        }
        // Swift's stable sort retains declaration order for equal z-indices and region orders.
        for (layer, column) in columnOrder.sorted(by: { $0.zIndex < $1.zIndex }).enumerated() {
            let stack = columns[column] ?? makeStack(for: column)
            if subviews[layer] !== stack { insertSubview(stack, at: layer) }
            let entries = groups[column, default: []].sorted { $0.order < $1.order }
            for (index, entry) in entries.enumerated() {
                let placement = entry.placement
                guard let view = runtime.view(for: placement) else {
                    preconditionFailure("Missing mounted view for \(placement.component.rawValue)")
                }
                let row = rows[placement.component] ?? PageLayoutRow()
                rows[placement.component] = row
                if !stack.arrangedSubviews.indices.contains(index) || stack.arrangedSubviews[index] !== row {
                    if row.superview !== stack { row.removeFromSuperview() }
                    else { stack.removeArrangedSubview(row) }
                    stack.insertArrangedSubview(row, at: index)
                }
                let mounted = row.configure(view, style: placement.style)
                let spacing = placement.style.spacingAfter ?? UIStackView.spacingUseDefault
                if stack.customSpacing(after: row) != spacing { stack.setCustomSpacing(spacing, after: row) }
                if mounted { mountActions[placement.component]?(runtime) }
            }
        }
    }

    private func makeStack(for column: PageColumn) -> HitThroughStack {
        let stack = HitThroughStack()
        stack.axis = .vertical
        stack.spacing = column.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let guide = column.safeArea ? layoutMarginsGuide : nil
        let top = guide?.topAnchor ?? topAnchor
        let bottom = guide?.bottomAnchor ?? bottomAnchor
        var constraints = [
            stack.leadingAnchor.constraint(equalTo: guide?.leadingAnchor ?? leadingAnchor, constant: column.inset),
            stack.trailingAnchor.constraint(equalTo: guide?.trailingAnchor ?? trailingAnchor, constant: -column.inset),
        ]
        switch column.anchor {
        case .fill:
            constraints += [stack.topAnchor.constraint(equalTo: top), stack.bottomAnchor.constraint(equalTo: bottom)]
        case .top:
            constraints.append(stack.topAnchor.constraint(equalTo: top, constant: column.offsetY))
        case .center:
            constraints.append(stack.centerYAnchor.constraint(equalTo: guide?.centerYAnchor ?? centerYAnchor, constant: column.offsetY))
        case .bottom:
            constraints.append(stack.bottomAnchor.constraint(equalTo: bottom, constant: column.offsetY))
        }
        if let gap = minimumVerticalGap {
            for (neighbor, otherStack) in columns {
                let separation: NSLayoutConstraint
                switch (column.anchor, neighbor.anchor) {
                case (.top, .bottom):
                    separation = stack.bottomAnchor.constraint(lessThanOrEqualTo: otherStack.topAnchor, constant: -gap)
                case (.bottom, .top):
                    separation = otherStack.bottomAnchor.constraint(lessThanOrEqualTo: stack.topAnchor, constant: -gap)
                default: continue
                }
                separation.priority = .defaultHigh
                constraints.append(separation)
            }
        }
        NSLayoutConstraint.activate(constraints)
        columns[column] = stack
        return stack
    }
}

public extension PageLayoutHost where Definition.Region == PageColumn {
    convenience init(minimumVerticalGap: CGFloat? = nil) {
        self.init(minimumVerticalGap: minimumVerticalGap) { PageRegionLayout($0) }
    }
}

private final class HitThroughStack: UIStackView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
#endif
