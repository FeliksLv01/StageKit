/// Identifies a named `UILayoutGuide` anchor owned by `StageCanvas`.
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

/// Result builder for declaring the active component list (in back-to-front z-order) for a `Stage`.
@resultBuilder
public enum ComponentListBuilder {
    public static func buildExpression(_ id: ComponentID) -> [ComponentID] {
        [id]
    }

    public static func buildExpression(_ ids: [ComponentID]) -> [ComponentID] {
        ids
    }

    public static func buildBlock(_ parts: [ComponentID]...) -> [ComponentID] {
        parts.flatMap { $0 }
    }

    public static func buildOptional(_ ids: [ComponentID]?) -> [ComponentID] {
        ids ?? []
    }

    public static func buildEither(first ids: [ComponentID]) -> [ComponentID] {
        ids
    }

    public static func buildEither(second ids: [ComponentID]) -> [ComponentID] {
        ids
    }

    public static func buildArray(_ parts: [[ComponentID]]) -> [ComponentID] {
        parts.flatMap { $0 }
    }
}

#if canImport(UIKit)
import UIKit

/// Read-only context passed to a `StageLayout` during `prepare`, `update`, `layoutSubviews`, and `teardown`.
@MainActor
public struct StageLayoutContext<State> {
    /// The flat canvas view hosting all active component views as direct subviews.
    public let canvas: UIView

    /// The latest business state applied to `StageRuntime`, if any.
    public let state: State?

    /// Active component IDs in back-to-front z-order.
    public let componentIDs: [ComponentID]

    /// Session-scoped reactive bus for high-frequency layout signals (e.g. keyboard height, clean-screen mode).
    public let dataBoard: DataBoard

    /// Safe-area insets respected by `canvas` (automatically reflects `usesLayoutMarginsAsSafeArea`).
    public let safeAreaInsets: UIEdgeInsets

    private let viewByID: @MainActor (ComponentID) -> UIView?
    private let typedViewLookup: @MainActor (ComponentID, ObjectIdentifier) -> Any?
    private let guideLookup: @MainActor (AnchorID) -> UILayoutGuide

    init(
        canvas: UIView,
        state: State?,
        componentIDs: [ComponentID],
        dataBoard: DataBoard,
        safeAreaInsets: UIEdgeInsets,
        viewByID: @escaping @MainActor (ComponentID) -> UIView?,
        typedViewLookup: @escaping @MainActor (ComponentID, ObjectIdentifier) -> Any?,
        guideLookup: @escaping @MainActor (AnchorID) -> UILayoutGuide
    ) {
        self.canvas = canvas
        self.state = state
        self.componentIDs = componentIDs
        self.dataBoard = dataBoard
        self.safeAreaInsets = safeAreaInsets
        self.viewByID = viewByID
        self.typedViewLookup = typedViewLookup
        self.guideLookup = guideLookup
    }

    /// Returns the mounted `UIView` for an active component ID, if mounted on `canvas`.
    public func view(for id: ComponentID) -> UIView? {
        viewByID(id)
    }

    /// Returns the strongly typed view for an active component type, if mounted on `canvas`.
    public func view<C: Component>(for component: C.Type) -> C.Content? where C.State == State {
        typedViewLookup(component.id, ObjectIdentifier(component)) as? C.Content
    }

    /// Lazily creates or returns a named `UILayoutGuide` attached to `canvas`.
    /// `UILayoutGuide` creates zero extra `UIView`s and never intercepts touches.
    public func guide(for id: AnchorID) -> UILayoutGuide {
        guideLookup(id)
    }
}

/// Pluggable layout strategy for `StageCanvas`.
///
/// Implement `prepare(in:)` + `update(in:)` for flat native Auto Layout (or SnapKit),
/// `layoutSubviews(in:)` for pure `CGRect` frame calculation (or PinLayout / Yoga), or mix both.
@MainActor
public protocol StageLayout<State>: AnyObject {
    associatedtype State

    /// Called once when this layout is attached to `canvas` (ideal for setting up `UILayoutGuide` skeletons
    /// or subscribing to high-frequency `context.dataBoard` signals).
    func prepare(in context: StageLayoutContext<State>)

    /// Called whenever active components or business `state` change.
    func update(in context: StageLayoutContext<State>)

    /// Called inside `StageCanvas.layoutSubviews()` for frame-based layouts.
    func layoutSubviews(in context: StageLayoutContext<State>)

    /// Called before this layout is detached or replaced by another `StageLayout`.
    func teardown(in context: StageLayoutContext<State>)
}

public extension StageLayout {
    func prepare(in context: StageLayoutContext<State>) {}
    func update(in context: StageLayoutContext<State>) {}
    func layoutSubviews(in context: StageLayoutContext<State>) {}
    func teardown(in context: StageLayoutContext<State>) {}
}
#endif
