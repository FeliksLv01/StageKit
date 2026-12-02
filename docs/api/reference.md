# Core API Reference

| Symbol | Role |
| :--- | :--- |
| `@Component(_:services:)` | Attached macro generating `Component` conformance, `ComponentID`, and binding metadata for `@Injected` and `@StoreState`. |
| `Component` | Protocol defining `view`, `isActive(in:)`, `bind(_:)`, `unbind()`, mount/appearance/layout hooks, and `visibilityDidChange(_:)`. |
| `Stage` | Protocol defining `registerComponents(in:)`, `autoRegister(in:)`, and optional `components(in:)`. |
| `StageRuntime` | Reconciles active components (`enter`, `reload`, `close`), reuses instances/views across sessions, manages scoped services, `store`, and `visibility`. |
| `StageCanvas` | Flat `UIView` host mounting active component views directly as subviews and delegating layout to `StageLayout`. |
| `StageViewController` | `UIViewController` hosting `StageCanvas` and automatically forwarding appearance lifecycle callbacks. |
| `StageLayout` | Non-generic pluggable layout protocol (`prepare`, `update`, `layoutSubviews`, `teardown`). |
| `StageLayoutContext` | Provides `canvas`, `componentIDs`, `store`, `safeAreaInsets`, typed `view(for:)`, and named `guide(for:)`. |
| `Context` | Passed to `Component.bind(_:)` with `session`, `store`, `service(_:)`, `component(conformingTo:)`, and `components(conformingTo:)`. |
| `@Injected` | Lazy-by-default property wrapper for required (`T`) and optional (`T?`) service injection. |
| `Service` / `Services` / `ServiceScope` | Scoped service registration (`.unique`, `.shared`, `.cached`, `.runtime`) and lifecycle hooks (`start(in:)`, `stop()`). |
| `StageState` | A domain class with a no-argument initializer. Publish property changes with `@Published`. |
| `@StoreState` | In a bound component, `T: StageState` resolves on first access. An optional object (`T?`) resolves only if present and returns `nil` when unbound. |
| `Store` | Expose typed accessors with `extension Store { var room: RoomState { state() } }` for layouts and session preparation. Manage custom instances with `set(_:)`, `existing(_:)`, and `remove(_:)`. Release all slices with `clear()`. |
| `Store` events | `emit(_:)`, `publisher(for:)`, and `subscribe(to:handler:)` deliver transient events by type. Event subscriptions survive session switches. |
| `HandoffPool` | TTL-guarded resource handoff pool for preview-to-fullscreen transitions. |
| `Visibility` | Infinite-feed visibility state (`.offScreen`, `.onScreen`, `.willCenter`, `.centered`). |
