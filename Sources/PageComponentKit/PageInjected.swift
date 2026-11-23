@MainActor
final class ServiceSlot {
    private let definition: ServiceDefinition
    private let session: PageSessionID
    private var instance: Any?
    private var active = true
    private var resolving = false

    init(_ definition: ServiceDefinition, session: PageSessionID) {
        self.definition = definition
        self.session = session
    }

    func resolve() -> Any? {
        guard active, !resolving else { return nil }
        if let instance { return instance }
        resolving = true
        defer { resolving = false }
        let value = definition.make()
        guard active else { return nil }
        instance = value
        (value as? any PageService)?.start(in: session)
        return instance
    }

    func stop() {
        active = false
        let previous = instance
        instance = nil
        (previous as? any PageService)?.stop()
    }
}

// Each component binding owns its unique slots and borrows the page's shared slots.
@MainActor
public final class PageServiceResolver {
    private let catalog: ServiceCatalog
    private var slots: [ServiceKey: ServiceSlot]
    private var unique: [ServiceKey: ServiceDefinition]
    private var uniqueSlots: [ServiceSlot] = []
    private let session: PageSessionID

    init(session: PageSessionID, catalog: ServiceCatalog, slots: [ServiceKey: ServiceSlot], unique: [ServiceKey: ServiceDefinition]) {
        self.session = session
        self.catalog = catalog
        self.slots = slots
        self.unique = unique
    }

    public func service<Value>(_ type: Value.Type) -> Value? {
        resolve(PageServiceDependency(type))
    }

    public func service<Value>(_ path: KeyPath<PageServices, PageServiceEntry<Value>>) -> Value? {
        resolve(PageServiceDependency(path))
    }

    private func resolve<Value>(_ dependency: PageServiceDependency) -> Value? {
        guard let key = catalog.key(for: dependency) else { return nil }
        if slots[key] == nil { slots[key] = injectionSlot(key) }
        return slots[key]?.resolve() as? Value
    }

    fileprivate func injectionSlot(for dependency: PageServiceDependency) -> ServiceSlot? {
        catalog.key(for: dependency).flatMap(injectionSlot)
    }

    private func injectionSlot(_ key: ServiceKey) -> ServiceSlot? {
        guard let definition = unique[key] else { return slots[key] }
        let slot = ServiceSlot(definition, session: session)
        uniqueSlots.append(slot)
        return slot
    }

    func invalidate() {
        slots.removeAll()
        unique.removeAll()
        let previous = uniqueSlots
        uniqueSlots.removeAll()
        for slot in previous.reversed() { slot.stop() }
    }
}

@MainActor
public protocol PageInjection {
    func bind(to resolver: PageServiceResolver?)
}

@MainActor
@propertyWrapper
public final class PageInjected<Value>: PageInjection {
    private weak var slot: ServiceSlot?

    private let dependency: PageServiceDependency

    public init() {
        dependency = PageServiceDependency(Value.self)
    }

    public init(_ path: KeyPath<PageServices, PageServiceEntry<Value>>) {
        dependency = PageServiceDependency(path)
    }

    public var wrappedValue: Value {
        guard let value = slot?.resolve() as? Value else {
            preconditionFailure("Cannot resolve \(Value.self) outside an active component binding or during circular resolution.")
        }
        return value
    }

    public func bind(to resolver: PageServiceResolver?) {
        slot = resolver?.injectionSlot(for: dependency)
    }
}
