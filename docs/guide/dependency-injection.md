# Scoped Dependency Injection

`StageKit` provides protocol-driven, macro-validated dependency injection tailored to session and component lifecycles.

## Registering Services

Define a protocol, expose a key path on `Services`, and register a factory in `Stage.autoRegister(in:)`:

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

Factory closures can accept a `ServiceResolver` to inject peer services from the same runtime or session.

## Lazy & Optional `@Injected`

`@Injected` is **lazy by default** — services are never created during `init()` or `bind(_:)`, only when the property is first accessed:

```swift
@Component
final class GiftButtonComponent {
    typealias State = RoomState

    // Required: validated before runtime.apply(_:session:)
    @Injected(\.roomGifting) private var gifts

    // Optional: resolves cleanly to nil when unregistered
    @Injected(\.analytics) private var analytics: (any Analytics)?
    @Injected private var logger: (any Logger)?

    lazy var view = UIButton()
}
```

## Service Scopes

| Scope | Sharing & Teardown | Typical Use Case |
| :--- | :--- | :--- |
| `.unique` | One instance per injected property per component binding; stopped on `unbind()`. | Preview countdown timer |
| `.shared` *(default)* | Shared within the active session while any mounted component declares it. | Gift event bus |
| `.cached` | Retained across updates until session switch or `runtime.close()`. | Room chat client |
| `.runtime` | Retained across session switches for the entire `StageRuntime` lifetime. | Media player pool / IM socket |

## Coexisting with Factory

`Factory` excels at app-wide singletons (networking, auth, databases), while `StageKit.Services` manages session- and component-scoped services.

- **Recommended**: Bridge app-level dependencies inside `autoRegister(in:)` so component files only `import StageKit`:
  ```swift
  func autoRegister(in services: Services) {
      services.roomGifting.register {
          RoomGiftService(api: Container.shared.apiClient())
      }.scope(.shared)
  }
  ```
- **Same-file coexistence**: Qualify `@Factory.Injected` and `@StageKit.Injected`. The `@Component` macro strictly matches `Injected` and `StageKit.Injected`, ignoring attributes from other modules.
