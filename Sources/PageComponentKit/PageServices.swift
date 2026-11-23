@MainActor
public protocol PageService: AnyObject {
    func start(in session: PageSessionID)
    func stop()
}

public enum PageServiceScope: Sendable {
    /// One instance per injected property for the duration of a component binding.
    case unique
    /// One instance while any mounted component declares the dependency.
    case shared
    /// One instance until the runtime switches sessions or closes.
    case cached
}

@MainActor
public final class PageServices {
    private var registrations: [PageServiceRegistration] = []

    public func service<Value>(_ type: Value.Type) -> PageServiceEntry<Value> {
        PageServiceEntry(registry: self, key: ServiceKey(type))
    }

    public func service<Value>(file: String = #fileID, member: String = #function) -> PageServiceEntry<Value> {
        PageServiceEntry(registry: self, key: ServiceKey(Value.self, file: file, member: member))
    }

    fileprivate func append(_ registration: PageServiceRegistration) {
        registrations.append(registration)
    }

    func definitions() throws -> [ServiceDefinition] {
        var keys: Set<ServiceKey> = []
        for registration in registrations {
            let key = registration.definition.key
            guard keys.insert(key).inserted else {
                throw PageConfigurationError.duplicateService(key.member ?? String(describing: registration.definition.type))
            }
        }
        return registrations.map(\.definition)
    }
}

@MainActor
public struct PageServiceEntry<Value> {
    fileprivate let registry: PageServices
    let key: ServiceKey

    @discardableResult
    public func register(_ make: @escaping @MainActor () -> Value) -> PageServiceRegistration {
        let registration = PageServiceRegistration(type: Value.self, key: key, make: make)
        registry.append(registration)
        return registration
    }
}

@MainActor
public final class PageServiceRegistration {
    fileprivate var definition: ServiceDefinition

    fileprivate init(type: Any.Type, key: ServiceKey, make: @escaping @MainActor () -> Any) {
        definition = ServiceDefinition(type: type, key: key, scope: .shared, make: make)
    }

    public func scope(_ scope: PageServiceScope) {
        definition.scope = scope
    }
}

struct ServiceDefinition {
    let type: Any.Type
    let key: ServiceKey
    var scope: PageServiceScope
    let make: @MainActor () -> Any
}

struct ServiceKey: Hashable {
    let type: ObjectIdentifier
    let file: String?
    let member: String?

    init(_ type: Any.Type, file: String? = nil, member: String? = nil) {
        self.type = ObjectIdentifier(type)
        self.file = file
        self.member = member
    }
}

@MainActor
public struct PageServiceDependency {
    let type: Any.Type
    let entry: (@MainActor (PageServices) -> ServiceKey)?

    public init(_ type: Any.Type) {
        self.type = type
        self.entry = nil
    }

    public init<Value>(_ path: KeyPath<PageServices, PageServiceEntry<Value>>) {
        type = Value.self
        entry = { $0[keyPath: path].key }
    }
}

@MainActor
struct ServiceCatalog {
    let registry: PageServices
    let definitions: [ServiceKey: ServiceDefinition]
    let registrationOrder: [ServiceKey]
    private let keysByType: [ObjectIdentifier: [ServiceKey]]

    init(_ services: PageServices) throws {
        registry = services
        let entries = try services.definitions()
        registrationOrder = entries.map(\.key)
        definitions = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0) })
        keysByType = Dictionary(grouping: registrationOrder, by: \.type)
    }

    // Only an ambiguous type has no key. A missing registration still has a key
    // so layout validation can name the exact entry that is missing.
    func key(for dependency: PageServiceDependency) -> ServiceKey? {
        if let entry = dependency.entry { return entry(registry) }
        let matches = keysByType[ObjectIdentifier(dependency.type), default: []]
        guard matches.count <= 1 else { return nil }
        return matches.first ?? ServiceKey(dependency.type)
    }
}
