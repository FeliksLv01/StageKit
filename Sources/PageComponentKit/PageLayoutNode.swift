import CoreGraphics
import Foundation

/// Horizontal alignment used within vertical stacks and frames.
public enum PageHorizontalAlignment: String, Hashable, Sendable, Codable {
    case leading
    case center
    case trailing
    case stretch
}

/// Vertical alignment used within horizontal stacks and frames.
public enum PageVerticalAlignment: String, Hashable, Sendable, Codable {
    case top
    case center
    case bottom
    case stretch
}

/// Two-dimensional alignment used within `PageZStack` and `frame(alignment:)`.
public enum PageAlignment: String, Hashable, Sendable, Codable {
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
public struct PageEdgeInsets: Equatable, Hashable, Sendable, Codable {
    public var top: CGFloat
    public var leading: CGFloat
    public var bottom: CGFloat
    public var trailing: CGFloat

    public static let zero = PageEdgeInsets()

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
public struct PageSafeAreaEdges: OptionSet, Hashable, Sendable, Codable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let top = PageSafeAreaEdges(rawValue: 1 << 0)
    public static let leading = PageSafeAreaEdges(rawValue: 1 << 1)
    public static let bottom = PageSafeAreaEdges(rawValue: 1 << 2)
    public static let trailing = PageSafeAreaEdges(rawValue: 1 << 3)
    public static let horizontal: PageSafeAreaEdges = [.leading, .trailing]
    public static let vertical: PageSafeAreaEdges = [.top, .bottom]
    public static let all: PageSafeAreaEdges = [.top, .leading, .bottom, .trailing]
}

/// A JSON-safe layout length supporting fixed point values or flexible expansion (`.infinity`).
public enum PageLength: Equatable, Hashable, Sendable, Codable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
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
public struct PageFrameSpec: Equatable, Hashable, Sendable, Codable {
    public var width: CGFloat?
    public var height: CGFloat?
    public var minWidth: CGFloat?
    public var maxWidth: PageLength?
    public var minHeight: CGFloat?
    public var maxHeight: PageLength?
    public var relativeWidth: CGFloat?
    public var relativeHeight: CGFloat?
    public var aspectRatio: CGFloat?
    public var alignment: PageAlignment
    public var fillsContent: Bool

    public init(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        relativeWidth: CGFloat? = nil,
        relativeHeight: CGFloat? = nil,
        minWidth: CGFloat? = nil,
        maxWidth: PageLength? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: PageLength? = nil,
        aspectRatio: CGFloat? = nil,
        alignment: PageAlignment = .center,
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

/// A pure, serializable declarative layout tree evaluated by `PageLayoutEngine`.
///
/// Layout nodes are pure value types and do not create intermediate `UIView` or `UIStackView`
/// containers. All component views remain flat direct subviews of the host canvas.
public indirect enum PageLayoutNode: Equatable, Hashable, Sendable, Codable {
    case empty
    case component(PageComponentID)
    case spacer(minLength: CGFloat = 0)
    case vStack(alignment: PageHorizontalAlignment = .stretch, spacing: CGFloat = 0, children: [PageLayoutNode])
    case hStack(alignment: PageVerticalAlignment = .center, spacing: CGFloat = 0, children: [PageLayoutNode])
    case zStack(alignment: PageAlignment = .center, children: [PageLayoutNode])
    case padded(PageEdgeInsets, PageLayoutNode)
    case framed(PageFrameSpec, PageLayoutNode)
    case offset(x: CGFloat, y: CGFloat, PageLayoutNode)
    case safeArea(edges: PageSafeAreaEdges, PageLayoutNode)
    case priority(Double, PageLayoutNode)

    /// Returns all component IDs in depth-first declaration order (which also defines z-order).
    public func componentIDs() -> [PageComponentID] {
        var ids: [PageComponentID] = []
        collectComponentIDs(into: &ids)
        return ids
    }

    private func collectComponentIDs(into ids: inout [PageComponentID]) {
        switch self {
        case .empty, .spacer:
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

public extension PageComponent {
    /// Creates a layout leaf node referencing this component type.
    @MainActor
    static func node() -> PageLayoutNode {
        .component(Self.id)
    }
}

public extension PageLayoutNode {
    /// Creates a layout leaf node from a typed component.
    @MainActor
    static func component<Component: PageComponent>(_ type: Component.Type) -> PageLayoutNode {
        .component(type.id)
    }

    /// Creates a layout leaf node from a raw component ID string (useful for dynamic layouts).
    static func component(_ rawID: String) -> PageLayoutNode {
        .component(PageComponentID(rawID))
    }
}

// MARK: - Declarative Modifiers

public extension PageLayoutNode {
    /// Insets this node on all four edges by `insets`.
    func padding(_ insets: PageEdgeInsets) -> PageLayoutNode {
        .padded(insets, self)
    }

    /// Insets this node uniformly on all edges.
    func padding(_ value: CGFloat) -> PageLayoutNode {
        .padded(.init(all: value), self)
    }

    /// Insets this node with explicit per-edge values.
    func padding(
        top: CGFloat = 0,
        leading: CGFloat = 0,
        bottom: CGFloat = 0,
        trailing: CGFloat = 0
    ) -> PageLayoutNode {
        .padded(.init(top: top, leading: leading, bottom: bottom, trailing: trailing), self)
    }

    /// Insets this node horizontally and/or vertically.
    func padding(horizontal: CGFloat = 0, vertical: CGFloat = 0) -> PageLayoutNode {
        .padded(.init(horizontal: horizontal, vertical: vertical), self)
    }

    /// Constrains this node's size and alignment.
    func frame(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        relativeWidth: CGFloat? = nil,
        relativeHeight: CGFloat? = nil,
        minWidth: CGFloat? = nil,
        maxWidth: PageLength? = nil,
        minHeight: CGFloat? = nil,
        maxHeight: PageLength? = nil,
        aspectRatio: CGFloat? = nil,
        alignment: PageAlignment = .center
    ) -> PageLayoutNode {
        .framed(
            PageFrameSpec(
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
    func fill(alignment: PageAlignment = .center) -> PageLayoutNode {
        .framed(
            PageFrameSpec(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: alignment,
                fillsContent: true
            ),
            self
        )
    }

    /// Offsets this node's final placed frame without affecting its measured size.
    func offset(x: CGFloat = 0, y: CGFloat = 0) -> PageLayoutNode {
        .offset(x: x, y: y, self)
    }

    /// Applies the host's safe-area insets along the specified edges.
    func safeArea(_ edges: PageSafeAreaEdges = .all) -> PageLayoutNode {
        .safeArea(edges: edges, self)
    }

    /// Sets layout priority for stack space distribution (higher values are measured first).
    func layoutPriority(_ value: Double) -> PageLayoutNode {
        .priority(value, self)
    }
}

// MARK: - Container Constructors

/// Arranges children vertically from top to bottom without creating a `UIStackView`.
public func PageVStack(
    alignment: PageHorizontalAlignment = .stretch,
    spacing: CGFloat = 0,
    @PageLayoutBuilder _ content: () -> [PageLayoutNode]
) -> PageLayoutNode {
    let children = content().filter { $0 != .empty }
    return .vStack(alignment: alignment, spacing: spacing, children: children)
}

/// Arranges children horizontally from leading to trailing without creating a `UIStackView`.
public func PageHStack(
    alignment: PageVerticalAlignment = .center,
    spacing: CGFloat = 0,
    @PageLayoutBuilder _ content: () -> [PageLayoutNode]
) -> PageLayoutNode {
    let children = content().filter { $0 != .empty }
    return .hStack(alignment: alignment, spacing: spacing, children: children)
}

/// Overlays children back-to-front in declaration order without creating intermediate container views.
public func PageZStack(
    alignment: PageAlignment = .center,
    @PageLayoutBuilder _ content: () -> [PageLayoutNode]
) -> PageLayoutNode {
    let children = content().filter { $0 != .empty }
    return .zStack(alignment: alignment, children: children)
}

/// Flexible empty space that expands along the main axis of its enclosing `PageVStack` or `PageHStack`.
public func PageSpacer(minLength: CGFloat = 0) -> PageLayoutNode {
    .spacer(minLength: minLength)
}

// MARK: - Result Builder

/// Result builder supporting `if`, `if-else`, `switch`, and `for` loops inside declarative page layouts.
@resultBuilder
public enum PageLayoutBuilder {
    public static func buildExpression(_ node: PageLayoutNode) -> [PageLayoutNode] {
        node == .empty ? [] : [node]
    }

    public static func buildExpression(_ nodes: [PageLayoutNode]) -> [PageLayoutNode] {
        nodes.filter { $0 != .empty }
    }

    public static func buildBlock(_ parts: [PageLayoutNode]...) -> [PageLayoutNode] {
        parts.flatMap { $0 }
    }

    public static func buildOptional(_ nodes: [PageLayoutNode]?) -> [PageLayoutNode] {
        nodes ?? []
    }

    public static func buildEither(first nodes: [PageLayoutNode]) -> [PageLayoutNode] {
        nodes
    }

    public static func buildEither(second nodes: [PageLayoutNode]) -> [PageLayoutNode] {
        nodes
    }

    public static func buildArray(_ parts: [[PageLayoutNode]]) -> [PageLayoutNode] {
        parts.flatMap { $0 }
    }

    public static func buildFinalResult(_ nodes: [PageLayoutNode]) -> [PageLayoutNode] {
        nodes
    }

    public static func buildFinalResult(_ nodes: [PageLayoutNode]) -> PageLayoutNode {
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
