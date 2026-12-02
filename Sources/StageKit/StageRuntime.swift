import Foundation
import Observation

/// Configuration and runtime validation errors thrown by `StageRuntime`.
public enum StageError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case duplicateComponent(ComponentID)
    case duplicateService(String)
    case duplicatePlacement(ComponentID)
    case unknownComponent(ComponentID)
    case missingService(component: ComponentID, service: String)
    case ambiguousService(component: ComponentID, service: String)
    case reentrantUpdate

    public var description: String {
        switch self {
        case let .duplicateComponent(id):
            "Duplicate component registration for ID '\(id.rawValue)'."
        case let .duplicateService(name):
            "Duplicate service registration for '\(name)'."
        case let .duplicatePlacement(id):
            "Component '\(id.rawValue)' appears more than once in the same layout."
        case let .unknownComponent(id):
            "Layout references unregistered component ID '\(id.rawValue)'."
        case let .missingService(component, service):
            "Component '\(component.rawValue)' requires unregistered service '\(service)'."
        case let .ambiguousService(component, service):
            "Component '\(component.rawValue)' has ambiguous type-based dependency on '\(service)'. Use a Services key path."
        case .reentrantUpdate:
            "Reentrant call to StageRuntime.apply(_:session:) or close() is not allowed."
        }
    }

    public var errorDescription: String? { description }
}

/// Coordinates component instantiation, reuse, anchor resolution, scoped service lifecycles,
/// session-scoped `DataBoard` messaging, and infinite-feed visibility states.
@MainActor
@Observable
public final class StageRuntime<Definition: Stage> {
    /// The active session ID, or `nil` before the first `apply` or after `close()`.
    public private(set) var session: SessionID?

    /// The resolved declarative layout tree (all anchors expanded).
    public private(set) var layout: LayoutNode = .empty

    /// Active component IDs in depth-first declaration order (which also defines z-order).
    public private(set) var componentIDs: [ComponentID] = []

    /// Current infinite-feed visibility state.
    public private(set) var visibility: Visibility = .offScreen

    /// Session-scoped reactive key-value bus shared by all active components and the host.
    /// Cleared automatically when switching sessions or closing the runtime.
    public let dataBoard = DataBoard()

    private let registrationOrder: [ComponentID]
    private let registry: [ComponentID: ComponentRegistration<Definition.State, Definition.Content>]
    private let catalog: ServiceCatalog
    @ObservationIgnored private var components: [ComponentID: ActiveComponent<Definition.State, Definition.Content>] = [:]
    @ObservationIgnored private var services: [ServiceKey: ServiceSlot] = [:]
    @ObservationIgnored private var isUpdating = false
    @ObservationIgnored private weak var hostOwner: AnyObject?
    @ObservationIgnored private var hostWillRemove: (([ComponentID]) -> Void)?
    @ObservationIgnored private var hostDidUpdate: (() -> Void)?

    /// Initializes the runtime by validating component and service registrations from `definition`.
    public init(_ definition: Definition) throws {
        var order: [ComponentID] = []
        var registry: [ComponentID: ComponentRegistration<Definition.State, Definition.Content>] = [:]
        let componentRegistry = ComponentRegistry<Definition.State, Definition.Content>()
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

    /// Evaluates `Definition.layout(for: state)`, expands any `Anchor` nodes with self-declared
    /// component contributions, reconciles components and scoped services, and notifies any attached host.
    public func apply(_ state: Definition.State, session nextSession: SessionID) throws {
        guard !isUpdating else { throw StageError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        let rawLayout = try Definition.layout(for: state)
        let nextLayout = resolveAnchors(in: rawLayout, for: state)
        let nextIDs = nextLayout.componentIDs()
        let (componentKeys, requiredServices) = try resolve(nextIDs)
        let switchingSession = session != nextSession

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
            dataBoard.clear()
        }

        let runtimeKeys = Set(catalog.definitions.compactMap { $0.value.scope == .runtime ? $0.key : nil })
        let retainedServices = switchingSession ? runtimeKeys : requiredServices.union(runtimeKeys)
        stopServices(except: retainedServices)

        for key in requiredServices where services[key] == nil {
            guard let definition = catalog.definitions[key], definition.scope != .unique else { continue }
            services[key] = makeServiceSlot(definition, session: nextSession)
        }

        // Pre-instantiate newly entering components so component-to-component protocol lookups
        // during `bind(_:)` can see peer components in the same layout pass.
        var freshlyBound: [ComponentID] = []
        for id in nextIDs {
            guard let registration = registry[id] else { continue }
            if !switchingSession, components[id] != nil {
                continue
            }
            if components[id] == nil {
                components[id] = registration.make()
            }
            freshlyBound.append(id)
        }

        let activeOrder = nextIDs
        let lookup: @MainActor () -> [AnyObject] = { [weak self] in
            guard let self else { return [] }
            return activeOrder.compactMap { self.components[$0]?.instance }
        }

        for id in nextIDs {
            guard var component = components[id] else { continue }
            if !switchingSession, !freshlyBound.contains(id) {
                component.update(state)
                continue
            }

            let required = componentKeys[id, default: []]
            let resolver = makeComponentResolver(required: required, session: nextSession)
            component.resolver = resolver
            for injection in component.injections { injection.bind(to: resolver) }
            components[id] = component
            component.bind(Context(
                session: nextSession,
                state: state,
                dataBoard: dataBoard,
                resolver: resolver,
                componentLookup: lookup
            ))
            if visibility != .offScreen {
                component.visibilityDidChange(visibility)
            }
        }

        session = nextSession
        layout = nextLayout
        componentIDs = nextIDs
        hostDidUpdate?()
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
    /// clears `dataBoard`, and resets the layout.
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
        dataBoard.clear()
        stopServices(except: [])
        layout = .empty
        componentIDs = []
        session = nil
        visibility = .offScreen
        hostDidUpdate?()
    }

    /// Returns the strongly typed view for an active component, lazily creating it if needed.
    public func view<C: Component>(for component: C.Type) -> C.Content?
    where C.State == Definition.State {
        guard let active = components[component.id], active.componentType == ObjectIdentifier(component) else { return nil }
        return ensureView(for: component.id)?.original as? C.Content
    }

    /// Returns the type-erased view for an active component ID, lazily creating it if needed.
    public func view(for id: ComponentID) -> Definition.Content? {
        ensureView(for: id)?.content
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

    private func resolveAnchors(in rawLayout: LayoutNode, for state: Definition.State) -> LayoutNode {
        guard rawLayout.containsAnchors else { return rawLayout }
        let explicitIDs = Set(rawLayout.componentIDs())
        var grouped: [AnchorID: [(order: Int, node: LayoutNode)]] = [:]

        for id in registrationOrder where !explicitIDs.contains(id) {
            guard let registration = registry[id],
                  let contribution = registration.layoutContribution(state) else { continue }
            grouped[contribution.anchor, default: []].append((contribution.order, contribution.node))
        }

        let sorted = grouped.mapValues { entries in
            entries.sorted { $0.order < $1.order }.map(\.node)
        }
        return rawLayout.resolvingAnchors(sorted)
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
                // Enables @OptionalInjected to resolve registered services without requiring upfront declaration.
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
