import Foundation

/// Configuration and runtime validation errors thrown by `StageRuntime`.
public enum StageError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case duplicateComponent(ComponentID)
    case duplicateService(String)
    case duplicatePlacement(ComponentID)
    case unknownComponent(ComponentID)
    case missingService(component: ComponentID, service: String)
    case ambiguousService(component: ComponentID, service: String)
    case reentrantUpdate
    case noActiveSession

    public var description: String {
        switch self {
        case let .duplicateComponent(id):
            "Duplicate component registration for ID '\(id.rawValue)'."
        case let .duplicateService(name):
            "Duplicate service registration for '\(name)'."
        case let .duplicatePlacement(id):
            "Component '\(id.rawValue)' appears more than once in the active component list."
        case let .unknownComponent(id):
            "Stage references unregistered component ID '\(id.rawValue)'."
        case let .missingService(component, service):
            "Component '\(component.rawValue)' requires unregistered service '\(service)'."
        case let .ambiguousService(component, service):
            "Component '\(component.rawValue)' has ambiguous type-based dependency on '\(service)'. Use a Services key path."
        case .reentrantUpdate:
            "Reentrant call to StageRuntime.enter, reload, or close is not allowed."
        case .noActiveSession:
            "Cannot reload components before entering a session."
        }
    }

    public var errorDescription: String? { description }
}

/// Coordinates component instantiation, reuse, scoped service lifecycles,
/// session-scoped Combine `Store` messaging, and infinite-feed visibility states.
@MainActor
public final class StageRuntime<Definition: Stage> {
    /// The active session ID, or `nil` before the first `enter(session:)` or after `close()`.
    public private(set) var session: SessionID?

    /// Active component IDs in back-to-front z-order.
    public private(set) var componentIDs: [ComponentID] = []

    /// Current infinite-feed visibility state.
    public private(set) var visibility: Visibility = .offScreen

    /// Session-scoped Combine reactive store shared by all active components, layouts, and the host.
    /// Cached values are cleared automatically when switching sessions or closing the runtime.
    public let store = Store()

    private let registrationOrder: [ComponentID]
    private let registry: [ComponentID: ComponentRegistration<Definition.Content>]
    private let catalog: ServiceCatalog
    private var components: [ComponentID: ActiveComponent<Definition.Content>] = [:]
    private var services: [ServiceKey: ServiceSlot] = [:]
    private var isUpdating = false
    private weak var hostOwner: AnyObject?
    private var hostWillRemove: (([ComponentID]) -> Void)?
    private var hostDidUpdate: (() -> Void)?

    /// Initializes the runtime by validating component and service registrations from `definition`.
    public init(_ definition: Definition) throws {
        var order: [ComponentID] = []
        var registry: [ComponentID: ComponentRegistration<Definition.Content>] = [:]
        let componentRegistry = ComponentRegistry<Definition.Content>()
        definition.registerComponents(in: componentRegistry)
        for component in componentRegistry.registrations {
            if registry.updateValue(component, forKey: component.id) != nil {
                throw StageError.duplicateComponent(component.id)
            }
            order.append(component.id)
        }

        let services = Services()
        definition.autoRegister(in: services)
        self.registrationOrder = order
        self.registry = registry
        catalog = try ServiceCatalog(services)
    }

    isolated deinit {
        tearDown()
    }

    /// Enters `nextSession` (or updates the current session), runs optional `prepare(store)` to seed
    /// session data, reconciles active components and scoped services, and notifies any attached `StageCanvas`.
    ///
    /// - When staying in the same session, unchanged components are **never** re-bound or woken up;
    ///   they react purely to the `Store` keys or `Service` publishers they subscribe to.
    /// - When switching sessions, `store` cache is cleared before `prepare` runs, old components are unbound,
    ///   and components surviving into the new session reuse their instances and views.
    public func enter(session nextSession: SessionID, prepare: ((Store) -> Void)? = nil) throws {
        guard !isUpdating else { throw StageError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        let switchingSession = session != nextSession

        // Evaluate candidate active list against a preview of the store if switching,
        // or directly against the live store if staying in the same session.
        let stagingStore: Store
        if switchingSession {
            stagingStore = Store()
            prepare?(stagingStore)
        } else {
            prepare?(store)
            stagingStore = store
        }

        let nextIDs = try evaluateActiveIDs(in: stagingStore)
        let (componentKeys, requiredServices) = try resolve(nextIDs)

        let removingIDs = componentIDs.reversed().filter { componentKeys[$0] == nil }
        if !removingIDs.isEmpty {
            hostWillRemove?(removingIDs)
        }

        for id in componentIDs.reversed() {
            let stays = componentKeys[id] != nil
            if switchingSession || !stays {
                unbind(id)
            }
            if !stays {
                components[id] = nil
            }
        }

        if switchingSession {
            store.clear()
            prepare?(store)
        }

        let runtimeKeys = Set(catalog.definitions.compactMap { $0.value.scope == .runtime ? $0.key : nil })
        let retainedServices = switchingSession ? runtimeKeys : requiredServices.union(runtimeKeys)
        stopServices(except: retainedServices)

        for key in requiredServices where services[key] == nil {
            guard let definition = catalog.definitions[key], definition.scope != .unique else { continue }
            services[key] = makeServiceSlot(definition, session: nextSession)
        }

        // Pre-instantiate newly entering components so component-to-component protocol lookups
        // during `bind(_:)` can see peer components in the same update pass.
        var toBind: [ComponentID] = []
        for id in nextIDs {
            guard let registration = registry[id] else { continue }
            if !switchingSession, components[id] != nil {
                continue
            }
            if components[id] == nil {
                components[id] = registration.make()
            }
            toBind.append(id)
        }

        let activeOrder = nextIDs
        let lookup: @MainActor () -> [AnyObject] = { [weak self] in
            guard let self else { return [] }
            return activeOrder.compactMap { self.components[$0]?.instance }
        }

        for id in toBind {
            guard var component = components[id] else { continue }
            let required = componentKeys[id, default: []]
            let resolver = makeComponentResolver(required: required, session: nextSession)
            component.resolver = resolver
            for injection in component.injections { injection.bind(to: resolver) }
            components[id] = component
            component.bind(Context(
                session: nextSession,
                store: store,
                resolver: resolver,
                componentLookup: lookup
            ))
            if visibility != .offScreen {
                component.visibilityDidChange(visibility)
            }
        }

        session = nextSession
        componentIDs = nextIDs
        hostDidUpdate?()
    }

    /// Re-evaluates active components and layout within the current session (e.g. after updating a `Store` flag
    /// that toggles component visibility or layout rules). Unchanged components are not re-bound.
    public func reload() throws {
        guard let currentSession = session else { throw StageError.noActiveSession }
        try enter(session: currentSession, prepare: nil)
    }

    /// Updates the infinite-feed visibility state and notifies all active components when it changes.
    public func setVisibility(_ next: Visibility) {
        guard visibility != next else { return }
        visibility = next
        for id in componentIDs {
            components[id]?.visibilityDidChange(next)
        }
    }

    /// Unbinds all active components, stops all running services (including `.runtime` services),
    /// clears `store`, and resets the active session.
    public func close() throws {
        guard !isUpdating else { throw StageError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        tearDown()
    }

    private func tearDown() {
        let removingIDs = Array(componentIDs.reversed())
        if !removingIDs.isEmpty {
            hostWillRemove?(removingIDs)
        }
        for id in componentIDs.reversed() { unbind(id) }
        components.removeAll()
        store.clear()
        stopServices(except: [])
        componentIDs = []
        session = nil
        visibility = .offScreen
        hostDidUpdate?()
    }

    /// Returns the strongly typed view for an active component, lazily creating it if needed.
    public func view<C: Component>(for component: C.Type) -> C.Content? {
        guard let active = components[component.id], active.componentType == ObjectIdentifier(component) else { return nil }
        return ensureView(for: component.id)?.original as? C.Content
    }

    /// Returns the type-erased view for an active component ID, lazily creating it if needed.
    public func view(for id: ComponentID) -> Definition.Content? {
        ensureView(for: id)?.content
    }

    func originalView(for id: ComponentID, expectedType: ObjectIdentifier) -> Any? {
        guard let active = components[id], active.componentType == expectedType else { return nil }
        return ensureView(for: id)?.original
    }

    /// Returns the first active component conforming to `protocolType`.
    public func component<P>(conformingTo protocolType: P.Type = P.self) -> P? {
        for id in componentIDs {
            if let match = components[id]?.instance as? P { return match }
        }
        return nil
    }

    /// Returns all active components conforming to `protocolType` in declaration order.
    public func components<P>(conformingTo protocolType: P.Type = P.self) -> [P] {
        componentIDs.compactMap { components[$0]?.instance as? P }
    }

    private func ensureView(for id: ComponentID) -> (original: Any, content: Definition.Content)? {
        guard var component = components[id] else { return nil }
        if let existing = component.view { return existing }
        let created = component.makeView()
        component.view = created
        components[id] = component
        return created
    }

    func attachHost(
        owner: AnyObject,
        willRemove: @escaping ([ComponentID]) -> Void,
        didUpdate: @escaping () -> Void
    ) {
        hostOwner = owner
        hostWillRemove = willRemove
        hostDidUpdate = didUpdate
    }

    func detachHost(owner: AnyObject) {
        guard hostOwner === owner else { return }
        hostOwner = nil
        hostWillRemove = nil
        hostDidUpdate = nil
    }

    func notifyWillMount(_ id: ComponentID) { components[id]?.willMount() }
    func notifyDidMount(_ id: ComponentID) { components[id]?.didMount() }
    func notifyWillUnmount(_ id: ComponentID) { components[id]?.willUnmount() }
    func notifyDidUnmount(_ id: ComponentID) { components[id]?.didUnmount() }
    func notifyWillAppear(_ id: ComponentID, animated: Bool) { components[id]?.willAppear(animated) }
    func notifyDidAppear(_ id: ComponentID, animated: Bool) { components[id]?.didAppear(animated) }
    func notifyWillDisappear(_ id: ComponentID, animated: Bool) { components[id]?.willDisappear(animated) }
    func notifyDidDisappear(_ id: ComponentID, animated: Bool) { components[id]?.didDisappear(animated) }
    func notifyDidLayout(_ id: ComponentID) { components[id]?.didLayout() }

    /// Resolves a shared, cached, or runtime-scoped service for the current session by type.
    public func service<Value>(_ type: Value.Type) -> Value? {
        guard let key = catalog.key(for: ServiceDependency(type)) else { return nil }
        return ensureRuntimeServiceSlot(for: key)?.resolve() as? Value
    }

    /// Resolves a shared, cached, or runtime-scoped service for the current session by key path.
    public func service<Value>(_ path: KeyPath<Services, ServiceEntry<Value>>) -> Value? {
        let key = catalog.registry[keyPath: path].key
        return ensureRuntimeServiceSlot(for: key)?.resolve() as? Value
    }

    // MARK: - Internal Resolution Helpers

    private func evaluateActiveIDs(in targetStore: Store) throws -> [ComponentID] {
        if let explicit = try Definition.components(in: targetStore) {
            return explicit
        }
        return registrationOrder.filter { id in
            registry[id]?.isActive(targetStore) == true
        }
    }

    private func makeServiceSlot(_ definition: ServiceDefinition, session: SessionID) -> ServiceSlot {
        ServiceSlot(definition, session: session) { [weak self] in
            guard let self else {
                return ServiceResolver(session: session, catalog: self!.catalog, slots: [:], unique: [:])
            }
            return self.makeServiceFactoryResolver(session: session)
        }
    }

    private func makeServiceFactoryResolver(session: SessionID) -> ServiceResolver {
        ServiceResolver(
            session: session,
            catalog: catalog,
            slots: services,
            unique: catalog.definitions.filter { $0.value.scope == .unique },
            fallbackResolve: { [weak self] key in
                self?.ensureSlotForDependency(key, session: session)
            },
            allowUnlistedLookup: true
        )
    }

    private func makeComponentResolver(required: Set<ServiceKey>, session: SessionID) -> ServiceResolver {
        ServiceResolver(
            session: session,
            catalog: catalog,
            slots: services.filter { required.contains($0.key) },
            unique: catalog.definitions.filter { required.contains($0.key) && $0.value.scope == .unique },
            fallbackResolve: { [weak self] key in
                self?.ensureSlotForDependency(key, session: session)
            }
        )
    }

    private func ensureRuntimeServiceSlot(for key: ServiceKey) -> ServiceSlot? {
        if let existing = services[key] { return existing }
        guard let definition = catalog.definitions[key], definition.scope == .runtime else { return nil }
        let slot = makeServiceSlot(definition, session: session ?? "")
        services[key] = slot
        return slot
    }

    private func ensureSlotForDependency(_ key: ServiceKey, session: SessionID) -> ServiceSlot? {
        if let existing = services[key] { return existing }
        guard let definition = catalog.definitions[key], definition.scope != .unique else { return nil }
        let slot = makeServiceSlot(definition, session: session)
        services[key] = slot
        return slot
    }

    private func resolve(
        _ ids: [ComponentID]
    ) throws -> ([ComponentID: Set<ServiceKey>], Set<ServiceKey>) {
        var componentKeys: [ComponentID: Set<ServiceKey>] = [:]
        var requiredServices = Set(catalog.definitions.compactMap {
            ($0.value.scope == .cached || $0.value.scope == .runtime) ? $0.key : nil
        })

        for id in ids {
            guard componentKeys[id] == nil else {
                throw StageError.duplicatePlacement(id)
            }
            guard let component = registry[id] else {
                throw StageError.unknownComponent(id)
            }
            var keys: Set<ServiceKey> = []
            for dependency in component.requiredServices {
                guard let key = catalog.key(for: dependency) else {
                    throw StageError.ambiguousService(component: id, service: String(describing: dependency.type))
                }
                guard catalog.definitions[key] != nil else {
                    throw StageError.missingService(component: id, service: key.member ?? String(describing: dependency.type))
                }
                keys.insert(key)
            }
            componentKeys[id] = keys
            requiredServices.formUnion(keys)
        }
        return (componentKeys, requiredServices)
    }

    private func unbind(_ id: ComponentID) {
        guard let component = components[id] else { return }
        component.unbind()
        for injection in component.injections { injection.bind(to: nil) }
        component.resolver?.invalidate()
    }

    private func stopServices(except retained: Set<ServiceKey>) {
        let removed = services.filter { !retained.contains($0.key) }
        services = services.filter { retained.contains($0.key) }
        for key in catalog.registrationOrder.reversed() { removed[key]?.stop() }
    }
}
