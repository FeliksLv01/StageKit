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
- **Business-Data-Driven & Hot-Swappable**: Layouts read `context.state` on every `apply` and can subscribe to `context.dataBoard` for high-frequency local signals (e.g. keyboard offset, clean-screen mode, server JSON specs). Swapping `canvas.layout` at runtime reuses all active component instances and `UIView`s.
- **Type-Safe `DataBoard` & Protocol Messaging**: Reactive KV bus with optional value caching + zero-runtime-hack `context.component(conformingTo:)` / `components(conformingTo:)` for decoupled component communication.
- **Lazy, Macro-Validated Scoped DI**: `@Injected` (lazy by default; non-optional for required, optional types for weak dependencies), service-to-service factory DI (`register { resolver in ... }`), and 4 scopes (`.unique`, `.shared`, `.cached`, `.runtime`).
- **Infinite-Feed Lifecycle & Resource Handoff**: Built-in `Visibility` (`.offScreen` / `.onScreen` / `.willCenter` / `.centered`) and TTL-guarded `HandoffPool` for seamless preview-to-fullscreen player transfers.

---

## Architecture

```mermaid
flowchart LR
    State["State + SessionID"] --> Stage["Stage\n(Registry & Active Selection)"]
    Stage --> Runtime["StageRuntime\n(Reuse · Scoped DI · DataBoard · Visibility)"]
    Runtime --> Canvas["StageCanvas / StageViewController\n(Flat UIView Subviews)"]
    Canvas --> Layout["StageLayout\n(Auto Layout / SnapKit / Pure Frame / Yoga)"]
```

| Responsibility | Type |
| :--- | :--- |
| Component lifecycle, self-declared activation & lazy views | `Component`, `@Component` |
| Component & service registration, optional z-order selector | `Stage`, `ComponentRegistry`, `@ComponentListBuilder` |
| Pluggable layout strategy & `UILayoutGuide` context | `StageLayout`, `StageLayoutContext`, `AnchorID` |
| Flat UIKit canvas & automatic VC lifecycle forwarding | `StageCanvas`, `StageViewController` |
| Type-safe reactive KV bus & TTL resource handoff | `DataBoard`, `DataKey`, `DataSubscription`, `HandoffPool` |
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
import StageKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

@Component
final class RoomTitleComponent {
    lazy var view = UILabel()

    func update(_ state: RoomState) {
        view.text = state.title
    }
}

@Component
final class MicPanelComponent {
    typealias State = RoomState
    lazy var view = UILabel()

    static func isActive(for state: RoomState) -> Bool {
        state.isLinked
    }
}

struct RoomStage: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }
}

final class RoomLayout: StageLayout {
    private var rules: [NSLayoutConstraint] = []

    func update(in ctx: StageLayoutContext<RoomState>) {
        NSLayoutConstraint.deactivate(rules)
        rules.removeAll()
        let safe = ctx.canvas.safeAreaLayoutGuide
        if let title = ctx.view(for: RoomTitleComponent.self) {
            title.translatesAutoresizingMaskIntoConstraints = false
            rules += [
                title.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
                title.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
                title.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            ]
        }
        if let mic = ctx.view(for: MicPanelComponent.self), let title = ctx.view(for: RoomTitleComponent.self) {
            mic.translatesAutoresizingMaskIntoConstraints = false
            rules += [
                mic.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
                mic.leadingAnchor.constraint(equalTo: title.leadingAnchor),
                mic.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            ]
        }
        NSLayoutConstraint.activate(rules)
    }

    func teardown(in ctx: StageLayoutContext<RoomState>) {
        NSLayoutConstraint.deactivate(rules)
        rules.removeAll()
    }
}

// Host with zero lifecycle boilerplate:
let runtime = try StageRuntime(RoomStage())
let viewController = StageViewController(runtime: runtime, layout: RoomLayout())
try runtime.apply(RoomState(title: "Evening Live", isLinked: true), session: "room-1")
```

- Prefer pure Frame / PinLayout / Yoga? Implement `layoutSubviews(in:)` on your `StageLayout` instead of `update(in:)`.
- `registerComponents(in:)` supports conditional registration (`if` / `#if DEBUG` / feature flags) and modular extensions on `ComponentRegistry`.

---

## Scoped Service Injection & DataBoard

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
- Use `context.dataBoard.send(true, for: .liveShouldMute, cache: true)` and `context.component(conformingTo:)` for decoupled communication.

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
