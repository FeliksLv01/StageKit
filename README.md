# StageKit

[![Swift](https://img.shields.io/badge/Swift-6.4-orange.svg?style=flat-square)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-blue.svg?style=flat-square)](https://developer.apple.com)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

**English** | [中文](README_CN.md)

A macro-powered, high-performance **infinite-feed & multi-layer stage component container** for Swift and UIKit — built for live rooms, short-video feeds, voice rooms, and interactive media stages.

---

## Why StageKit?

- **O(N) Flat Pure-Frame Layout Engine (`LayoutEngine`)**: `VStack`, `HStack`, `ZStack`, and `Spacer` are pure value-type nodes. Zero `UIStackView`, zero global Auto Layout constraint solver — all component views live flat on `StageCanvas`.
- **Self-Declaring Components + Skeleton Anchors (`Anchor`)**: Your VC/definition only declares a semantic anchor skeleton (`stage`, `topBar`, `bottomBar`, `trailingOverlay`). Business components self-declare their anchor, order, visibility, and sizing via `layoutContribution(for:)`, while explicit layouts or server-driven JSON (`Codable` `LayoutNode`) override them seamlessly.
- **Type-Safe `DataBoard` & Protocol Messaging**: Reactive KV bus with optional value caching + zero-runtime-hack `context.component(conformingTo:)` / `components(conformingTo:)` for decoupled component communication.
- **Macro-Validated Scoped DI**: `@Injected` (non-optional for required, optional type for weak dependencies), service-to-service factory DI (`register { resolver in ... }`), and 4 scopes (`.unique`, `.shared`, `.cached`, `.runtime`).
- **Infinite-Feed Lifecycle & Resource Handoff**: Built-in `Visibility` (`.offScreen` / `.onScreen` / `.willCenter` / `.centered`) and TTL-guarded `HandoffPool` for seamless preview-to-fullscreen player transfers.

---

## Architecture

```mermaid
flowchart LR
    State["State + SessionID"] --> Skeleton["Stage.layout(for:)\n(Skeleton Anchors or JSON)"]
    Skeleton --> Resolve["Anchor Expansion\n(Self-Declaring Contributions)"]
    Resolve --> Runtime["StageRuntime\n(Reuse · Scoped DI · DataBoard · Visibility)"]
    Runtime --> Canvas["StageCanvas / StageViewController"]
    Canvas --> Engine["LayoutEngine\n(O(N) Measure -> Place)"]
    Engine --> Views["Flat UIView Subviews\n(Direct CGRect)"]
```

| Responsibility | Type |
| :--- | :--- |
| Component lifecycle, self-declared placement & lazy views | `Component`, `@Component`, `LayoutContribution` |
| Stage registration, service setup & skeleton/JSON layout | `Stage`, `ComponentRegistry` |
| Pure, serializable declarative layout tree & anchors | `LayoutNode`, `@LayoutBuilder`, `Anchor` |
| O(N) two-pass pure-frame layout solver | `LayoutEngine`, `ProposedSize` |
| Flat UIKit canvas & automatic VC lifecycle forwarding | `StageCanvas`, `StageViewController` |
| Type-safe reactive KV bus & TTL resource handoff | `DataBoard`, `DataKey`, `HandoffPool` |
| Scoped services, service-to-service DI & injection | `Service`, `Services`, `@Injected` |
| Diffing, reuse, visibility & session orchestration | `StageRuntime`, `Visibility` |

---

## Requirements

| Requirement | Minimum Version |
| :--- | :--- |
| Swift | 6.4 (Xcode 27+) |
| iOS | 17.0+ |
| macOS | 14.0+ |

---

## Installation

Add `StageKit` via Swift Package Manager in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/FeliksLv01/PageComponentKit.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["StageKit"],
        swiftSettings: [.defaultIsolation(MainActor.self)]
    )
]
```

> **Note**: If your target does not enable `.defaultIsolation(MainActor.self)`, annotate your components and stage definitions with `@MainActor`.

---

## Quick Start

```swift
import StageKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

extension AnchorID {
    static let content: AnchorID = "content"
}

@Component
final class RoomTitleComponent {
    private lazy var label = UILabel()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        LayoutContribution(in: .content, order: 0, node: node())
    }

    func update(_ state: RoomState) {
        label.text = state.title
    }

    func makeView() -> UILabel { label }
}

@Component
final class MicPanelComponent {
    typealias State = RoomState

    private lazy var label: UILabel = {
        let label = UILabel()
        label.text = "On Mic"
        return label
    }()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.isLinked else { return nil }
        return LayoutContribution(in: .content, order: 1, node: node())
    }

    func makeView() -> UILabel { label }
}

struct RoomStage: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }

    static func layout(for state: RoomState) -> LayoutNode {
        Anchor(.content, layout: .vStack(alignment: .leading, spacing: 8))
            .padding(16)
            .safeArea()
    }
}

// Host with zero lifecycle boilerplate:
let runtime = try StageRuntime(RoomStage())
let viewController = StageViewController(runtime: runtime)
try runtime.apply(RoomState(title: "Evening Live", isLinked: true), session: "room-1")
```

- `registerComponents(in:)` supports conditional registration (`if` / `#if DEBUG` / feature flags) and modular extensions on `ComponentRegistry`.
- When `layoutContribution(for:)` returns `nil`, the component is **not even instantiated**.
- Returning an explicit `LayoutNode` tree (local DSL or decoded from JSON) overrides anchor self-declarations automatically.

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
| `.cached` | Retained across layout changes until session switch or `runtime.close()`. | Room chat client |
| `.runtime` | Retained across session switches for the entire `StageRuntime` lifetime. | Media player pool / IM socket |

- `@Injected` is **lazy by default** — services are not instantiated during `init()` or `bind(_:)`, only on first property read.
- Declare an optional property (`@Injected(\.analytics) private var analytics: (any Analytics)?` or `@Injected private var analytics: (any Analytics)?`) for feature-flagged services that resolve to `nil` when unregistered.
- **Coexisting with [Factory](https://github.com/hmlongco/Factory)**: `Factory` manages app-wide singletons while `StageKit` manages session/component-scoped services. Bridge app-level dependencies inside `autoRegister(in:)` (so component files only `import StageKit`), or qualify `@Factory.Injected` and `@StageKit.Injected` when importing both in the same file (`@Component` ignores non-`StageKit` attributes).
- Use `context.dataBoard.send(true, for: .liveShouldMute, cache: true)` and `context.dataBoard.subscribe(to: .liveShouldMute)` for type-safe reactive messaging without coupling views to your view controller.
- Use `context.component(conformingTo: (any SomeProtocol).self)` for direct, type-safe component-to-component protocol lookups.

---

## LiveRoomDemo

Open [Demo/LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj), select the `LiveRoomDemo` scheme on an iOS Simulator, and tap **直播**:

- **Zero-Component Skeleton**: [LiveRoomDefinition.swift](Demo/Sources/LiveRoom/Layout/LiveRoomDefinition.swift) declares only semantic `Anchor`s; every component self-declares its placement.
- **Preview -> Fullscreen Handoff**: Seamless player and view reuse across controllers sharing one `StageRuntime`.
- **JSON Dynamic Layout**: Enable **DynamicLayout** in the overflow menu to decode a `LayoutNode` JSON tree that overrides the skeleton, repositions the mic bar, and resizes an overlay widget.

---

## Running Tests

```sh
swift test
```

## License

`StageKit` is released under the [MIT License](LICENSE).
