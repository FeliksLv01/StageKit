/// Lifecycle protocol for services that need to start when a session begins and clean up when stopped.
@MainActor
public protocol Service: AnyObject {
    func start(in session: SessionID)
    func stop()
}

/// Controls how a registered service instance is shared and when it is stopped.
public enum ServiceScope: Sendable {
    /// One instance per injected property for the duration of a component binding.
    case unique
    /// One instance shared within the active session while any mounted component declares the dependency.
    case shared
    /// One instance shared within the active session until the runtime switches sessions or closes.
    case cached
    /// One instance shared across session switches for the entire lifetime of the `StageRuntime` until `close()`.
    case runtime
}

/// Registry for declaring scoped services available to a page's components.
@MainActor
public final class Services {
    private var registrations: [ServiceRegistration] = []

    public init() {}

    /// Creates a type-keyed service entry.
    public func service<Value>(_ type: Value.Type) -> ServiceEntry<Value> {
        ServiceEntry(registry: self, key: ServiceKey(type))
    }

    /// Creates a property-keyed service entry (for `extension Services { var foo: ServiceEntry<...> { service() } }`).
    public func service<Value>(file: String = #fileID, member: String = #function) -> ServiceEntry<Value> {
        ServiceEntry(registry: self, key: ServiceKey(Value.self, file: file, member: member))
    }

    fileprivate func append(_ registration: ServiceRegistration) {
        registrations.append(registration)
    }

    func definitions() throws -> [ServiceDefinition] {
        var keys: Set<ServiceKey> = []
        for registration in registrations {
            let key = registration.definition.key
            guard keys.insert(key).inserted else {
                throw StageError.duplicateService(key.member ?? String(describing: registration.definition.type))
            }
        }
        return registrations.map(\.definition)
    }
}

/// Represents a named or typed slot in `Services` that can register a factory closure.
@MainActor
public struct ServiceEntry<Value> {
    fileprivate let registry: Services
    let key: ServiceKey

    /// Registers a zero-argument service factory.
    @discardableResult
    public func register(_ make: @escaping @MainActor () -> Value) -> ServiceRegistration {
        register { _ in make() }
    }

    /// Registers a service factory that can resolve other services via `ServiceResolver`.
    @discardableResult
    public func register(_ make: @escaping @MainActor (ServiceResolver) -> Value) -> ServiceRegistration {
        let registration = ServiceRegistration(type: Value.self, key: key, make: make)
        registry.append(registration)
        return registration
    }
}

/// Handle returned by `ServiceEntry.register(_:)` for configuring the service's `ServiceScope`.
@MainActor
public final class ServiceRegistration {
    fileprivate var definition: ServiceDefinition

    fileprivate init(type: Any.Type, key: ServiceKey, make: @escaping @MainActor (ServiceResolver) -> Any) {
        definition = ServiceDefinition(type: type, key: key, scope: .shared, make: make)
    }

    /// Configures the lifecycle scope for this service registration (defaults to `.shared`).
    public func scope(_ scope: ServiceScope) {
        definition.scope = scope
    }
}

struct ServiceDefinition {
    let type: Any.Type
    let key: ServiceKey
    var scope: ServiceScope
    let make: @MainActor (ServiceResolver) -> Any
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

/// Describes a required or optional service dependency collected by `@Component`.
@MainActor
public struct ServiceDependency {
    let type: Any.Type
    let entry: (@MainActor (Services) -> ServiceKey)?

    public init(_ type: Any.Type) {
        self.type = type
        self.entry = nil
    }

    public init<Value>(_ path: KeyPath<Services, ServiceEntry<Value>>) {
        type = Value.self
        entry = { $0[keyPath: path].key }
    }
}

@MainActor
struct ServiceCatalog {
    let registry: Services
    let definitions: [ServiceKey: ServiceDefinition]
    let registrationOrder: [ServiceKey]
    private let keysByType: [ObjectIdentifier: [ServiceKey]]

    init(_ services: Services) throws {
        registry = services
        let entries = try services.definitions()
        registrationOrder = entries.map(\.key)
        definitions = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0) })
        keysByType = Dictionary(grouping: registrationOrder, by: \.type)
    }

    // Only an ambiguous type has no key. A missing registration still has a key
    // so layout validation can name the exact entry that is missing.
    func key(for dependency: ServiceDependency) -> ServiceKey? {
        if let entry = dependency.entry { return entry(registry) }
        let matches = keysByType[ObjectIdentifier(dependency.type), default: []]
        guard matches.count <= 1 else { return nil }
        return matches.first ?? ServiceKey(dependency.type)
    }
}
