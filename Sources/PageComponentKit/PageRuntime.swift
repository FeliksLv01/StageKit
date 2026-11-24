import Observation

public enum PageConfigurationError: Error, Equatable {
    case duplicateComponent(PageComponentID)
    case duplicateService(String)
    case duplicatePlacement(PageComponentID)
    case unknownComponent(PageComponentID)
    case missingService(component: PageComponentID, service: String)
    case ambiguousService(component: PageComponentID, service: String)
    case reentrantUpdate
}

@MainActor
@Observable
public final class PageRuntime<Definition: PageDefinition> {
    public private(set) var session: PageSessionID?
    public private(set) var placements: [PagePlacement<Definition.Region>] = []

    private let registry: [PageComponentID: PageComponentRegistration<Definition.State, Definition.Content>]
    private let catalog: ServiceCatalog
    @ObservationIgnored private var components: [PageComponentID: ActivePageComponent<Definition.State, Definition.Content>] = [:]
    @ObservationIgnored private var services: [ServiceKey: ServiceSlot] = [:]
    @ObservationIgnored private var isUpdating = false
    @ObservationIgnored private weak var hostOwner: AnyObject?
    @ObservationIgnored private var hostWillRemove: (([PageComponentID]) -> Void)?
    @ObservationIgnored private var hostDidUpdate: (() -> Void)?

    public init(_ definition: Definition) throws {
        var registry: [PageComponentID: PageComponentRegistration<Definition.State, Definition.Content>] = [:]
        let componentRegistry = PageComponentRegistry<Definition.State, Definition.Content>()
        definition.registerComponents(in: componentRegistry)
        for component in Definition.components + componentRegistry.registrations {
            if registry.updateValue(component, forKey: component.id) != nil {
                throw PageConfigurationError.duplicateComponent(component.id)
            }
        }

        let services = PageServices()
        definition.autoRegister(in: services)
        self.registry = registry
        catalog = try ServiceCatalog(services)
    }

    isolated deinit {
        tearDown()
    }

    public func apply(_ state: Definition.State, session nextSession: PageSessionID) throws {
        guard !isUpdating else { throw PageConfigurationError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        let nextPlacements = try Definition.layout(for: state)
        let (componentKeys, requiredServices) = try resolve(nextPlacements)
        let switchingSession = session != nextSession

        let removingIDs = placements.reversed().map(\.component).filter { componentKeys[$0] == nil }
        if !removingIDs.isEmpty {
            hostWillRemove?(removingIDs)
        }

        for placement in placements.reversed() {
            let id = placement.component
            let stays = componentKeys[id] != nil
            if switchingSession || !stays {
                unbind(id)
            }
            if !stays {
                components[id] = nil
            }
        }

        stopServices(except: switchingSession ? [] : requiredServices)
        for key in requiredServices where services[key] == nil {
            guard let definition = catalog.definitions[key], definition.scope != .unique else { continue }
            services[key] = ServiceSlot(definition, session: nextSession)
        }

        for placement in nextPlacements {
            let id = placement.component
            guard let registration = registry[id] else { continue }
            if !switchingSession, let component = components[id] {
                component.update(state)
                continue
            }

            var component = components[id] ?? registration.make()
            let required = componentKeys[id, default: []]
            let resolver = PageServiceResolver(
                session: nextSession,
                catalog: catalog,
                slots: services.filter { required.contains($0.key) },
                unique: catalog.definitions.filter { required.contains($0.key) && $0.value.scope == .unique }
            )
            component.resolver = resolver
            for injection in component.injections { injection.bind(to: resolver) }
            component.bind(PageContext(session: nextSession, state: state, resolver: resolver))
            components[id] = component
        }

        session = nextSession
        placements = nextPlacements
        hostDidUpdate?()
    }

    public func close() throws {
        guard !isUpdating else { throw PageConfigurationError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        tearDown()
    }

    private func tearDown() {
        let removingIDs = placements.reversed().map(\.component)
        if !removingIDs.isEmpty {
            hostWillRemove?(removingIDs)
        }
        for placement in placements.reversed() { unbind(placement.component) }
        components.removeAll()
        stopServices(except: [])
        placements = []
        session = nil
        hostDidUpdate?()
    }

    public func view<Component: PageComponent>(for component: Component.Type) -> Component.Content?
    where Component.State == Definition.State {
        guard let active = components[component.id], active.componentType == ObjectIdentifier(component) else { return nil }
        return ensureView(for: component.id)?.original as? Component.Content
    }

    public func view(for placement: PagePlacement<Definition.Region>) -> Definition.Content? {
        view(for: placement.component)
    }

    public func view(for id: PageComponentID) -> Definition.Content? {
        ensureView(for: id)?.content
    }

    private func ensureView(for id: PageComponentID) -> (original: Any, content: Definition.Content)? {
        guard var component = components[id] else { return nil }
        if let existing = component.view { return existing }
        let created = component.makeView()
        component.view = created
        components[id] = component
        return created
    }

    func attachHost(
        owner: AnyObject,
        willRemove: @escaping ([PageComponentID]) -> Void,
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

    func notifyWillMount(_ id: PageComponentID) { components[id]?.willMount() }
    func notifyDidMount(_ id: PageComponentID) { components[id]?.didMount() }
    func notifyWillUnmount(_ id: PageComponentID) { components[id]?.willUnmount() }
    func notifyDidUnmount(_ id: PageComponentID) { components[id]?.didUnmount() }
    func notifyWillAppear(_ id: PageComponentID, animated: Bool) { components[id]?.willAppear(animated) }
    func notifyDidAppear(_ id: PageComponentID, animated: Bool) { components[id]?.didAppear(animated) }
    func notifyWillDisappear(_ id: PageComponentID, animated: Bool) { components[id]?.willDisappear(animated) }
    func notifyDidDisappear(_ id: PageComponentID, animated: Bool) { components[id]?.didDisappear(animated) }
    func notifyDidLayout(_ id: PageComponentID) { components[id]?.didLayout() }

    public func service<Service>(_ type: Service.Type) -> Service? {
        guard let key = catalog.key(for: PageServiceDependency(type)) else { return nil }
        return services[key]?.resolve() as? Service
    }

    public func service<Service>(_ path: KeyPath<PageServices, PageServiceEntry<Service>>) -> Service? {
        services[catalog.registry[keyPath: path].key]?.resolve() as? Service
    }

    private func resolve(
        _ placements: [PagePlacement<Definition.Region>]
    ) throws -> ([PageComponentID: Set<ServiceKey>], Set<ServiceKey>) {
        var componentKeys: [PageComponentID: Set<ServiceKey>] = [:]
        var requiredServices = Set(catalog.definitions.compactMap { $0.value.scope == .cached ? $0.key : nil })

        for placement in placements {
            let id = placement.component
            guard componentKeys[id] == nil else {
                throw PageConfigurationError.duplicatePlacement(id)
            }
            guard let component = registry[id] else {
                throw PageConfigurationError.unknownComponent(id)
            }
            var keys: Set<ServiceKey> = []
            for dependency in component.requiredServices {
                guard let key = catalog.key(for: dependency) else {
                    throw PageConfigurationError.ambiguousService(component: id, service: String(describing: dependency.type))
                }
                guard catalog.definitions[key] != nil else {
                    throw PageConfigurationError.missingService(component: id, service: key.member ?? String(describing: dependency.type))
                }
                keys.insert(key)
            }
            componentKeys[id] = keys
            requiredServices.formUnion(keys)
        }
        return (componentKeys, requiredServices)
    }

    private func unbind(_ id: PageComponentID) {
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
