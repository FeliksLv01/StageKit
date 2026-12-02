import Combine
import Foundation

/// A session-scoped domain object. Use Combine's `@Published` for observable properties.
@MainActor
public protocol StageState: AnyObject {
    init()
}

/// Shares domain state within a session and delivers transient events by type.
@MainActor
public final class Store {
    private var states: [ObjectIdentifier: AnyObject] = [:]
    private var subjects: [ObjectIdentifier: AnyObject] = [:]

    public init() {}

    /// Returns the session's instance, creating it on first access.
    public func state<S: StageState>(_ type: S.Type = S.self) -> S {
        if let cached = existing(type) { return cached }
        let instance = type.init()
        states[ObjectIdentifier(type)] = instance
        return instance
    }

    /// Installs a custom instance under its static type.
    public func set<S: AnyObject>(_ state: S) {
        states[ObjectIdentifier(S.self)] = state
    }

    public func existing<S: AnyObject>(_ type: S.Type = S.self) -> S? {
        states[ObjectIdentifier(type)] as? S
    }

    public func remove<S: AnyObject>(_ type: S.Type) {
        states.removeValue(forKey: ObjectIdentifier(type))
    }

    /// Delivers an event synchronously to current subscribers.
    public func emit<Event>(_ event: Event) {
        let subject = subjects[ObjectIdentifier(Event.self)] as? PassthroughSubject<Event, Never>
        subject?.send(event)
    }

    public func publisher<Event>(for type: Event.Type = Event.self) -> AnyPublisher<Event, Never> {
        let key = ObjectIdentifier(type)
        if let subject = subjects[key] as? PassthroughSubject<Event, Never> {
            return subject.eraseToAnyPublisher()
        }
        let subject = PassthroughSubject<Event, Never>()
        subjects[key] = subject
        return subject.eraseToAnyPublisher()
    }

    public func subscribe<Event>(
        to type: Event.Type = Event.self,
        handler: @escaping @MainActor (Event) -> Void
    ) -> AnyCancellable {
        publisher(for: type).sink { handler($0) }
    }

    /// Releases all state objects while retaining event subscriptions.
    public func clear() {
        states.removeAll()
    }

    func replaceStates(with other: Store) {
        states = other.states
    }
}

@MainActor
public protocol StoreInjection: AnyObject {
    func bind(to store: Store)
    func unbind()
}

/// Resolves a state slice from the component's current session.
@MainActor
@propertyWrapper
public final class StoreState<Value>: StoreInjection {
    private weak var store: Store?
    private let resolve: @MainActor (Store) -> Value
    private let fallbackUnbound: (@MainActor () -> Value)?

    public init() where Value: StageState {
        resolve = { $0.state(Value.self) }
        fallbackUnbound = nil
    }

    public init<Wrapped: AnyObject>() where Value == Wrapped? {
        resolve = { $0.existing(Wrapped.self) }
        fallbackUnbound = { nil }
    }

    public var wrappedValue: Value {
        guard let store else {
            if let fallbackUnbound { return fallbackUnbound() }
            preconditionFailure("@StoreState<\(Value.self)> accessed before component was bound to a session.")
        }
        return resolve(store)
    }

    public func bind(to store: Store) {
        self.store = store
    }

    public func unbind() {
        store = nil
    }
}

/// A TTL-guarded handoff slot for transferring live resources (such as media players or RTC sessions)
/// seamlessly between preview and fullscreen containers without leaks.
@MainActor
public final class HandoffPool {
    private struct Entry {
        let value: AnyObject
        let task: Task<Void, Never>
        let expire: @MainActor () -> Void
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    isolated deinit {
        clear()
    }

    /// Deposits a live resource under `key`. If no consumer takes it before `ttl` seconds elapse,
    /// `onExpire` is invoked automatically to release or stop the resource.
    public func deposit<Resource: AnyObject>(
        _ resource: Resource,
        for key: String,
        ttl: TimeInterval = 0.5,
        onExpire: @escaping @MainActor (Resource) -> Void = { _ in }
    ) {
        if let existing = entries.removeValue(forKey: key) {
            existing.task.cancel()
            existing.expire()
        }

        let nanoseconds = UInt64(max(0, ttl) * 1_000_000_000)
        let task = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                return
            }
            guard let self, let entry = self.entries.removeValue(forKey: key) else { return }
            entry.expire()
        }

        entries[key] = Entry(
            value: resource,
            task: task,
            expire: { onExpire(resource) }
        )
    }

    /// Takes ownership of the deposited resource for `key`, cancelling its expiration timer.
    public func take<Resource: AnyObject>(
        for key: String,
        as type: Resource.Type = Resource.self
    ) -> Resource? {
        guard let entry = entries.removeValue(forKey: key) else { return nil }
        entry.task.cancel()
        return entry.value as? Resource
    }

    /// Expires and clears all pending handoff entries immediately.
    public func clear() {
        let pending = entries.values
        entries.removeAll()
        for entry in pending {
            entry.task.cancel()
            entry.expire()
        }
    }
}
