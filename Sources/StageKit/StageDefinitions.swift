/// Marks a class as a `Component`, automatically generating protocol conformance,
/// a stable `ComponentID`, and `@Injected` dependency metadata.
@attached(member, names: named(id), named(requiredServices), named(serviceDependencies), named(serviceInjections))
@attached(extension, conformances: Component)
public macro Component(_ id: String? = nil, services: [Any.Type] = []) =
    #externalMacro(module: "StageKitMacros", type: "ComponentMacro")

/// A stable identifier used by `StageRuntime` to match, diff, and reuse component instances across layouts.
public struct ComponentID: Hashable, Sendable, Codable, ExpressibleByStringLiteral {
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

/// Identifies a logical business session (for example, a live room ID or video stream ID).
/// Switching sessions unbinds active components and resets session-scoped services while preserving component instances and views.
public struct SessionID: Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }
}

/// Fine-grained visibility state for infinite-feed / paging containers (e.g. live rooms or short-video streams).
public enum Visibility: Equatable, Hashable, Sendable {
    /// Cell is outside the viewport or recycled.
    case offScreen
    /// Cell entered the viewport while scrolling.
    case onScreen
    /// User released drag targeting this page — ideal for pre-warming media playback.
    case willCenter
    /// Paging settled on this page — active foreground item.
    case centered
}

/// Contextual data passed to `Component.bind(_:)` when a component enters a layout or session.
@MainActor
public struct Context<State> {
    public let session: SessionID
    public let state: State
    public let dataBoard: DataBoard
    let resolver: ServiceResolver
    let componentLookup: @MainActor () -> [AnyObject]

    /// Resolves a declared service by type.
    public func service<Value>(_ type: Value.Type) -> Value? {
        resolver.service(type)
    }

    /// Resolves a declared service by its `Services` key path.
    public func service<Value>(_ path: KeyPath<Services, ServiceEntry<Value>>) -> Value? {
        resolver.service(path)
    }

    /// Returns the first active component conforming to `protocolType` (type-safe Swift replacement for ObjC `dataSourceForProtocol`).
    public func component<P>(conformingTo protocolType: P.Type = P.self) -> P? {
        for instance in componentLookup() {
            if let match = instance as? P { return match }
        }
        return nil
    }

    /// Returns all active components conforming to `protocolType` (type-safe Swift replacement for ObjC `messageSenderForProtocol`).
    public func components<P>(conformingTo protocolType: P.Type = P.self) -> [P] {
        componentLookup().compactMap { $0 as? P }
    }
}

/// A self-contained UI unit managed by `StageRuntime` and laid out by `StageCanvas`.
@MainActor
public protocol Component: AnyObject {
    associatedtype State
    associatedtype Content

    static var id: ComponentID { get }
    static var requiredServices: [Any.Type] { get }
    static var serviceDependencies: [ServiceDependency] { get }
    var serviceInjections: [any ServiceInjection] { get }

    init()

    /// Optional self-declared layout placement into a named `Anchor` in the page skeleton.
    /// Return `nil` when this component should not appear for `state` (or when placed explicitly by a layout).
    static func layoutContribution(for state: State) -> LayoutContribution?

    /// Called when the component is first activated in a session or re-bound to a new session.
    func bind(_ context: Context<State>)

    /// Called when the page state changes within the same session.
    func update(_ state: State)

    /// Called before the component is removed from the layout or before switching sessions.
    func unbind()

    /// Lazily creates or returns the component's root view.
    func makeView() -> Content

    func willMount()
    func didMount()
    func willUnmount()
    func didUnmount()
    func willAppear(_ animated: Bool)
    func didAppear(_ animated: Bool)
    func willDisappear(_ animated: Bool)
    func didDisappear(_ animated: Bool)
    func didLayout()

    /// Called when the enclosing feed/paging container's visibility state changes.
    func visibilityDidChange(_ visibility: Visibility)
}

public extension Component {
    static var requiredServices: [Any.Type] { [] }
    static var serviceDependencies: [ServiceDependency] { [] }
    var serviceInjections: [any ServiceInjection] { [] }

    static func layoutContribution(for state: State) -> LayoutContribution? { nil }

    func bind(_ context: Context<State>) {
        update(context.state)
    }

    func update(_ state: State) {}
    func unbind() {}

    func willMount() {}
    func didMount() {}
    func willUnmount() {}
    func didUnmount() {}
    func willAppear(_ animated: Bool) {}
    func didAppear(_ animated: Bool) {}
    func willDisappear(_ animated: Bool) {}
    func didDisappear(_ animated: Bool) {}
    func didLayout() {}
    func visibilityDidChange(_ visibility: Visibility) {}
}

/// Type-erased factory metadata for registering a `Component` in a `Stage`.
public struct ComponentRegistration<State, Content> {
    let id: ComponentID
    let requiredServices: [ServiceDependency]
    let layoutContribution: @MainActor (State) -> LayoutContribution?
    let make: @MainActor () -> ActiveComponent<State, Content>

    @MainActor
    public init<C: Component>(_ type: C.Type)
    where C.State == State, C.Content == Content {
        self.init(type, content: { $0 })
    }

    @MainActor
    public init<C: Component>(
        _ type: C.Type,
        content: @escaping @MainActor (C.Content) -> Content
    ) where C.State == State {
        id = type.id
        requiredServices = type.requiredServices.map(ServiceDependency.init) + type.serviceDependencies
        layoutContribution = { state in
            type.layoutContribution(for: state)
        }
        make = {
            let component = C()
            return ActiveComponent(
                instance: component,
                componentType: ObjectIdentifier(type),
                injections: component.serviceInjections,
                bind: component.bind,
                update: component.update,
                unbind: component.unbind,
                makeView: {
                    let view = component.makeView()
                    return (view, content(view))
                },
                willMount: component.willMount,
                didMount: component.didMount,
                willUnmount: component.willUnmount,
                didUnmount: component.didUnmount,
                willAppear: component.willAppear,
                didAppear: component.didAppear,
                willDisappear: component.willDisappear,
                didDisappear: component.didDisappear,
                didLayout: component.didLayout,
                visibilityDidChange: component.visibilityDidChange
            )
        }
    }
}

@MainActor
struct ActiveComponent<State, Content> {
    let instance: AnyObject
    let componentType: ObjectIdentifier
    let injections: [any ServiceInjection]
    let bind: @MainActor (Context<State>) -> Void
    let update: @MainActor (State) -> Void
    let unbind: @MainActor () -> Void
    let makeView: @MainActor () -> (original: Any, content: Content)
    let willMount: @MainActor () -> Void
    let didMount: @MainActor () -> Void
    let willUnmount: @MainActor () -> Void
    let didUnmount: @MainActor () -> Void
    let willAppear: @MainActor (Bool) -> Void
    let didAppear: @MainActor (Bool) -> Void
    let willDisappear: @MainActor (Bool) -> Void
    let didDisappear: @MainActor (Bool) -> Void
    let didLayout: @MainActor () -> Void
    let visibilityDidChange: @MainActor (Visibility) -> Void
    var resolver: ServiceResolver?
    var view: (original: Any, content: Content)?
}

/// Mutable registry passed to `Stage.registerComponents(in:)` for modular component registration.
@MainActor
public final class ComponentRegistry<State, Content> {
    var registrations: [ComponentRegistration<State, Content>] = []

    public init() {}

    public func register<C: Component>(_ type: C.Type)
    where C.State == State, C.Content == Content {
        registrations.append(.init(type))
    }

    public func register<C: Component>(
        _ type: C.Type,
        content: @escaping @MainActor (C.Content) -> Content
    ) where C.State == State {
        registrations.append(.init(type, content: content))
    }
}

/// Defines a page's available components, scoped services, and declarative layout skeleton or tree.
@MainActor
public protocol Stage {
    associatedtype State
    associatedtype Content

    /// Convenience alias for this page's component registry.
    typealias Registry = ComponentRegistry<State, Content>

    /// Registers components available to this page. Supports modular grouping and conditional registration.
    func registerComponents(in registry: ComponentRegistry<State, Content>)

    /// Registers scoped services available to components in this page.
    func autoRegister(in services: Services)

    /// Produces the declarative layout tree (or anchor skeleton) for the given `state`.
    static func layout(for state: State) throws -> LayoutNode
}

public extension Stage {
    func registerComponents(in registry: ComponentRegistry<State, Content>) {}
    func autoRegister(in services: Services) {}
}
