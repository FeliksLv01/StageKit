import Observation

public enum PageConfigurationError: Error, Equatable {
    case duplicateComponent(PageComponentID)
    case duplicateService(String)
    case duplicatePlacement(PageComponentID)
    case unknownComponent(PageComponentID)
    case missingService(component: PageComponentID, service: String)
    case reentrantUpdate
}

@MainActor
@Observable
public final class PageRuntime<Definition: PageDefinition> {
    public private(set) var session: PageSessionID?
    public private(set) var placements: [PagePlacement<Definition.Region>] = []

    private let registry: [PageComponentID: PageComponentRegistration<Definition.State, Definition.Content>]
    private let serviceRegistrations: [PageServiceRegistration]
    @ObservationIgnored private var components: [PageComponentID: ActivePageComponent<Definition.State, Definition.Content>] = [:]
    @ObservationIgnored private var services: [ObjectIdentifier: any PageService] = [:]
    @ObservationIgnored private var runningServiceKeys: [ObjectIdentifier] = []
    @ObservationIgnored private var isUpdating = false

    public init() throws {
        var registry: [PageComponentID: PageComponentRegistration<Definition.State, Definition.Content>] = [:]
        for component in Definition.components {
            if registry.updateValue(component, forKey: component.id) != nil {
                throw PageConfigurationError.duplicateComponent(component.id)
            }
        }

        var serviceKeys: Set<ObjectIdentifier> = []
        let registrations = Definition.services
        for service in registrations {
            guard serviceKeys.insert(service.key).inserted else {
                throw PageConfigurationError.duplicateService(String(describing: service.type))
            }
        }

        self.registry = registry
        serviceRegistrations = registrations
    }

    public func apply(_ state: Definition.State, session nextSession: PageSessionID) throws {
        guard !isUpdating else { throw PageConfigurationError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        let nextPlacements = Definition.layout(for: state)
        let (nextIDs, requiredServices) = try resolve(nextPlacements)
        let switchingSession = session != nextSession

        for placement in placements.reversed() {
            let id = placement.component
            let stays = nextIDs.contains(id)
            if switchingSession || !stays {
                components[id]?.unbind()
            }
            if !stays {
                components[id] = nil
            }
        }

        stopServices(except: switchingSession ? [] : requiredServices)
        for registration in serviceRegistrations where requiredServices.contains(registration.key) {
            guard services[registration.key] == nil else { continue }
            let service = registration.make()
            service.start(in: nextSession)
            services[registration.key] = service
            runningServiceKeys.append(registration.key)
        }

        for placement in nextPlacements {
            let id = placement.component
            guard let registration = registry[id] else { continue }
            if !switchingSession, let component = components[id] {
                component.update(state)
                continue
            }

            var component = components[id] ?? registration.make()
            let required = Set(registration.requiredServices.map(ObjectIdentifier.init))
            let context = PageContext(
                session: nextSession,
                state: state,
                services: services.filter { required.contains($0.key) }
            )
            component.bind(context)
            if component.view == nil {
                component.view = component.makeView()
            }
            components[id] = component
        }

        session = nextSession
        placements = nextPlacements
    }

    public func close() throws {
        guard !isUpdating else { throw PageConfigurationError.reentrantUpdate }
        isUpdating = true
        defer { isUpdating = false }

        for placement in placements.reversed() {
            components[placement.component]?.unbind()
        }
        components.removeAll()
        stopServices(except: [])
        placements = []
        session = nil
    }

    public func view(for id: PageComponentID) -> Definition.Content? {
        components[id]?.view
    }

    public func service<Service: PageService>(_ type: Service.Type) -> Service? {
        services[ObjectIdentifier(type)] as? Service
    }

    private func resolve(
        _ placements: [PagePlacement<Definition.Region>]
    ) throws -> (Set<PageComponentID>, Set<ObjectIdentifier>) {
        var componentIDs: Set<PageComponentID> = []
        let registeredServices = Set(serviceRegistrations.map(\.key))
        var requiredServices = Set(serviceRegistrations.filter { $0.lifetime == .session }.map(\.key))

        for placement in placements {
            let id = placement.component
            guard componentIDs.insert(id).inserted else {
                throw PageConfigurationError.duplicatePlacement(id)
            }
            guard let component = registry[id] else {
                throw PageConfigurationError.unknownComponent(id)
            }
            for dependency in component.requiredServices {
                let key = ObjectIdentifier(dependency)
                guard registeredServices.contains(key) else {
                    throw PageConfigurationError.missingService(component: id, service: String(describing: dependency))
                }
                requiredServices.insert(key)
            }
        }
        return (componentIDs, requiredServices)
    }

    private func stopServices(except retained: Set<ObjectIdentifier>) {
        for key in runningServiceKeys.reversed() where !retained.contains(key) {
            services.removeValue(forKey: key)?.stop()
        }
        runningServiceKeys.removeAll { !retained.contains($0) }
    }
}
