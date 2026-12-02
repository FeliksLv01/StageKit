# StageKit

[![Swift](https://img.shields.io/badge/Swift-6.2%2B-orange.svg?style=flat-square)](https://swift.org)
[![Platform](https://img.shields.io/badge/Platform-iOS%2015%2B-blue.svg?style=flat-square)](https://developer.apple.com)
[![Docs](https://img.shields.io/badge/Docs-VitePress-purple.svg?style=flat-square)](https://felikslv01.github.io/StageKit/)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

**English** | [中文](README_CN.md) | [Documentation](https://felikslv01.github.io/StageKit/)

A macro-powered, high-performance **UIKit componentization & infinite-feed container framework** — built for live rooms, short-video feeds, voice rooms, and complex interactive screens.

---

## Why StageKit?

- **Pluggable `StageLayout` (Zero Layout Lock-In)**: `StageCanvas` mounts all active component views flat in z-order and delegates positioning to a swappable `StageLayout`. Choose **flat native `UILayoutGuide` + Auto Layout / SnapKit** (automatic multi-line text resizing, `keyboardLayoutGuide`, RTL, cross-component relative constraints) or **pure `CGRect` Frame / PinLayout / Yoga** in `layoutSubviews` — with zero `UIStackView` and zero wrapper views.
- **Business-Data-Driven & Hot-Swappable**: Layouts read `context.store` and subscribe to Combine publishers for high-frequency local signals (e.g. keyboard offset, clean-screen mode, server JSON specs). Swapping `canvas.layout` at runtime reuses all active component instances and `UIView`s.
- **Combine-Backed `Store` & Zero Global `State` Coupling**: Components are decoupled from any monolithic page state — subscribe only to the `StoreKey`s or `Service`s you care about via standard Combine `AnyCancellable`, plus zero-runtime-hack `context.component(conformingTo:)` lookups.
- **Lazy, Macro-Validated Scoped DI**: `@Injected` (lazy by default; non-optional for required, optional types for weak dependencies), service-to-service factory DI (`register { resolver in ... }`), and 4 scopes (`.unique`, `.shared`, `.cached`, `.runtime`).
- **Infinite-Feed Lifecycle & Resource Handoff**: Built-in `Visibility` (`.offScreen` / `.onScreen` / `.willCenter` / `.centered`) and TTL-guarded `HandoffPool` for seamless preview-to-fullscreen player transfers.

---

## Architecture

```mermaid
flowchart LR
    Session["SessionID + Store"] --> Stage["Stage\n(Registry & Active Selection)"]
    Stage --> Runtime["StageRuntime\n(Reuse · Scoped DI · Combine Store · Visibility)"]
    Runtime --> Canvas["StageCanvas / StageViewController\n(Flat UIView Subviews)"]
    Canvas --> Layout["StageLayout\n(Auto Layout / SnapKit / Pure Frame / Yoga)"]
```

| Responsibility | Type |
| :--- | :--- |
| Component lifecycle, self-declared activation & lazy views | `Component`, `@Component` |
| Component & service registration, optional z-order selector | `Stage`, `ComponentRegistry`, `@ComponentListBuilder` |
| Pluggable layout strategy & `UILayoutGuide` context | `StageLayout`, `StageLayoutContext`, `AnchorID` |
| Flat UIKit canvas & automatic VC lifecycle forwarding | `StageCanvas`, `StageViewController` |
| Combine-backed reactive KV store & TTL resource handoff | `Store`, `StoreKey`, `HandoffPool` |
| Scoped services, service-to-service DI & lazy injection | `Service`, `Services`, `@Injected` |
| Diffing, reuse, visibility & session orchestration | `StageRuntime`, `Visibility` |

---

## Requirements

| Requirement | Minimum Version |
| :--- | :--- |
| Swift | 6.2+ |
| iOS | 15.0+ |

---

## Installation

Add `StageKit` via Swift Package Manager in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/FeliksLv01/StageKit.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["StageKit"],
        swiftSettings: [.defaultIsolation(MainActor.self)]
    )
]
```

> **Note**: If your target does not enable `.defaultIsolation(MainActor.self)`, annotate your components and `Stage` types with `@MainActor`.

---

## Quick Start

```swift
import Combine
import StageKit
import UIKit

extension StoreKey where Value == String {
    static let roomTitle = StoreKey("room.title")
}

extension StoreKey where Value == Bool {
    static let isLinked = StoreKey("room.isLinked")
}

@Component
final class RoomTitleComponent {
    lazy var view = UILabel()
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        context.store.subscribe(to: .roomTitle, replayCached: true) { [weak self] title in
            self?.view.text = title
        }.store(in: &cancellables)
    }

    func unbind() { cancellables.removeAll() }
}

@Component
final class MicPanelComponent {
    lazy var view = UILabel()

    static func isActive(in store: Store) -> Bool {
        store[.isLinked] == true
    }
}

struct RoomStage: Stage {
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }
}

final class RoomFrameLayout: StageLayout {
    func layoutSubviews(in ctx: StageLayoutContext) {
        let safe = ctx.safeAreaInsets
        let width = ctx.canvas.bounds.width - safe.left - safe.right - 32
        ctx.view(for: RoomTitleComponent.self)?.frame = CGRect(x: safe.left + 16, y: safe.top + 16, width: width, height: 28)
        ctx.view(for: MicPanelComponent.self)?.frame = CGRect(x: safe.left + 16, y: safe.top + 52, width: width, height: 36)
    }
}

// Host with zero lifecycle boilerplate:
let runtime = try StageRuntime(RoomStage())
let viewController = StageViewController(runtime: runtime, layout: RoomFrameLayout())
try runtime.enter(session: "room-1") { store in
    store[.roomTitle] = "Evening Live"
    store[.isLinked] = true
}
```

- Prefer pure Frame / PinLayout / Yoga? Implement `layoutSubviews(in:)` on your `StageLayout` instead of `update(in:)`.
- `registerComponents(in:)` supports conditional registration (`if` / `#if DEBUG` / feature flags) and modular extensions on `ComponentRegistry`.

---

## Scoped Service Injection & Combine Store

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

| Scope | Lifetime & Sharing | Example |
| :--- | :--- | :--- |
| `.unique` | One instance per injected property per binding; stopped on `unbind`. | Preview countdown timer |
| `.shared` *(default)* | Shared within the active session while any mounted component declares it. | Gift event bus |
| `.cached` | Retained across updates until session switch or `runtime.close()`. | Room chat client |
| `.runtime` | Retained across session switches for the entire `StageRuntime` lifetime. | Media player pool / IM socket |

- `@Injected` is **lazy by default** — services are not instantiated during `init()` or `bind(_:)`, only on first property read.
- Declare an optional property (`@Injected(\.analytics) private var analytics: (any Analytics)?`) for feature-flagged services that resolve to `nil` when unregistered.
- **Coexisting with [Factory](https://github.com/hmlongco/Factory)**: Bridge app-level dependencies inside `autoRegister(in:)` (so component files only `import StageKit`), or qualify `@Factory.Injected` and `@StageKit.Injected` when importing both in the same file.
- Use `context.store.set(true, for: .liveShouldMute)` (cached state), `context.store.emit(event, for: .giftSent)` (transient event), `context.store.publisher(for:)` (Combine), and `context.component(conformingTo:)` for decoupled communication.

---

## LiveRoomDemo

<table>
  <tr>
    <th align="center">Live Preview (Countdown)</th>
    <th align="center">Preview → Fullscreen Handoff</th>
    <th align="center">Fullscreen Live Room</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/public/images/demo-preview.png" alt="Live Preview" width="240" /></td>
    <td align="center"><img src="docs/public/images/demo-flow.gif" alt="Preview to Fullscreen Transition" width="240" /></td>
    <td align="center"><img src="docs/public/images/demo-fullscreen.png" alt="Fullscreen Live Room" width="240" /></td>
  </tr>
</table>

Open [Demo/LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj), select the `LiveRoomDemo` scheme on an iOS Simulator, and tap **直播**:

- **Dual Pluggable Layouts (Frame & SnapKit)**: [RoomLayoutInfo.swift](Demo/Sources/LiveRoom/Layout/RoomLayoutInfo.swift) ships both `LiveRoomFrameLayout` (default, pure `CGRect` with zero canvas constraints) and `LiveRoomSnapKitLayout` (flat `UILayoutGuide` + SnapKit). Hot-swap between them at runtime from the overflow menu without recreating a single view.
- **Preview -> Fullscreen Handoff**: Seamless player and view reuse across controllers sharing one `StageRuntime`.
- **Business-Data-Driven Dynamic Layout**: Enable **DynamicLayout** in the overflow menu to decode a JSON layout spec that repositions the mic bar and dynamically inserts, moves, and resizes an overlay widget.

---

## Running Tests

```sh
swift test
```

## License

`StageKit` is released under the [MIT License](LICENSE).
