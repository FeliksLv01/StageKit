import Foundation
import Observation

/// Configuration and runtime validation errors thrown by `PageRuntime`.
public enum PageConfigurationError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case duplicateComponent(PageComponentID)
    case duplicateService(String)
    case duplicatePlacement(PageComponentID)
    case unknownComponent(PageComponentID)
    case missingService(component: PageComponentID, service: String)
    case ambiguousService(component: PageComponentID, service: String)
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
            "Component '\(component.rawValue)' has ambiguous type-based dependency on '\(service)'. Use a PageServices key path."
        case .reentrantUpdate:
            "Reentrant call to PageRuntime.apply(_:session:) or close() is not allowed."
        }
    }

    public var errorDescription: String? { description }
}

/// Coordinates component instantiation, reuse, layout diffing, and scoped service lifecycles.
@MainActor
@Observable
public final class PageRuntime<Definition: PageDefinition> {
    /// The active session ID, or `nil` before the first `apply` or after `close()`.
    public private(set) var session: PageSessionID?

    /// The current declarative layout tree.
    public private(set) var layout: PageLayoutNode = .empty

    /// Active component IDs in depth-first declaration order (which also defines z-order).
    public private(set) var componentIDs: [PageComponentID] = []

    private let registry: [PageComponentID: PageComponentRegistration<Definition.State, Definition.Content>]
    private let catalog: ServiceCatalog
    @ObservationIgnored private var components: [PageComponentID: ActivePageComponent<Definition.State, Definition.Content>] = [:]
    @ObservationIgnored private var services: [ServiceKey: ServiceSlot] = [:]
    @ObservationIgnored private var isUpdating = false
    @ObservationIgnored private weak var hostOwner: AnyObject?
    @ObservationIgnored private var hostWillRemove: (([PageComponentID]) -> Void)?
    @ObservationIgnored private var hostDidUpdate: (() -> Void)?

    /// Initializes the runtime by validating component and service registrations from `definition`.
    public init(_ definition: Definition) throws {
        var registry: [PageComponentID: PageComponentRegistration<Definition.State, Definition.Content>] = [:]
        let componentRegistry = PageComponentRegistry<Definition.State, Definition.Content>()
        definition.registerComponents(in: componentRegistry)
        for component in componentRegistry.registrations {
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

    /// Evaluates `Definition.layout(for: state)`, reconciles active components and scoped services,
    /// and notifies any attached host canvas.
    public func apply(_ state: Definition.State, session nextSession: PageSessionID) throws {
        guard !isUpdating else { throw PageConfigurationError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        let nextLayout = try Definition.layout(for: state)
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

        stopServices(except: switchingSession ? [] : requiredServices)
        for key in requiredServices where services[key] == nil {
            guard let definition = catalog.definitions[key], definition.scope != .unique else { continue }
            services[key] = ServiceSlot(definition, session: nextSession)
        }

        for id in nextIDs {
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
        layout = nextLayout
        componentIDs = nextIDs
        hostDidUpdate?()
    }

    /// Unbinds all active components, stops all running services, and clears the current layout.
    public func close() throws {
        guard !isUpdating else { throw PageConfigurationError.reentrantUpdate }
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
        stopServices(except: [])
        layout = .empty
        componentIDs = []
        session = nil
        hostDidUpdate?()
    }

    /// Returns the strongly typed view for an active component, lazily creating it if needed.
    public func view<Component: PageComponent>(for component: Component.Type) -> Component.Content?
    where Component.State == Definition.State {
        guard let active = components[component.id], active.componentType == ObjectIdentifier(component) else { return nil }
        return ensureView(for: component.id)?.original as? Component.Content
    }

    /// Returns the type-erased view for an active component ID, lazily creating it if needed.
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

    /// Resolves a shared or cached service for the current session by type.
    public func service<Service>(_ type: Service.Type) -> Service? {
        guard let key = catalog.key(for: PageServiceDependency(type)) else { return nil }
        return services[key]?.resolve() as? Service
    }

    /// Resolves a shared or cached service for the current session by key path.
    public func service<Service>(_ path: KeyPath<PageServices, PageServiceEntry<Service>>) -> Service? {
        services[catalog.registry[keyPath: path].key]?.resolve() as? Service
    }

    private func resolve(
        _ ids: [PageComponentID]
    ) throws -> ([PageComponentID: Set<ServiceKey>], Set<ServiceKey>) {
        var componentKeys: [PageComponentID: Set<ServiceKey>] = [:]
        var requiredServices = Set(catalog.definitions.compactMap { $0.value.scope == .cached ? $0.key : nil })

        for id in ids {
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
