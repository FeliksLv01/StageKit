import Foundation

/// A strongly typed key for publishing, subscribing, and caching values in `DataBoard`.
public struct DataKey<Value>: Hashable, Sendable {
    public let name: String

    public init(_ name: String) {
        self.name = name
    }

    public static func == (lhs: DataKey<Value>, rhs: DataKey<Value>) -> Bool {
        lhs.name == rhs.name
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
    }
}

/// Token representing an active `DataBoard` subscription.
/// Automatically unsubscribes when deallocated or when `cancel()` is called.
@MainActor
public final class DataSubscription: Hashable {
    private let id = UUID()
    private var onCancel: (@MainActor () -> Void)?

    init(onCancel: @escaping @MainActor () -> Void) {
        self.onCancel = onCancel
    }

    isolated deinit {
        cancel()
    }

    public func cancel() {
        let action = onCancel
        onCancel = nil
        action?()
    }

    public nonisolated static func == (lhs: DataSubscription, rhs: DataSubscription) -> Bool {
        lhs.id == rhs.id
    }

    public nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// Stores this subscription in `set` so its lifetime matches the owner's storage.
    public func store(in set: inout Set<DataSubscription>) {
        set.insert(self)
    }
}

/// A session-scoped, type-safe reactive key-value bus with optional value caching.
///
/// Enables decoupled communication between components and between components and the host
/// without exposing concrete `UIView` callbacks or relying on Objective-C runtime forwarding.
@MainActor
public final class DataBoard {
    private struct StorageKey: Hashable {
        let name: String
        let type: ObjectIdentifier
    }

    private struct Listener {
        let id: UUID
        let deliver: @MainActor (Any) -> Void
    }

    private var cachedValues: [StorageKey: Any] = [:]
    private var listeners: [StorageKey: [Listener]] = [:]

    public init() {}

    /// Publishes `value` to all active subscribers of `key`.
    /// Set `cache: true` to retain the latest value so late-mounted components can read it via `value(for:)`.
    public func send<Value>(_ value: Value, for key: DataKey<Value>, cache: Bool = false) {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        if cache {
            cachedValues[storageKey] = value
        }
        guard let active = listeners[storageKey], !active.isEmpty else { return }
        for listener in active {
            listener.deliver(value)
        }
    }

    /// Returns the last cached value for `key`, if any.
    public func value<Value>(for key: DataKey<Value>) -> Value? {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        return cachedValues[storageKey] as? Value
    }

    /// Removes any cached value stored for `key`.
    public func removeValue<Value>(for key: DataKey<Value>) {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        cachedValues.removeValue(forKey: storageKey)
    }

    /// Subscribes to values published under `key`.
    /// Set `replayCached: true` to immediately invoke `handler` if a cached value already exists.
    @discardableResult
    public func subscribe<Value>(
        to key: DataKey<Value>,
        replayCached: Bool = false,
        handler: @escaping @MainActor (Value) -> Void
    ) -> DataSubscription {
        let storageKey = StorageKey(name: key.name, type: ObjectIdentifier(Value.self))
        let listenerID = UUID()
        let listener = Listener(id: listenerID) { raw in
            if let typed = raw as? Value {
                handler(typed)
            }
        }
        listeners[storageKey, default: []].append(listener)

        if replayCached, let cached = cachedValues[storageKey] as? Value {
            handler(cached)
        }

        return DataSubscription { [weak self] in
            self?.removeListener(id: listenerID, for: storageKey)
        }
    }

    /// Clears all cached values and active subscribers.
    public func clear() {
        cachedValues.removeAll()
        listeners.removeAll()
    }

    private func removeListener(id: UUID, for key: StorageKey) {
        guard var list = listeners[key] else { return }
        list.removeAll { $0.id == id }
        if list.isEmpty {
            listeners.removeValue(forKey: key)
        } else {
            listeners[key] = list
        }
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
