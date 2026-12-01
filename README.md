# PageComponentKit

[![Swift](https://img.shields.io/badge/Swift-6.4-orange.svg?style=flat-square)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-blue.svg?style=flat-square)](https://developer.apple.com)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

**English** | [中文](README_CN.md)

A macro-powered, high-performance page componentization framework for Swift and UIKit — featuring an **O(N) flat pure-frame declarative layout engine**, **ID-based component & view reuse across sessions**, and **protocol-driven scoped dependency injection**.

---

## Why PageComponentKit?

Complex mobile screens (like live-streaming rooms, feeds, or detail pages) constantly swap components across business states, modes, and sessions:
- **Zero `UIStackView` / Auto Layout bottleneck**: `PageVStack`, `PageHStack`, `PageZStack`, and `PageSpacer` are pure value-type layout nodes. `PageLayoutEngine` solves frames in a single O(N) two-pass (`measure` -> `place`) traversal and mounts all component views directly onto a **flat `PageCanvasView`** with zero intermediate wrapper views.
- **Declarative DSL + JSON in one model**: `PageLayoutNode` is `Codable` (including `.infinity` via `PageLength`). Local `@PageLayoutBuilder` code (`if` / `else` / `switch` / `for`), server-driven JSON layouts, and AI-generated layouts share the exact same data model.
- **Identity-based reuse**: Components are matched by `PageComponentID`, not structural tree position. Moving a component across branches or sessions preserves its instance and `UIView`.
- **Macro-validated scoped DI**: Declare dependencies with `@PageInjected` and let `@PageComponent` collect them at compile time so `PageRuntime` validates service completeness before applying any layout.

---

## Architecture

```mermaid
flowchart LR
    State["Page State + SessionID"] --> Def["PageDefinition.layout(for:)"]
    Def --> Tree["PageLayoutNode (DSL / JSON)"]
    Tree --> Runtime["PageRuntime\n(Diff · Reuse · Service Scopes)"]
    Runtime --> Canvas["PageCanvasView / PageHostingViewController"]
    Canvas --> Engine["PageLayoutEngine\n(O(N) Measure -> Place)"]
    Engine --> Views["Flat UIView Subviews\n(Direct CGRect Assignment)"]
```

| Responsibility | Type |
| :--- | :--- |
| Component lifecycle, state binding & lazy view creation | `PageComponent`, `@PageComponent` |
| Page component/service registration & layout declaration | `PageDefinition`, `PageComponentRegistry` |
| Pure, serializable declarative layout tree | `PageLayoutNode`, `@PageLayoutBuilder` |
| O(N) two-pass pure-frame layout solver | `PageLayoutEngine`, `PageProposedSize` |
| Flat UIKit canvas & automatic VC lifecycle forwarding | `PageCanvasView`, `PageHostingViewController` |
| Session-scoped shared capabilities & macro DI | `PageService`, `PageServices`, `@PageInjected` |
| Layout diffing, component reuse & session management | `PageRuntime` |

---

## Requirements

| Requirement | Minimum Version |
| :--- | :--- |
| Swift | 6.4 (Xcode 27+) |
| iOS | 17.0+ |
| macOS | 14.0+ |

---

## Installation

Add `PageComponentKit` via Swift Package Manager in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/your-org/SwiftPageArchitecture.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["PageComponentKit"],
        swiftSettings: [.defaultIsolation(MainActor.self)]
    )
]
```

> **Note**: If your target does not enable `.defaultIsolation(MainActor.self)`, annotate your components and page definitions with `@MainActor`.

---

## Quick Start

```swift
import PageComponentKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

@PageComponent
final class RoomTitleComponent {
    private lazy var label = UILabel()

    func update(_ state: RoomState) {
        label.text = state.title
    }

    func makeView() -> UILabel { label }
}

@PageComponent
final class MicPanelComponent {
    typealias State = RoomState

    private lazy var label: UILabel = {
        let label = UILabel()
        label.text = "On Mic"
        return label
    }()

    func makeView() -> UILabel { label }
}

struct RoomPage: PageDefinition {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }

    @PageLayoutBuilder
    static func layout(for state: RoomState) -> PageLayoutNode {
        PageVStack(alignment: .leading, spacing: 8) {
            RoomTitleComponent.node()
            if state.isLinked {
                MicPanelComponent.node()
            }
        }
        .padding(16)
        .safeArea()
    }
}

// Host with zero lifecycle boilerplate:
let runtime = try PageRuntime(RoomPage())
let viewController = PageHostingViewController(runtime: runtime)
try runtime.apply(RoomState(title: "Evening Live", isLinked: true), session: "room-1")
```

- `@PageComponent` infers a kebab-case ID by stripping a trailing `Component` suffix (`RoomTitleComponent.id == "room-title"`), or accepts an explicit ID such as `@PageComponent("room.title")`.
- `registerComponents(in:)` supports conditional registration (`if` / `#if DEBUG` / feature flags) and modular extensions on `PageComponentRegistry`, scaling cleanly from small pages to large feature teams.
- `PageHostingViewController` automatically forwards `viewWillAppear`, `viewDidAppear`, `viewWillDisappear`, and `viewDidDisappear` to mounted components.

---

## Flat Pure-Frame Layout Engine

`PageLayoutEngine` evaluates `PageLayoutNode` in two linear passes without `UIStackView` or global Auto Layout:

1. **Measure**: Top-down `PageProposedSize` -> bottom-up cached `MeasuredNode` tree. Every leaf component is measured **at most once** per layout pass.
   - Views can implement `PageSizeFitting` for custom O(1) measurement.
   - Views with internal Auto Layout constraints automatically fall back to local `systemLayoutSizeFitting` without participating in a global constraint graph.
   - Plain UIKit views (`UILabel`, `UIButton`, etc.) use `sizeThatFits`.
2. **Place**: Computes pixel-aligned `CGRect` frames and assigns `view.frame` directly on flat subviews of `PageCanvasView` in declaration z-order.

### Supported Primitives & Modifiers

- **Containers**: `PageVStack(alignment:spacing:)`, `PageHStack(alignment:spacing:)`, `PageZStack(alignment:)`, `PageSpacer(minLength:)`
- **Modifiers**: `.padding(...)`, `.frame(width:height:relativeWidth:relativeHeight:minWidth:maxWidth:minHeight:maxHeight:aspectRatio:alignment:)`, `.fill(alignment:)`, `.offset(x:y:)`, `.safeArea(_:)`, `.layoutPriority(_:)`
- **Control Flow**: `@PageLayoutBuilder` supports `if`, `if-else`, `switch`, and `for`. Empty branches are omitted without inserting extra spacing.
- **Dynamic JSON**: Encode and decode any `PageLayoutNode` tree directly with `JSONEncoder` / `JSONDecoder` (see [DynamicLayout.swift](Demo/Sources/LiveRoom/Layout/DynamicLayout.swift)).
- **External Containers (e.g. React Native)**: Call `canvas.registerExternalContainer(containerView, for: MyComponent.self)` to mount a component into an external placeholder view while preserving runtime reuse and lifecycle.

---

## Scoped Service Injection

Define a protocol, register an entry on `PageServices`, and inject it with `@PageInjected`:

```swift
@MainActor
protocol RoomGifting: AnyObject {
    func send(_ gift: RoomGift)
}

extension PageServices {
    var roomGifting: PageServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { RoomGiftService() }.scope(.shared)
    }
}

@PageComponent
final class GiftButtonComponent {
    typealias State = RoomState
    @PageInjected(\.roomGifting) private var gifts
    private lazy var button = UIButton()

    func makeView() -> UIButton { button }
}
```

| Scope | Lifetime & Sharing | Example |
| :--- | :--- | :--- |
| `.unique` | One instance per injected property per component binding; stopped on `unbind`. | Preview countdown timer |
| `.shared` *(default)* | Shared within the active session while at least one mounted component declares it. | Gift event bus |
| `.cached` | Retained across layout changes in the session until session switch or `runtime.close()`. | Media playback / IM client |

---

## Component & Session Lifecycle

- **In-session layout update**: Components still present in the new `PageLayoutNode` tree keep their instance and `UIView` and receive `update(_:)`; new components receive `bind(_:)` -> `willMount()` -> `didMount()`; removed components receive `willUnmount()` -> `didUnmount()` -> `unbind()`.
- **Session switch**: Components present in both sessions keep their instance and `UIView`. `PageRuntime` unbinds the old session, stops scoped services, and re-binds with the new session and services.
- **Teardown**: `try runtime.close()` unmounts views, unbinds all components, and stops all running services.

---

## LiveRoomDemo

Open [Demo/LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj), select the `LiveRoomDemo` scheme on an iOS Simulator, and tap the **直播** tab:

- **Preview -> Fullscreen Handoff**: Seamless player and component view reuse across two view controllers sharing one `PageRuntime`.
- **Vertical Room Paging**: Three room types (`video`, `voice`, `party`) with conditional layouts, distinct toolbars, and reused stage/player resources.
- **JSON Dynamic Layout**: Enable **DynamicLayout** in the overflow menu to decode a live `PageLayoutNode` JSON tree that repositions the mic bar and dynamically inserts, moves, and resizes an overlay widget.

---

## Running Tests

```sh
swift test
```

## License

`PageComponentKit` is released under the [MIT License](LICENSE).
