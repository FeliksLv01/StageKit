@attached(member, names: named(id), named(requiredServices))
@attached(extension, conformances: PageComponent)
public macro PageComponent(_ id: String, services: [any PageService.Type] = []) =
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

    public init(_ component: PageComponentID, in region: Region) {
        self.region = region
        self.component = component
    }
}

@MainActor
public protocol PageService: AnyObject {
    func start(in session: PageSessionID)
    func stop()
}

public struct PageServiceRegistration {
    public enum Lifetime {
        case whileUsed
        case session
    }

    let type: any PageService.Type
    let lifetime: Lifetime
    let make: @MainActor () -> any PageService

    public init<Service: PageService>(
        _ type: Service.Type,
        lifetime: Lifetime = .whileUsed,
        make: @escaping @MainActor () -> Service
    ) {
        self.type = type
        self.lifetime = lifetime
        self.make = make
    }

    var key: ObjectIdentifier { ObjectIdentifier(type) }
}

@MainActor
public struct PageContext<State> {
    public let session: PageSessionID
    public let state: State
    let services: [ObjectIdentifier: any PageService]

    public func service<Service: PageService>(_ type: Service.Type) -> Service? {
        services[ObjectIdentifier(type)] as? Service
    }
}

@MainActor
public protocol PageComponent: AnyObject {
    associatedtype State
    associatedtype Content

    static var id: PageComponentID { get }
    static var requiredServices: [any PageService.Type] { get }

    init()
    func bind(_ context: PageContext<State>)
    func update(_ state: State)
    func unbind()
    func makeView() -> Content
}

public extension PageComponent {
    static var requiredServices: [any PageService.Type] { [] }

    func bind(_ context: PageContext<State>) {
        update(context.state)
    }

    func update(_ state: State) {}
    func unbind() {}
}

public struct PageComponentRegistration<State, Content> {
    let id: PageComponentID
    let requiredServices: [any PageService.Type]
    let make: @MainActor () -> ActivePageComponent<State, Content>

    @MainActor
    public init<Component: PageComponent>(_ type: Component.Type) where Component.State == State, Component.Content == Content {
        id = type.id
        requiredServices = type.requiredServices
        make = {
            let component = Component()
            return ActivePageComponent(
                bind: component.bind,
                update: component.update,
                unbind: component.unbind,
                makeView: component.makeView
            )
        }
    }
}

@MainActor
struct ActivePageComponent<State, Content> {
    let bind: @MainActor (PageContext<State>) -> Void
    let update: @MainActor (State) -> Void
    let unbind: @MainActor () -> Void
    let makeView: @MainActor () -> Content
    var view: Content?
}

@MainActor
public protocol PageDefinition {
    associatedtype State
    associatedtype Region: Hashable
    associatedtype Content

    static var components: [PageComponentRegistration<State, Content>] { get }
    static var services: [PageServiceRegistration] { get }
    static func layout(for state: State) -> [PagePlacement<Region>]
}

public extension PageDefinition {
    static var services: [PageServiceRegistration] { [] }
}
