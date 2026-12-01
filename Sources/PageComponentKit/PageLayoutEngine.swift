import CoreGraphics
import Foundation

/// Proposed dimensions passed down from a parent layout node to its child.
/// A `nil` dimension requests the child's ideal (intrinsic) size along that axis.
public struct PageProposedSize: Equatable, Sendable {
    public var width: CGFloat?
    public var height: CGFloat?

    public static let unspecified = PageProposedSize(width: nil, height: nil)

    public init(width: CGFloat? = nil, height: CGFloat? = nil) {
        self.width = width
        self.height = height
    }

    public init(_ size: CGSize) {
        self.width = size.width
        self.height = size.height
    }
}

/// Host geometry metrics provided to `PageLayoutEngine`.
public struct PageLayoutMetrics: Equatable, Sendable {
    public var safeAreaInsets: PageEdgeInsets
    public var displayScale: CGFloat

    public init(safeAreaInsets: PageEdgeInsets = .zero, displayScale: CGFloat = 1) {
        self.safeAreaInsets = safeAreaInsets
        self.displayScale = max(displayScale, 1)
    }
}

/// The resolved frame for a single component in canvas coordinates.
public struct PageLayoutFrame: Equatable, Sendable {
    public let id: PageComponentID
    public let frame: CGRect

    public init(id: PageComponentID, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

/// Output of `PageLayoutEngine.layout(...)`.
/// `frames` are ordered back-to-front (matching declaration z-order).
public struct PageLayoutResult: Equatable, Sendable {
    public let frames: [PageLayoutFrame]
    public let contentSize: CGSize

    public init(frames: [PageLayoutFrame], contentSize: CGSize) {
        self.frames = frames
        self.contentSize = contentSize
    }

    /// Convenience lookup for a component's resolved frame.
    public func frame(for id: PageComponentID) -> CGRect? {
        frames.first(where: { $0.id == id })?.frame
    }
}

/// Pure-Swift O(N) two-pass layout solver (Measure -> Place) for `PageLayoutNode`.
///
/// Pass 1 recursively measures each node once and caches every subtree's measured size.
/// Pass 2 computes pixel-aligned `CGRect` frames from cached sizes without re-measuring.
public enum PageLayoutEngine {
    /// Solves `root` within `bounds` using the caller's leaf measurement closure.
    public static func layout(
        _ root: PageLayoutNode,
        in bounds: CGRect,
        metrics: PageLayoutMetrics = .init(),
        measure: (PageComponentID, PageProposedSize) -> CGSize
    ) -> PageLayoutResult {
        let proposal = PageProposedSize(width: max(0, bounds.width), height: max(0, bounds.height))
        let measured = measureNode(root, proposal: proposal, metrics: metrics, measure: measure)
        var frames: [PageLayoutFrame] = []
        placeNode(
            measured,
            in: bounds,
            metrics: metrics,
            results: &frames
        )
        return PageLayoutResult(frames: frames, contentSize: measured.size)
    }

    // MARK: - Internal Measured Tree (Caches Pass 1 Sizes)

    private indirect enum MeasuredKind {
        case empty
        case component(PageComponentID)
        case spacer
        case vStack(alignment: PageHorizontalAlignment, spacing: CGFloat, children: [MeasuredNode])
        case hStack(alignment: PageVerticalAlignment, spacing: CGFloat, children: [MeasuredNode])
        case zStack(alignment: PageAlignment, children: [MeasuredNode])
        case padded(PageEdgeInsets, MeasuredNode)
        case framed(PageAlignment, fillWidth: Bool, fillHeight: Bool, MeasuredNode)
        case offset(CGFloat, CGFloat, MeasuredNode)
        case safeArea(PageEdgeInsets, MeasuredNode)
        case passthrough(MeasuredNode)
    }

    private struct MeasuredNode {
        let size: CGSize
        let kind: MeasuredKind
    }

    // MARK: - Pass 1: Measure

    private static func measureNode(
        _ node: PageLayoutNode,
        proposal: PageProposedSize,
        metrics: PageLayoutMetrics,
        measure: (PageComponentID, PageProposedSize) -> CGSize
    ) -> MeasuredNode {
        switch node {
        case .empty:
            return MeasuredNode(size: .zero, kind: .empty)

        case let .component(id):
            let raw = measure(id, proposal)
            let clamped = CGSize(
                width: raw.width.isFinite ? max(0, raw.width) : (proposal.width ?? 0),
                height: raw.height.isFinite ? max(0, raw.height) : (proposal.height ?? 0)
            )
            return MeasuredNode(size: clamped, kind: .component(id))

        case let .spacer(minLength):
            let length = max(0, minLength)
            return MeasuredNode(size: CGSize(width: length, height: length), kind: .spacer)

        case let .vStack(alignment, spacing, children):
            return measureVStack(alignment: alignment, spacing: spacing, children: children, proposal: proposal, metrics: metrics, measure: measure)

        case let .hStack(alignment, spacing, children):
            return measureHStack(alignment: alignment, spacing: spacing, children: children, proposal: proposal, metrics: metrics, measure: measure)

        case let .zStack(alignment, children):
            return measureZStack(alignment: alignment, children: children, proposal: proposal, metrics: metrics, measure: measure)

        case let .padded(insets, child):
            let innerProposal = PageProposedSize(
                width: proposal.width.map { max(0, $0 - insets.horizontalTotal) },
                height: proposal.height.map { max(0, $0 - insets.verticalTotal) }
            )
            let measuredChild = measureNode(child, proposal: innerProposal, metrics: metrics, measure: measure)
            let totalSize = CGSize(
                width: measuredChild.size.width + insets.horizontalTotal,
                height: measuredChild.size.height + insets.verticalTotal
            )
            return MeasuredNode(size: totalSize, kind: .padded(insets, measuredChild))

        case let .framed(spec, child):
            return measureFramed(spec: spec, child: child, proposal: proposal, metrics: metrics, measure: measure)

        case let .offset(x, y, child):
            let measuredChild = measureNode(child, proposal: proposal, metrics: metrics, measure: measure)
            return MeasuredNode(size: measuredChild.size, kind: .offset(x, y, measuredChild))

        case let .safeArea(edges, child):
            let insets = PageEdgeInsets(
                top: edges.contains(.top) ? metrics.safeAreaInsets.top : 0,
                leading: edges.contains(.leading) ? metrics.safeAreaInsets.leading : 0,
                bottom: edges.contains(.bottom) ? metrics.safeAreaInsets.bottom : 0,
                trailing: edges.contains(.trailing) ? metrics.safeAreaInsets.trailing : 0
            )
            let innerProposal = PageProposedSize(
                width: proposal.width.map { max(0, $0 - insets.horizontalTotal) },
                height: proposal.height.map { max(0, $0 - insets.verticalTotal) }
            )
            let measuredChild = measureNode(child, proposal: innerProposal, metrics: metrics, measure: measure)
            let totalSize = CGSize(
                width: measuredChild.size.width + insets.horizontalTotal,
                height: measuredChild.size.height + insets.verticalTotal
            )
            return MeasuredNode(size: totalSize, kind: .safeArea(insets, measuredChild))

        case let .priority(_, child):
            let measuredChild = measureNode(child, proposal: proposal, metrics: metrics, measure: measure)
            return MeasuredNode(size: measuredChild.size, kind: .passthrough(measuredChild))
        }
    }

    private static func measureVStack(
        alignment: PageHorizontalAlignment,
        spacing: CGFloat,
        children: [PageLayoutNode],
        proposal: PageProposedSize,
        metrics: PageLayoutMetrics,
        measure: (PageComponentID, PageProposedSize) -> CGSize
    ) -> MeasuredNode {
        guard !children.isEmpty else {
            return MeasuredNode(size: .zero, kind: .vStack(alignment: alignment, spacing: spacing, children: []))
        }

        let totalSpacing = spacing * CGFloat(max(0, children.count - 1))
        var measured = Array<MeasuredNode?>(repeating: nil, count: children.count)

        var flexibleIndices: [Int] = []
        var fixedIndices: [Int] = []
        for (index, child) in children.enumerated() {
            if isFlexibleVertically(child) {
                flexibleIndices.append(index)
            } else {
                fixedIndices.append(index)
            }
        }

        // Higher priority children are measured first.
        fixedIndices.sort { layoutPriority(of: children[$0]) > layoutPriority(of: children[$1]) }
        flexibleIndices.sort { layoutPriority(of: children[$0]) > layoutPriority(of: children[$1]) }

        let childWidthProposal = proposal.width
        var usedHeight: CGFloat = 0

        for index in fixedIndices {
            let child = children[index]
            let node = measureNode(
                child,
                proposal: PageProposedSize(width: childWidthProposal, height: nil),
                metrics: metrics,
                measure: measure
            )
            measured[index] = node
            usedHeight += node.size.height
        }

        if !flexibleIndices.isEmpty {
            let available = max(0, (proposal.height ?? 0) - usedHeight - totalSpacing)
            var remaining = available
            var remainingCount = flexibleIndices.count

            for index in flexibleIndices {
                let child = children[index]
                let share = remainingCount > 0 ? remaining / CGFloat(remainingCount) : 0
                let node: MeasuredNode
                if case let .spacer(minLength) = unwrapPriority(child) {
                    let h = max(max(0, minLength), share)
                    node = MeasuredNode(size: CGSize(width: 0, height: h), kind: .spacer)
                } else {
                    node = measureNode(
                        child,
                        proposal: PageProposedSize(width: childWidthProposal, height: share),
                        metrics: metrics,
                        measure: measure
                    )
                }
                measured[index] = node
                remaining = max(0, remaining - node.size.height)
                remainingCount -= 1
                usedHeight += node.size.height
            }
        }

        let resolved = measured.compactMap { $0 }
        let maxWidth = resolved.reduce(CGFloat(0)) { max($0, $1.size.width) }
        let finalWidth: CGFloat = alignment == .stretch ? (proposal.width ?? maxWidth) : maxWidth
        let finalHeight = usedHeight + totalSpacing
        return MeasuredNode(
            size: CGSize(width: finalWidth, height: finalHeight),
            kind: .vStack(alignment: alignment, spacing: spacing, children: resolved)
        )
    }

    private static func measureHStack(
        alignment: PageVerticalAlignment,
        spacing: CGFloat,
        children: [PageLayoutNode],
        proposal: PageProposedSize,
        metrics: PageLayoutMetrics,
        measure: (PageComponentID, PageProposedSize) -> CGSize
    ) -> MeasuredNode {
        guard !children.isEmpty else {
            return MeasuredNode(size: .zero, kind: .hStack(alignment: alignment, spacing: spacing, children: []))
        }

        let totalSpacing = spacing * CGFloat(max(0, children.count - 1))
        var measured = Array<MeasuredNode?>(repeating: nil, count: children.count)

        var flexibleIndices: [Int] = []
        var fixedIndices: [Int] = []
        for (index, child) in children.enumerated() {
            if isFlexibleHorizontally(child) {
                flexibleIndices.append(index)
            } else {
                fixedIndices.append(index)
            }
        }

        fixedIndices.sort { layoutPriority(of: children[$0]) > layoutPriority(of: children[$1]) }
        flexibleIndices.sort { layoutPriority(of: children[$0]) > layoutPriority(of: children[$1]) }

        let childHeightProposal = proposal.height
        var usedWidth: CGFloat = 0

        for index in fixedIndices {
            let child = children[index]
            let node = measureNode(
                child,
                proposal: PageProposedSize(width: nil, height: childHeightProposal),
                metrics: metrics,
                measure: measure
            )
            measured[index] = node
            usedWidth += node.size.width
        }

        if !flexibleIndices.isEmpty {
            let available = max(0, (proposal.width ?? 0) - usedWidth - totalSpacing)
            var remaining = available
            var remainingCount = flexibleIndices.count

            for index in flexibleIndices {
                let child = children[index]
                let share = remainingCount > 0 ? remaining / CGFloat(remainingCount) : 0
                let node: MeasuredNode
                if case let .spacer(minLength) = unwrapPriority(child) {
                    let w = max(max(0, minLength), share)
                    node = MeasuredNode(size: CGSize(width: w, height: 0), kind: .spacer)
                } else {
                    node = measureNode(
                        child,
                        proposal: PageProposedSize(width: share, height: childHeightProposal),
                        metrics: metrics,
                        measure: measure
                    )
                }
                measured[index] = node
                remaining = max(0, remaining - node.size.width)
                remainingCount -= 1
                usedWidth += node.size.width
            }
        }

        let resolved = measured.compactMap { $0 }
        let maxHeight = resolved.reduce(CGFloat(0)) { max($0, $1.size.height) }
        let finalHeight: CGFloat = alignment == .stretch ? (proposal.height ?? maxHeight) : maxHeight
        let finalWidth = usedWidth + totalSpacing
        return MeasuredNode(
            size: CGSize(width: finalWidth, height: finalHeight),
            kind: .hStack(alignment: alignment, spacing: spacing, children: resolved)
        )
    }

    private static func measureZStack(
        alignment: PageAlignment,
        children: [PageLayoutNode],
        proposal: PageProposedSize,
        metrics: PageLayoutMetrics,
        measure: (PageComponentID, PageProposedSize) -> CGSize
    ) -> MeasuredNode {
        guard !children.isEmpty else {
            return MeasuredNode(size: .zero, kind: .zStack(alignment: alignment, children: []))
        }

        let resolved = children.map { measureNode($0, proposal: proposal, metrics: metrics, measure: measure) }
        let maxWidth = resolved.reduce(CGFloat(0)) { max($0, $1.size.width) }
        let maxHeight = resolved.reduce(CGFloat(0)) { max($0, $1.size.height) }
        return MeasuredNode(
            size: CGSize(width: maxWidth, height: maxHeight),
            kind: .zStack(alignment: alignment, children: resolved)
        )
    }

    private static func measureFramed(
        spec: PageFrameSpec,
        child: PageLayoutNode,
        proposal: PageProposedSize,
        metrics: PageLayoutMetrics,
        measure: (PageComponentID, PageProposedSize) -> CGSize
    ) -> MeasuredNode {
        var targetWidth: CGFloat? = spec.width
        var targetHeight: CGFloat? = spec.height

        if targetWidth == nil, let relativeW = spec.relativeWidth, let pw = proposal.width {
            targetWidth = max(0, pw * relativeW)
        }
        if targetHeight == nil, let relativeH = spec.relativeHeight, let ph = proposal.height {
            targetHeight = max(0, ph * relativeH)
        }

        // Clamp computed target dimensions with min/max before applying aspect ratio.
        if let w = targetWidth {
            targetWidth = clamp(w, min: spec.minWidth, max: spec.maxWidth?.fixedValue)
        }
        if let h = targetHeight {
            targetHeight = clamp(h, min: spec.minHeight, max: spec.maxHeight?.fixedValue)
        }

        if let ratio = spec.aspectRatio, ratio > 0 {
            if let w = targetWidth, targetHeight == nil {
                targetHeight = clamp(w / ratio, min: spec.minHeight, max: spec.maxHeight?.fixedValue)
            } else if let h = targetHeight, targetWidth == nil {
                targetWidth = clamp(h * ratio, min: spec.minWidth, max: spec.maxWidth?.fixedValue)
            }
        }

        let childWidthProposal: CGFloat? = targetWidth ?? {
            if let maxW = spec.maxWidth?.fixedValue {
                return proposal.width.map { min($0, maxW) } ?? maxW
            }
            return proposal.width
        }()

        let childHeightProposal: CGFloat? = targetHeight ?? {
            if let maxH = spec.maxHeight?.fixedValue {
                return proposal.height.map { min($0, maxH) } ?? maxH
            }
            return proposal.height
        }()

        let measuredChild = measureNode(
            child,
            proposal: PageProposedSize(width: childWidthProposal, height: childHeightProposal),
            metrics: metrics,
            measure: measure
        )

        var resolvedWidth: CGFloat
        if let w = targetWidth {
            resolvedWidth = w
        } else if spec.maxWidth == .infinity, let pw = proposal.width {
            resolvedWidth = max(measuredChild.size.width, pw)
        } else {
            resolvedWidth = measuredChild.size.width
        }
        resolvedWidth = clamp(resolvedWidth, min: spec.minWidth, max: spec.maxWidth?.fixedValue)

        var resolvedHeight: CGFloat
        if let h = targetHeight {
            resolvedHeight = h
        } else if spec.maxHeight == .infinity, let ph = proposal.height {
            resolvedHeight = max(measuredChild.size.height, ph)
        } else {
            resolvedHeight = measuredChild.size.height
        }
        resolvedHeight = clamp(resolvedHeight, min: spec.minHeight, max: spec.maxHeight?.fixedValue)

        if let ratio = spec.aspectRatio, ratio > 0, targetWidth == nil, targetHeight == nil {
            if resolvedWidth > 0 {
                resolvedHeight = clamp(resolvedWidth / ratio, min: spec.minHeight, max: spec.maxHeight?.fixedValue)
            } else if resolvedHeight > 0 {
                resolvedWidth = clamp(resolvedHeight * ratio, min: spec.minWidth, max: spec.maxWidth?.fixedValue)
            }
        }

        let fillWidth = spec.fillsContent || targetWidth != nil
        let fillHeight = spec.fillsContent || targetHeight != nil
        return MeasuredNode(
            size: CGSize(width: max(0, resolvedWidth), height: max(0, resolvedHeight)),
            kind: .framed(spec.alignment, fillWidth: fillWidth, fillHeight: fillHeight, measuredChild)
        )
    }

    // MARK: - Pass 2: Place

    private static func placeNode(
        _ node: MeasuredNode,
        in rect: CGRect,
        metrics: PageLayoutMetrics,
        results: inout [PageLayoutFrame]
    ) {
        switch node.kind {
        case .empty, .spacer:
            break

        case let .component(id):
            let aligned = pixelAlign(rect, scale: metrics.displayScale)
            results.append(PageLayoutFrame(id: id, frame: aligned))

        case let .vStack(alignment, spacing, children):
            var y = rect.minY
            for child in children {
                let childWidth = alignment == .stretch ? rect.width : min(child.size.width, rect.width)
                let x: CGFloat = switch alignment {
                case .leading, .stretch: rect.minX
                case .center: rect.minX + (rect.width - childWidth) / 2
                case .trailing: rect.maxX - childWidth
                }
                let childRect = CGRect(x: x, y: y, width: childWidth, height: child.size.height)
                placeNode(child, in: childRect, metrics: metrics, results: &results)
                y += child.size.height + spacing
            }

        case let .hStack(alignment, spacing, children):
            var x = rect.minX
            for child in children {
                let childHeight = alignment == .stretch ? rect.height : min(child.size.height, rect.height)
                let y: CGFloat = switch alignment {
                case .top, .stretch: rect.minY
                case .center: rect.minY + (rect.height - childHeight) / 2
                case .bottom: rect.maxY - childHeight
                }
                let childRect = CGRect(x: x, y: y, width: child.size.width, height: childHeight)
                placeNode(child, in: childRect, metrics: metrics, results: &results)
                x += child.size.width + spacing
            }

        case let .zStack(alignment, children):
            for child in children {
                let childRect = alignedRect(size: child.size, in: rect, alignment: alignment)
                placeNode(child, in: childRect, metrics: metrics, results: &results)
            }

        case let .padded(insets, child), let .safeArea(insets, child):
            let inner = CGRect(
                x: rect.minX + insets.leading,
                y: rect.minY + insets.top,
                width: max(0, rect.width - insets.horizontalTotal),
                height: max(0, rect.height - insets.verticalTotal)
            )
            placeNode(child, in: inner, metrics: metrics, results: &results)

        case let .framed(alignment, fillWidth, fillHeight, child):
            let placedSize = CGSize(
                width: fillWidth ? rect.width : min(child.size.width, rect.width),
                height: fillHeight ? rect.height : min(child.size.height, rect.height)
            )
            let childRect = alignedRect(size: placedSize, in: rect, alignment: alignment)
            placeNode(child, in: childRect, metrics: metrics, results: &results)

        case let .offset(dx, dy, child):
            let shifted = rect.offsetBy(dx: dx, dy: dy)
            placeNode(child, in: shifted, metrics: metrics, results: &results)

        case let .passthrough(child):
            placeNode(child, in: rect, metrics: metrics, results: &results)
        }
    }

    // MARK: - Helpers

    private static func alignedRect(size: CGSize, in container: CGRect, alignment: PageAlignment) -> CGRect {
        let x: CGFloat = switch alignment {
        case .topLeading, .leading, .bottomLeading:
            container.minX
        case .top, .center, .bottom:
            container.minX + (container.width - size.width) / 2
        case .topTrailing, .trailing, .bottomTrailing:
            container.maxX - size.width
        }
        let y: CGFloat = switch alignment {
        case .topLeading, .top, .topTrailing:
            container.minY
        case .leading, .center, .trailing:
            container.minY + (container.height - size.height) / 2
        case .bottomLeading, .bottom, .bottomTrailing:
            container.maxY - size.height
        }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private static func clamp(_ value: CGFloat, min minVal: CGFloat?, max maxVal: CGFloat?) -> CGFloat {
        var result = value
        if let minVal { result = Swift.max(result, minVal) }
        if let maxVal { result = Swift.min(result, maxVal) }
        return Swift.max(0, result)
    }

    private static func pixelAlign(_ rect: CGRect, scale: CGFloat) -> CGRect {
        guard scale > 0 else { return rect }
        let x = (rect.origin.x * scale).rounded() / scale
        let y = (rect.origin.y * scale).rounded() / scale
        let w = (rect.size.width * scale).rounded() / scale
        let h = (rect.size.height * scale).rounded() / scale
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private static func isFlexibleVertically(_ node: PageLayoutNode) -> Bool {
        switch unwrapPriority(node) {
        case .spacer:
            return true
        case let .framed(spec, _):
            return spec.maxHeight == .infinity
        case let .vStack(_, _, children):
            return children.contains(where: isFlexibleVertically)
        case let .zStack(_, children):
            return children.contains(where: isFlexibleVertically)
        case let .padded(_, child), let .safeArea(_, child), let .offset(_, _, child):
            return isFlexibleVertically(child)
        default:
            return false
        }
    }

    private static func isFlexibleHorizontally(_ node: PageLayoutNode) -> Bool {
        switch unwrapPriority(node) {
        case .spacer:
            return true
        case let .framed(spec, _):
            return spec.maxWidth == .infinity
        case let .hStack(_, _, children):
            return children.contains(where: isFlexibleHorizontally)
        case let .zStack(_, children):
            return children.contains(where: isFlexibleHorizontally)
        case let .padded(_, child), let .safeArea(_, child), let .offset(_, _, child):
            return isFlexibleHorizontally(child)
        default:
            return false
        }
    }

    private static func layoutPriority(of node: PageLayoutNode) -> Double {
        if case let .priority(value, _) = node { return value }
        return 0
    }

    private static func unwrapPriority(_ node: PageLayoutNode) -> PageLayoutNode {
        if case let .priority(_, child) = node { return unwrapPriority(child) }
        return node
    }
}
