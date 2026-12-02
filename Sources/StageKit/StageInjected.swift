@MainActor
final class ServiceSlot {
    private let definition: ServiceDefinition
    private let session: SessionID
    private let resolverProvider: @MainActor () -> ServiceResolver
    private var instance: Any?
    private var active = true
    private var resolving = false

    init(
        _ definition: ServiceDefinition,
        session: SessionID,
        resolverProvider: @escaping @MainActor () -> ServiceResolver
    ) {
        self.definition = definition
        self.session = session
        self.resolverProvider = resolverProvider
    }

    func resolve() -> Any? {
        guard active, !resolving else { return nil }
        if let instance { return instance }
        resolving = true
        defer { resolving = false }
        let value = definition.make(resolverProvider())
        guard active else { return nil }
        instance = value
        (value as? any Service)?.start(in: session)
        return instance
    }

    func stop() {
        active = false
        let previous = instance
        instance = nil
        (previous as? any Service)?.stop()
    }
}

/// Resolves declared services within a component binding or service factory.
/// Each component binding owns its `.unique` slots and borrows the runtime's shared slots.
@MainActor
public final class ServiceResolver {
    private let catalog: ServiceCatalog
    private var slots: [ServiceKey: ServiceSlot]
    private var unique: [ServiceKey: ServiceDefinition]
    private var uniqueSlots: [ServiceSlot] = []
    private let session: SessionID
    private let fallbackResolve: (@MainActor (ServiceKey) -> ServiceSlot?)?
    private let allowUnlistedLookup: Bool

    init(
        session: SessionID,
        catalog: ServiceCatalog,
        slots: [ServiceKey: ServiceSlot],
        unique: [ServiceKey: ServiceDefinition],
        fallbackResolve: (@MainActor (ServiceKey) -> ServiceSlot?)? = nil,
        allowUnlistedLookup: Bool = false
    ) {
        self.session = session
        self.catalog = catalog
        self.slots = slots
        self.unique = unique
        self.fallbackResolve = fallbackResolve
        self.allowUnlistedLookup = allowUnlistedLookup
    }

    /// Resolves a service by type.
    public func service<Value>(_ type: Value.Type) -> Value? {
        resolve(ServiceDependency(type))
    }

    /// Resolves a service by its `Services` key path.
    public func service<Value>(_ path: KeyPath<Services, ServiceEntry<Value>>) -> Value? {
        resolve(ServiceDependency(path))
    }

    private func resolve<Value>(_ dependency: ServiceDependency) -> Value? {
        guard let key = catalog.key(for: dependency) else { return nil }
        if slots[key] == nil { slots[key] = injectionSlot(key, allowFallback: allowUnlistedLookup) }
        return slots[key]?.resolve() as? Value
    }

    fileprivate func injectionSlot(for dependency: ServiceDependency, allowFallback: Bool = false) -> ServiceSlot? {
        catalog.key(for: dependency).flatMap { injectionSlot($0, allowFallback: allowFallback) }
    }

    private func injectionSlot(_ key: ServiceKey, allowFallback: Bool) -> ServiceSlot? {
        if let definition = unique[key] {
            let slot = ServiceSlot(definition, session: session) { [weak self] in
                guard let self else {
                    return ServiceResolver(session: "", catalog: self!.catalog, slots: [:], unique: [:])
                }
                return self
            }
            uniqueSlots.append(slot)
            return slot
        }
        if let existing = slots[key] {
            return existing
        }
        return allowFallback ? fallbackResolve?(key) : nil
    }

    func invalidate() {
        slots.removeAll()
        unique.removeAll()
        let previous = uniqueSlots
        uniqueSlots.removeAll()
        for slot in previous.reversed() { slot.stop() }
    }
}

/// Internal protocol adopted by `@Injected`.
@MainActor
public protocol ServiceInjection {
    func bind(to resolver: ServiceResolver?)
}

private protocol OptionalServiceMarker {
    static var wrappedServiceType: Any.Type { get }
    static var nilValue: Self { get }
}

extension Optional: OptionalServiceMarker {
    static var wrappedServiceType: Any.Type { Wrapped.self }
    static var nilValue: Self { nil }
}

/// Injects a service into a `Component`.
///
/// - Non-optional properties (`@Injected(\.roomGifting) private var gifts`) are required dependencies
///   validated by `StageRuntime` before applying a layout.
/// - Optional properties (`@Injected(\.analytics) private var analytics: (any Analytics)?`) are optional
///   dependencies that safely resolve to `nil` when unregistered.
@MainActor
@propertyWrapper
public final class Injected<Value>: ServiceInjection {
    private weak var slot: ServiceSlot?
    private let dependency: ServiceDependency
    private let isOptional: Bool

    public init() {
        if let marker = Value.self as? any OptionalServiceMarker.Type {
            dependency = ServiceDependency(marker.wrappedServiceType)
            isOptional = true
        } else {
            dependency = ServiceDependency(Value.self)
            isOptional = false
        }
    }

    public init(_ path: KeyPath<Services, ServiceEntry<Value>>) {
        dependency = ServiceDependency(path)
        isOptional = false
    }

    public init<Wrapped>(_ path: KeyPath<Services, ServiceEntry<Wrapped>>) where Value == Wrapped? {
        dependency = ServiceDependency(path)
        isOptional = true
    }

    public var wrappedValue: Value {
        if let value = slot?.resolve() as? Value {
            return value
        }
        if let marker = Value.self as? any OptionalServiceMarker.Type {
            return marker.nilValue as! Value
        }
        preconditionFailure("Cannot resolve \(Value.self) outside an active component binding or during circular resolution.")
    }

    public func bind(to resolver: ServiceResolver?) {
        slot = resolver?.injectionSlot(for: dependency, allowFallback: isOptional)
    }
}
