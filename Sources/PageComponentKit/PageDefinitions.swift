/// Marks a class as a `PageComponent`, automatically generating protocol conformance,
/// a stable `PageComponentID`, and `@PageInjected` service dependency metadata.
@attached(member, names: named(id), named(requiredServices), named(serviceDependencies), named(pageInjections))
@attached(extension, conformances: PageComponent)
public macro PageComponent(_ id: String? = nil, services: [Any.Type] = []) =
    #externalMacro(module: "PageComponentKitMacros", type: "PageComponentMacro")

/// A stable identifier used by `PageRuntime` to match, diff, and reuse component instances across layouts.
public struct PageComponentID: Hashable, Sendable, Codable, ExpressibleByStringLiteral {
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

/// Identifies a logical business session (for example, a live room ID or document ID).
/// Switching sessions unbinds active components and resets scoped services while preserving component instances and views.
public struct PageSessionID: Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }
}

/// Contextual data passed to `PageComponent.bind(_:)` when a component enters a layout or session.
@MainActor
public struct PageContext<State> {
    public let session: PageSessionID
    public let state: State
    let resolver: PageServiceResolver

    /// Resolves a declared service by type.
    public func service<Service>(_ type: Service.Type) -> Service? {
        resolver.service(type)
    }

    /// Resolves a declared service by its `PageServices` key path.
    public func service<Service>(_ path: KeyPath<PageServices, PageServiceEntry<Service>>) -> Service? {
        resolver.service(path)
    }
}

/// A self-contained UI unit managed by `PageRuntime` and laid out by `PageCanvasView`.
@MainActor
public protocol PageComponent: AnyObject {
    associatedtype State
    associatedtype Content

    static var id: PageComponentID { get }
    static var requiredServices: [Any.Type] { get }
    static var serviceDependencies: [PageServiceDependency] { get }
    var pageInjections: [any PageInjection] { get }

    init()

    /// Called when the component is first activated in a session or re-bound to a new session.
    func bind(_ context: PageContext<State>)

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
}

public extension PageComponent {
    static var requiredServices: [Any.Type] { [] }
    static var serviceDependencies: [PageServiceDependency] { [] }
    var pageInjections: [any PageInjection] { [] }

    func bind(_ context: PageContext<State>) {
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
}

/// Type-erased factory metadata for registering a `PageComponent` in a `PageDefinition`.
public struct PageComponentRegistration<State, Content> {
    let id: PageComponentID
    let requiredServices: [PageServiceDependency]
    let make: @MainActor () -> ActivePageComponent<State, Content>

    @MainActor
    public init<Component: PageComponent>(_ type: Component.Type)
    where Component.State == State, Component.Content == Content {
        self.init(type, content: { $0 })
    }

    @MainActor
    public init<Component: PageComponent>(
        _ type: Component.Type,
        content: @escaping @MainActor (Component.Content) -> Content
    ) where Component.State == State {
        id = type.id
        requiredServices = type.requiredServices.map(PageServiceDependency.init) + type.serviceDependencies
        make = {
            let component = Component()
            return ActivePageComponent(
                componentType: ObjectIdentifier(type),
                injections: component.pageInjections,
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
                didLayout: component.didLayout
            )
        }
    }
}

@MainActor
struct ActivePageComponent<State, Content> {
    let componentType: ObjectIdentifier
    let injections: [any PageInjection]
    let bind: @MainActor (PageContext<State>) -> Void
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
    var resolver: PageServiceResolver?
    var view: (original: Any, content: Content)?
}

/// Mutable registry passed to `PageDefinition.registerComponents(in:)` for modular component registration.
@MainActor
public final class PageComponentRegistry<State, Content> {
    var registrations: [PageComponentRegistration<State, Content>] = []

    public init() {}

    public func register<Component: PageComponent>(_ type: Component.Type)
    where Component.State == State, Component.Content == Content {
        registrations.append(.init(type))
    }

    public func register<Component: PageComponent>(
        _ type: Component.Type,
        content: @escaping @MainActor (Component.Content) -> Content
    ) where Component.State == State {
        registrations.append(.init(type, content: content))
    }
}

/// Defines a page's available components, scoped services, and declarative layout tree.
@MainActor
public protocol PageDefinition {
    associatedtype State
    associatedtype Content

    /// Convenience alias for this page's component registry.
    typealias Registry = PageComponentRegistry<State, Content>

    /// Registers components available to this page. Supports modular grouping and conditional registration.
    func registerComponents(in registry: PageComponentRegistry<State, Content>)

    /// Registers scoped services available to components in this page.
    func autoRegister(in services: PageServices)

    /// Produces the declarative layout tree for the given `state`.
    static func layout(for state: State) throws -> PageLayoutNode
}

public extension PageDefinition {
    func registerComponents(in registry: PageComponentRegistry<State, Content>) {}
    func autoRegister(in services: PageServices) {}
}
