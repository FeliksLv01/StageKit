/// Marks a class as a `Component`, automatically generating protocol conformance,
/// a stable `ComponentID`, and service and state injection metadata.
@attached(member, names: named(id), named(requiredServices), named(serviceDependencies), named(serviceInjections), named(storeInjections))
@attached(extension, conformances: Component)
public macro Component(_ id: String? = nil, services: [Any.Type] = []) =
    #externalMacro(module: "StageKitMacros", type: "ComponentMacro")

/// A stable identifier used by `StageRuntime` to match, diff, and reuse component instances across updates and sessions.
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

/// Contextual handle passed to `Component.bind(_:)` when a component enters a stage or session.
@MainActor
public struct Context {
    public let session: SessionID
    public let store: Store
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

    /// Returns the first active component conforming to `protocolType`.
    public func component<P>(conformingTo protocolType: P.Type = P.self) -> P? {
        for instance in componentLookup() {
            if let match = instance as? P { return match }
        }
        return nil
    }

    /// Returns all active components conforming to `protocolType` in declaration order.
    public func components<P>(conformingTo protocolType: P.Type = P.self) -> [P] {
        componentLookup().compactMap { $0 as? P }
    }
}

/// A self-contained, reusable UI unit managed by `StageRuntime` and positioned by a `StageLayout`.
/// Components are decoupled from any monolithic page state and subscribe only to the state properties or `Service`s they need.
@MainActor
public protocol Component: AnyObject {
    associatedtype Content

    static var id: ComponentID { get }
    static var requiredServices: [Any.Type] { get }
    static var serviceDependencies: [ServiceDependency] { get }
    var serviceInjections: [any ServiceInjection] { get }
    var storeInjections: [any StoreInjection] { get }

    init()

    /// The component's root view (use `lazy var view = ...` so the view is created lazily on mount).
    var view: Content { get }

    /// Determines whether this component should be active given the current session `Store`.
    /// Returns `true` by default. Components returning `false` are never instantiated.
    static func isActive(in store: Store) -> Bool

    /// Called when the component is activated in a session or re-bound to a new session.
    func bind(_ context: Context)

    /// Called before the component is removed or before switching sessions.
    func unbind()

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
    var storeInjections: [any StoreInjection] { [] }

    static func isActive(in store: Store) -> Bool { true }

    func bind(_ context: Context) {}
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
public struct ComponentRegistration<Content> {
    let id: ComponentID
    let requiredServices: [ServiceDependency]
    let isActive: @MainActor (Store) -> Bool
    let make: @MainActor () -> ActiveComponent<Content>

    @MainActor
    public init<C: Component>(_ type: C.Type) where C.Content == Content {
        self.init(type, content: { $0 })
    }

    @MainActor
    public init<C: Component>(
        _ type: C.Type,
        content: @escaping @MainActor (C.Content) -> Content
    ) {
        id = type.id
        requiredServices = type.requiredServices.map(ServiceDependency.init) + type.serviceDependencies
        isActive = { store in type.isActive(in: store) }
        make = {
            let component = C()
            return ActiveComponent(
                instance: component,
                componentType: ObjectIdentifier(type),
                injections: component.serviceInjections,
                storeInjections: component.storeInjections,
                bind: component.bind,
                unbind: component.unbind,
                makeView: {
                    let view = component.view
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
struct ActiveComponent<Content> {
    let instance: AnyObject
    let componentType: ObjectIdentifier
    let injections: [any ServiceInjection]
    let storeInjections: [any StoreInjection]
    let bind: @MainActor (Context) -> Void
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

/// Mutable registry passed to `Stage.registerComponents(in:)` for modular and conditional registration.
@MainActor
public final class ComponentRegistry<Content> {
    var registrations: [ComponentRegistration<Content>] = []

    public init() {}

    public func register<C: Component>(_ type: C.Type) where C.Content == Content {
        registrations.append(.init(type))
    }

    public func register<C: Component>(
        _ type: C.Type,
        content: @escaping @MainActor (C.Content) -> Content
    ) {
        registrations.append(.init(type, content: content))
    }
}

/// Defines a stage's available components, scoped services, and optional active component selector.
@MainActor
public protocol Stage {
    associatedtype Content

    /// Convenience alias for this stage's component registry.
    typealias Registry = ComponentRegistry<Content>

    /// Registers components available to this stage in back-to-front z-order.
    /// Supports modular extensions and conditional registration (`if`, `#if DEBUG`, feature flags).
    func registerComponents(in registry: ComponentRegistry<Content>)

    /// Registers scoped services available to components in this stage.
    func autoRegister(in services: Services)

    /// Optionally returns an explicit list of active component IDs (in z-order) for the current `store`.
    /// Return `nil` (the default) to let each registered component self-declare activation via `Component.isActive(in:)`.
    static func components(in store: Store) throws -> [ComponentID]?
}

public extension Stage {
    func registerComponents(in registry: ComponentRegistry<Content>) {}
    func autoRegister(in services: Services) {}
    static func components(in store: Store) throws -> [ComponentID]? { nil }
}
