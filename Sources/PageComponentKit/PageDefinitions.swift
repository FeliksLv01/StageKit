@attached(member, names: named(id), named(requiredServices), named(serviceDependencies), named(pageInjections))
@attached(extension, conformances: PageComponent)
public macro PageComponent(_ id: String? = nil, services: [Any.Type] = []) =
    #externalMacro(module: "PageComponentKitMacros", type: "PageComponentMacro")

@attached(member, names: named(components))
@attached(extension, conformances: PageDefinition)
public macro PageManifest(_ components: Any.Type...) =
    #externalMacro(module: "PageComponentKitMacros", type: "PageManifestMacro")

public struct PageComponentID: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }
}

public struct PageSessionID: Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }
}

public struct PagePlacement<Region: Hashable>: Equatable {
    public let region: Region
    public let component: PageComponentID

    @MainActor
    public init<Component: PageComponent>(_ component: Component.Type, in region: Region) {
        self.init(component.id, in: region)
    }

    public init(_ component: PageComponentID, in region: Region) {
        self.region = region
        self.component = component
    }
}

@MainActor
public struct PageContext<State> {
    public let session: PageSessionID
    public let state: State
    let resolver: PageServiceResolver

    public func service<Service>(_ type: Service.Type) -> Service? {
        resolver.service(type)
    }

    public func service<Service>(_ path: KeyPath<PageServices, PageServiceEntry<Service>>) -> Service? {
        resolver.service(path)
    }
}

@MainActor
public protocol PageComponent: AnyObject {
    associatedtype State
    associatedtype Content

    static var id: PageComponentID { get }
    static var requiredServices: [Any.Type] { get }
    static var serviceDependencies: [PageServiceDependency] { get }
    var pageInjections: [any PageInjection] { get }

    init()
    func bind(_ context: PageContext<State>)
    func update(_ state: State)
    func unbind()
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

public struct PageComponentRegistration<State, Content> {
    let id: PageComponentID
    let requiredServices: [PageServiceDependency]
    let make: @MainActor () -> ActivePageComponent<State, Content>

    @MainActor
    public init<Component: PageComponent>(_ type: Component.Type) where Component.State == State, Component.Content == Content {
        self.init(type, content: { $0 })
    }

    @MainActor
    public init<Component: PageComponent>(_ type: Component.Type,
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

@MainActor
public protocol PageDefinition {
    associatedtype State
    associatedtype Region: Hashable
    associatedtype Content

    static var components: [PageComponentRegistration<State, Content>] { get }
    func registerComponents(in registry: PageComponentRegistry<State, Content>)
    func autoRegister(in services: PageServices)
    static func layout(for state: State) throws -> [PagePlacement<Region>]
}

public extension PageDefinition {
    static var components: [PageComponentRegistration<State, Content>] { [] }
    func registerComponents(in registry: PageComponentRegistry<State, Content>) {}
    func autoRegister(in services: PageServices) {}
}
