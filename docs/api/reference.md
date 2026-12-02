# Core API Reference

| Symbol | Role |
| :--- | :--- |
| `@Component(_:services:)` | Attached macro generating `Component` conformance, `ComponentID`, and `@Injected` metadata. |
| `Component` | Protocol defining `view`, `isActive(for:)`, `bind(_:)`, `update(_:)`, `unbind()`, mount/appearance/layout hooks, and `visibilityDidChange(_:)`. |
| `Stage` | Protocol defining `registerComponents(in:)`, `autoRegister(in:)`, and optional `components(for:)`. |
| `StageRuntime` | Reconciles active components, reuses instances/views across updates and sessions, manages scoped services, `dataBoard`, and `visibility`. |
| `StageCanvas` | Flat `UIView` host mounting active component views directly as subviews and delegating layout to `StageLayout`. |
| `StageViewController` | `UIViewController` hosting `StageCanvas` and automatically forwarding appearance lifecycle callbacks. |
| `StageLayout` | Pluggable layout protocol (`prepare`, `update`, `layoutSubviews`, `teardown`). |
| `StageLayoutContext` | Provides `canvas`, `state`, `componentIDs`, `dataBoard`, `safeAreaInsets`, typed `view(for:)`, and named `guide(for:)`. |
| `Context` | Passed to `Component.bind(_:)` with `session`, `state`, `dataBoard`, `service(_:)`, `component(conformingTo:)`, and `components(conformingTo:)`. |
| `@Injected` | Lazy-by-default property wrapper for required (`T`) and optional (`T?`) service injection. |
| `Service` / `Services` / `ServiceScope` | Scoped service registration (`.unique`, `.shared`, `.cached`, `.runtime`) and lifecycle hooks (`start(in:)`, `stop()`). |
| `DataBoard` / `DataKey` / `DataSubscription` | Session-scoped, type-safe reactive KV bus with optional value caching and RAII subscription cancellation. |
| `HandoffPool` | TTL-guarded resource handoff pool for preview-to-fullscreen transitions. |
| `Visibility` | Infinite-feed visibility state (`.offScreen`, `.onScreen`, `.willCenter`, `.centered`). |
