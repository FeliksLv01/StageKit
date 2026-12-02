# Scoped Dependency Injection

Share session-bound services cleanly across components with compile-time validation and lazy instantiation.

## Registering Services

Define a protocol, declare a key path on ``Services``, and register a factory in `Stage.autoRegister(in:)`:

```swift
@MainActor
protocol RoomGifting: AnyObject {
    func send(_ gift: RoomGift)
}

extension Services {
    var roomGifting: ServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { resolver in
            RoomGiftService(messages: resolver.service(\.roomMessages))
        }.scope(.shared)
    }
}
```

Factory closures can optionally accept a ``ServiceResolver`` to inject peer services from the same runtime/session.

## Lazy & Optional `@Injected`

`@Injected` is **lazy by default** — services are never instantiated during component `init()` or `bind(_:)`, only on first property access:

```swift
@Component
final class GiftButtonComponent {
    typealias State = RoomState

    // Required dependency: validated before runtime.apply(_:session:)
    @Injected(\.roomGifting) private var gifts

    // Optional dependency: resolves to nil when unregistered
    @Injected(\.analytics) private var analytics: (any Analytics)?
    @Injected private var logger: (any Logger)?

    lazy var view = UIButton()
}
```

## Service Scopes

| Scope | Sharing & Teardown | Typical Use Case |
| :--- | :--- | :--- |
| ``ServiceScope/unique`` | One instance per injected property per binding; stopped on `unbind()`. | Preview countdown timer |
| ``ServiceScope/shared`` *(default)* | Shared within the active session while any mounted component declares it. | Gift event bus |
| ``ServiceScope/cached`` | Shared within the active session until session switch or `runtime.close()`. | Room chat client |
| ``ServiceScope/runtime`` | Shared across session switches for the entire ``StageRuntime`` lifetime. | Media player pool / IM socket |

## Coexisting with Factory

`Factory` excels at app-wide singletons (networking, auth, databases), while `StageKit.Services` manages session- and component-scoped lifecycles.

- **Recommended**: Bridge app-level dependencies inside `autoRegister(in:)` so component files only `import StageKit`.
- **Same-file coexistence**: Qualify `@Factory.Injected` and `@StageKit.Injected` explicitly. The `@Component` macro strictly matches `Injected` and `StageKit.Injected`, ignoring attributes from other modules.
