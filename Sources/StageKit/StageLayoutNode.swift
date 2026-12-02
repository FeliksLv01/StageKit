import CoreGraphics
import Foundation

/// Horizontal alignment used within vertical stacks and frames.
public enum HorizontalAlignment: String, Hashable, Sendable, Codable {
    case leading
    case center
    case trailing
    case stretch
}

/// Vertical alignment used within horizontal stacks and frames.
public enum VerticalAlignment: String, Hashable, Sendable, Codable {
    case top
    case center
    case bottom
    case stretch
}

/// Two-dimensional alignment used within `ZStack` and `frame(alignment:)`.
public enum LayoutAlignment: String, Hashable, Sendable, Codable {
    case topLeading
    case top
    case topTrailing
    case leading
    case center
    case trailing
    case bottomLeading
    case bottom
    case bottomTrailing
}

/// Platform-independent edge insets for declarative padding and safe-area metrics.
public struct LayoutInsets: Equatable, Hashable, Sendable, Codable {
    public var top: CGFloat
    public var leading: CGFloat
    public var bottom: CGFloat
    public var trailing: CGFloat

    public static let zero = LayoutInsets()

    public init(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(all value: CGFloat) {
        self.init(top: value, leading: value, bottom: value, trailing: value)
    }

    public init(horizontal: CGFloat = 0, vertical: CGFloat = 0) {
        self.init(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
    }

    public var horizontalTotal: CGFloat { leading + trailing }
    public var verticalTotal: CGFloat { top + bottom }
}

/// Edges that should respect the host's safe-area insets.
public struct SafeAreaEdges: OptionSet, Hashable, Sendable, Codable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let top = SafeAreaEdges(rawValue: 1 << 0)
    public static let leading = SafeAreaEdges(rawValue: 1 << 1)
    public static let bottom = SafeAreaEdges(rawValue: 1 << 2)
    public static let trailing = SafeAreaEdges(rawValue: 1 << 3)
    public static let horizontal: SafeAreaEdges = [.leading, .trailing]
    public static let vertical: SafeAreaEdges = [.top, .bottom]
    public static let all: SafeAreaEdges = [.top, .leading, .bottom, .trailing]
}

/// A JSON-safe layout length supporting fixed point values or flexible expansion (`.infinity`).
public enum LayoutLength: Equatable, Hashable, Sendable, Codable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    case fixed(CGFloat)
    case infinity

    public init(floatLiteral value: Double) {
        self = value.isInfinite ? .infinity : .fixed(CGFloat(value))
    }

    public init(integerLiteral value: Int) {
        self = .fixed(CGFloat(value))
    }

    public init(_ value: CGFloat) {
        self = value.isInfinite ? .infinity : .fixed(value)
    }

    public var isInfinity: Bool {
        if case .infinity = self { return true }
        return false
    }

    public var fixedValue: CGFloat? {
        if case let .fixed(value) = self { return value }
        return nil
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self), string == "infinity" {
            self = .infinity
            return
        }
        let number = try container.decode(Double.self)
        self = number.isInfinite ? .infinity : .fixed(CGFloat(number))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .fixed(value):
            try container.encode(Double(value))
        case .infinity:
            try container.encode("infinity")
        }
    }
}

/// Sizing and alignment constraints applied by `.frame(...)`.
public struct FrameSpec: Equatable, Hashable, Sendable, Codable {
    public var width: CGFloat?
    public var height: CGFloat?
    public var minWidth: CGFloat?
    public var maxWidth: LayoutLength?
    public var minHeight: CGFloat?
    public var maxHeight: LayoutLength?
    public var relativeWidth: CGFloat?
    public var relativeHeight: CGFloat?
    public var aspectRatio: CGFloat?
    public var alignment: LayoutAlignment
    public var fillsContent: Bool

    public init(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        relativeWidth: CGFloat? = nil,
        relativeHeight: CGFloat? = nil,
        minWidth: CGFloat? = nil,
        maxWidth: LayoutLength? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: LayoutLength? = nil,
        aspectRatio: CGFloat? = nil,
        alignment: LayoutAlignment = .center,
        fillsContent: Bool = false
    ) {
        self.width = width
        self.height = height
        self.minWidth = minWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.relativeWidth = relativeWidth
        self.relativeHeight = relativeHeight
        self.aspectRatio = aspectRatio
        self.alignment = alignment
        self.fillsContent = fillsContent
    }
}

/// Identifies a named layout anchor in a page skeleton where components can self-declare placement.
public struct AnchorID: Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.rawValue = try container.decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Container arrangement applied to components contributed into a `Anchor`.
public enum AnchorLayout: Equatable, Hashable, Sendable, Codable {
    case vStack(alignment: HorizontalAlignment = .stretch, spacing: CGFloat = 0)
    case hStack(alignment: VerticalAlignment = .center, spacing: CGFloat = 0)
    case zStack(alignment: LayoutAlignment = .center)
}

/// Self-declared layout placement returned by `Component.layoutContribution(for:)`.
public struct LayoutContribution: Equatable, Sendable {
    public let anchor: AnchorID
    public let order: Int
    public let node: LayoutNode

    public init(in anchor: AnchorID, order: Int = 0, node: LayoutNode) {
        self.anchor = anchor
        self.order = order
        self.node = node
    }
}

/// A pure, serializable declarative layout tree evaluated by `LayoutEngine`.
///
/// Layout nodes are pure value types and do not create intermediate `UIView` or `UIStackView`
/// containers. All component views remain flat direct subviews of the host canvas.
public indirect enum LayoutNode: Equatable, Hashable, Sendable, Codable {
    case empty
    case component(ComponentID)
    case anchor(AnchorID, layout: AnchorLayout)
    case spacer(minLength: CGFloat = 0)
    case vStack(alignment: HorizontalAlignment = .stretch, spacing: CGFloat = 0, children: [LayoutNode])
    case hStack(alignment: VerticalAlignment = .center, spacing: CGFloat = 0, children: [LayoutNode])
    case zStack(alignment: LayoutAlignment = .center, children: [LayoutNode])
    case padded(LayoutInsets, LayoutNode)
    case framed(FrameSpec, LayoutNode)
    case offset(x: CGFloat, y: CGFloat, LayoutNode)
    case safeArea(edges: SafeAreaEdges, LayoutNode)
    case priority(Double, LayoutNode)

    /// Returns `true` if this tree contains any unresolved `Anchor` placeholders.
    public var containsAnchors: Bool {
        switch self {
        case .anchor:
            return true
        case .empty, .component, .spacer:
            return false
        case let .vStack(_, _, children), let .hStack(_, _, children), let .zStack(_, children):
            return children.contains(where: \.containsAnchors)
        case let .padded(_, child),
             let .framed(_, child),
             let .offset(_, _, child),
             let .safeArea(_, child),
             let .priority(_, child):
            return child.containsAnchors
        }
    }

    /// Expands all `.anchor` nodes using the provided anchor-to-nodes mapping.
    public func resolvingAnchors(_ contributions: [AnchorID: [LayoutNode]]) -> LayoutNode {
        switch self {
        case .empty, .component, .spacer:
            return self
        case let .anchor(id, layout):
            let nodes = (contributions[id] ?? []).filter { $0 != .empty }
            guard !nodes.isEmpty else { return .empty }
            switch layout {
            case let .vStack(alignment, spacing):
                return .vStack(alignment: alignment, spacing: spacing, children: nodes)
            case let .hStack(alignment, spacing):
                return .hStack(alignment: alignment, spacing: spacing, children: nodes)
            case let .zStack(alignment):
                return .zStack(alignment: alignment, children: nodes)
            }
        case let .vStack(alignment, spacing, children):
            let resolved = children.map { $0.resolvingAnchors(contributions) }.filter { $0 != .empty }
            return resolved.isEmpty ? .empty : .vStack(alignment: alignment, spacing: spacing, children: resolved)
        case let .hStack(alignment, spacing, children):
            let resolved = children.map { $0.resolvingAnchors(contributions) }.filter { $0 != .empty }
            return resolved.isEmpty ? .empty : .hStack(alignment: alignment, spacing: spacing, children: resolved)
        case let .zStack(alignment, children):
            let resolved = children.map { $0.resolvingAnchors(contributions) }.filter { $0 != .empty }
            return resolved.isEmpty ? .empty : .zStack(alignment: alignment, children: resolved)
        case let .padded(insets, child):
            let resolved = child.resolvingAnchors(contributions)
            return resolved == .empty ? .empty : .padded(insets, resolved)
        case let .framed(spec, child):
            let resolved = child.resolvingAnchors(contributions)
            return resolved == .empty ? .empty : .framed(spec, resolved)
        case let .offset(x, y, child):
            let resolved = child.resolvingAnchors(contributions)
            return resolved == .empty ? .empty : .offset(x: x, y: y, resolved)
        case let .safeArea(edges, child):
            let resolved = child.resolvingAnchors(contributions)
            return resolved == .empty ? .empty : .safeArea(edges: edges, resolved)
        case let .priority(value, child):
            let resolved = child.resolvingAnchors(contributions)
            return resolved == .empty ? .empty : .priority(value, resolved)
        }
    }

    /// Returns all component IDs in depth-first declaration order (which also defines z-order).
    public func componentIDs() -> [ComponentID] {
        var ids: [ComponentID] = []
        collectComponentIDs(into: &ids)
        return ids
    }

    private func collectComponentIDs(into ids: inout [ComponentID]) {
        switch self {
        case .empty, .spacer, .anchor:
            break
        case let .component(id):
            ids.append(id)
        case let .vStack(_, _, children), let .hStack(_, _, children), let .zStack(_, children):
            for child in children {
                child.collectComponentIDs(into: &ids)
            }
        case let .padded(_, child),
             let .framed(_, child),
             let .offset(_, _, child),
             let .safeArea(_, child),
             let .priority(_, child):
            child.collectComponentIDs(into: &ids)
        }
    }
}

// MARK: - Component Helpers

public extension Component {
    /// Creates a layout leaf node referencing this component type.
    @MainActor
    static func node() -> LayoutNode {
        .component(Self.id)
    }
}

public extension LayoutNode {
    /// Creates a layout leaf node from a typed component.
    @MainActor
    static func component<C: Component>(_ type: C.Type) -> LayoutNode {
        .component(type.id)
    }

    /// Creates a layout leaf node from a raw component ID string (useful for dynamic layouts).
    static func component(_ rawID: String) -> LayoutNode {
        .component(ComponentID(rawID))
    }
}

// MARK: - Declarative Modifiers

public extension LayoutNode {
    /// Insets this node on all four edges by `insets`.
    func padding(_ insets: LayoutInsets) -> LayoutNode {
        .padded(insets, self)
    }

    /// Insets this node uniformly on all edges.
    func padding(_ value: CGFloat) -> LayoutNode {
        .padded(.init(all: value), self)
    }

    /// Insets this node with explicit per-edge values.
    func padding(
        top: CGFloat = 0,
        leading: CGFloat = 0,
        bottom: CGFloat = 0,
        trailing: CGFloat = 0
    ) -> LayoutNode {
        .padded(.init(top: top, leading: leading, bottom: bottom, trailing: trailing), self)
    }

    /// Insets this node horizontally and/or vertically.
    func padding(horizontal: CGFloat = 0, vertical: CGFloat = 0) -> LayoutNode {
        .padded(.init(horizontal: horizontal, vertical: vertical), self)
    }

    /// Constrains this node's size and alignment.
    func frame(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        relativeWidth: CGFloat? = nil,
        relativeHeight: CGFloat? = nil,
        minWidth: CGFloat? = nil,
        maxWidth: LayoutLength? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: LayoutLength? = nil,
        aspectRatio: CGFloat? = nil,
        alignment: LayoutAlignment = .center
    ) -> LayoutNode {
        .framed(
            FrameSpec(
                width: width,
                height: height,
                relativeWidth: relativeWidth,
                relativeHeight: relativeHeight,
                minWidth: minWidth,
                maxWidth: maxWidth,
                minHeight: minHeight,
                maxHeight: maxHeight,
                aspectRatio: aspectRatio,
                alignment: alignment
            ),
            self
        )
    }

    /// Expands this node to fill all available proposed space.
    func fill(alignment: LayoutAlignment = .center) -> LayoutNode {
        .framed(
            FrameSpec(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: alignment,
                fillsContent: true
            ),
            self
        )
    }

    /// Offsets this node's final placed frame without affecting its measured size.
    func offset(x: CGFloat = 0, y: CGFloat = 0) -> LayoutNode {
        .offset(x: x, y: y, self)
    }

    /// Applies the host's safe-area insets along the specified edges.
    func safeArea(_ edges: SafeAreaEdges = .all) -> LayoutNode {
        .safeArea(edges: edges, self)
    }

    /// Sets layout priority for stack space distribution (higher values are measured first).
    func layoutPriority(_ value: Double) -> LayoutNode {
        .priority(value, self)
    }
}

// MARK: - Container Constructors

/// Arranges children vertically from top to bottom without creating a `UIStackView`.
public func VStack(
    alignment: HorizontalAlignment = .stretch,
    spacing: CGFloat = 0,
    @LayoutBuilder _ content: () -> [LayoutNode]
) -> LayoutNode {
    let children = content().filter { $0 != .empty }
    return .vStack(alignment: alignment, spacing: spacing, children: children)
}

/// Arranges children horizontally from leading to trailing without creating a `UIStackView`.
public func HStack(
    alignment: VerticalAlignment = .center,
    spacing: CGFloat = 0,
    @LayoutBuilder _ content: () -> [LayoutNode]
) -> LayoutNode {
    let children = content().filter { $0 != .empty }
    return .hStack(alignment: alignment, spacing: spacing, children: children)
}

/// Overlays children back-to-front in declaration order without creating intermediate container views.
public func ZStack(
    alignment: LayoutAlignment = .center,
    @LayoutBuilder _ content: () -> [LayoutNode]
) -> LayoutNode {
    let children = content().filter { $0 != .empty }
    return .zStack(alignment: alignment, children: children)
}

/// Flexible empty space that expands along the main axis of its enclosing `VStack` or `HStack`.
public func Spacer(minLength: CGFloat = 0) -> LayoutNode {
    .spacer(minLength: minLength)
}

/// Named anchor placeholder in a page skeleton that collects self-declared component contributions.
public func Anchor(_ id: AnchorID, layout: AnchorLayout = .zStack()) -> LayoutNode {
    .anchor(id, layout: layout)
}

// MARK: - Result Builder

/// Result builder supporting `if`, `if-else`, `switch`, and `for` loops inside declarative page layouts.
@resultBuilder
public enum LayoutBuilder {
    public static func buildExpression(_ node: LayoutNode) -> [LayoutNode] {
        node == .empty ? [] : [node]
    }

    public static func buildExpression(_ nodes: [LayoutNode]) -> [LayoutNode] {
        nodes.filter { $0 != .empty }
    }

    public static func buildBlock(_ parts: [LayoutNode]...) -> [LayoutNode] {
        parts.flatMap { $0 }
    }

    public static func buildOptional(_ nodes: [LayoutNode]?) -> [LayoutNode] {
        nodes ?? []
    }

    public static func buildEither(first nodes: [LayoutNode]) -> [LayoutNode] {
        nodes
    }

    public static func buildEither(second nodes: [LayoutNode]) -> [LayoutNode] {
        nodes
    }

    public static func buildArray(_ parts: [[LayoutNode]]) -> [LayoutNode] {
        parts.flatMap { $0 }
    }

    public static func buildFinalResult(_ nodes: [LayoutNode]) -> [LayoutNode] {
        nodes
    }

    public static func buildFinalResult(_ nodes: [LayoutNode]) -> LayoutNode {
        switch nodes.count {
        case 0:
            return .empty
        case 1:
            return nodes[0]
        default:
            return .zStack(alignment: .center, children: nodes)
        }
    }
}
