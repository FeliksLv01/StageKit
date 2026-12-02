import Combine
import Foundation

/// A strongly typed key for storing state and publishing Combine events in `Store`.
public struct StoreKey<Value>: Hashable, Sendable {
    public let name: String

    public init(_ name: String) {
        self.name = name
    }

    public static func == (lhs: StoreKey<Value>, rhs: StoreKey<Value>) -> Bool {
        lhs.name == rhs.name
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
    }
}

/// A session-scoped, type-safe reactive state & event store powered by Combine.
///
/// - Use ``set(_:for:)`` (or subscript) for cached state that late-mounted components can read or replay.
/// - Use ``emit(_:for:)`` for transient events that should not be cached.
/// - Subscribe with ``publisher(for:replayCached:)`` or ``subscribe(to:replayCached:handler:)`` using standard Combine `AnyCancellable`.
@MainActor
public final class Store {
    private struct StorageKey: Hashable {
        let name: String
        let type: ObjectIdentifier
    }

    private var cachedValues: [StorageKey: Any] = [:]
    private var subjects: [StorageKey: PassthroughSubject<Any, Never>] = [:]

    public init() {}

    /// Stores `value` in the session cache and publishes it to all active Combine subscribers of `key`.
    public func set<Value>(_ value: Value, for key: StoreKey<Value>) {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        cachedValues[storageKey] = value
        subjects[storageKey]?.send(value)
    }

    /// Publishes a transient event `value` to all active subscribers of `key` without caching it.
    public func emit<Value>(_ value: Value, for key: StoreKey<Value>) {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        subjects[storageKey]?.send(value)
    }

    /// Reads or writes the cached value for `key`. Setting `nil` removes the cached value.
    public subscript<Value>(_ key: StoreKey<Value>) -> Value? {
        get {
            value(for: key)
        }
        set {
            if let newValue {
                set(newValue, for: key)
            } else {
                removeValue(for: key)
            }
        }
    }

    /// Returns the last cached value stored for `key`, if any.
    public func value<Value>(for key: StoreKey<Value>) -> Value? {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        return cachedValues[storageKey] as? Value
    }

    /// Removes any cached value stored for `key`.
    public func removeValue<Value>(for key: StoreKey<Value>) {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        cachedValues.removeValue(forKey: storageKey)
    }

    /// Returns a Combine publisher emitting values sent for `key`.
    /// Set `replayCached: true` to immediately emit the current cached value upon subscription.
    public func publisher<Value>(
        for key: StoreKey<Value>,
        replayCached: Bool = false
    ) -> AnyPublisher<Value, Never> {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        let subject = subjects[storageKey] ?? {
            let created = PassthroughSubject<Any, Never>()
            subjects[storageKey] = created
            return created
        }()

        let stream = subject.compactMap { $0 as? Value }
        if replayCached, let cached = cachedValues[storageKey] as? Value {
            return Publishers.Concatenate(prefix: Just(cached), suffix: stream)
                .eraseToAnyPublisher()
        }
        return stream.eraseToAnyPublisher()
    }

    /// Convenience Combine subscription returning an `AnyCancellable`.
    public func subscribe<Value>(
        to key: StoreKey<Value>,
        replayCached: Bool = false,
        handler: @escaping @MainActor (Value) -> Void
    ) -> AnyCancellable {
        publisher(for: key, replayCached: replayCached).sink { value in
            handler(value)
        }
    }

    /// Clears all cached values (automatically called when switching sessions or closing the runtime).
    /// Active Combine subjects remain intact so long-lived subscribers (such as `StageLayout`) survive session switches.
    public func clear() {
        cachedValues.removeAll()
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
