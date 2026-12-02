# Getting Started

Build your first decoupled UIKit stage in minutes.

## Requirements

| Requirement | Minimum Version |
| :--- | :--- |
| Swift | 6.2+ |
| iOS | 15.0+ |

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

::: tip MainActor Isolation
If your target does not enable `.defaultIsolation(MainActor.self)`, simply annotate your components and `Stage` types with `@MainActor`.
:::

## 1. Define Components

Annotate each UI unit with `@Component`. The macro generates `Component` conformance, a kebab-case `ComponentID` (e.g. `RoomTitleComponent` → `"room-title"`), and compiles `@Injected` metadata.

Expose the root view via `lazy var view = ...` — `StageRuntime` only accesses `view` on mount, keeping view creation lazy with zero `makeView()` boilerplate.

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

    lazy var view: UILabel = {
        let label = UILabel()
        label.text = "On Mic"
        return label
    }()

    static func isActive(for state: RoomState) -> Bool {
        state.isLinked
    }
}
```

When `isActive(for:)` returns `false`, `StageRuntime` never even instantiates the component.

## 2. Register Components in a Stage

`registerComponents(in:)` supports conditional registration (`if`, `#if DEBUG`, feature flags) and modular extensions on `ComponentRegistry` — it never bloats as your feature set grows.

```swift
struct RoomStage: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
        #if DEBUG
        registry.register(DebugOverlayComponent.self)
        #endif
    }
}
```

## 3. Attach a Layout & Host

```swift
let runtime = try StageRuntime(RoomStage())
let vc = StageViewController(runtime: runtime, layout: RoomFrameLayout())
try runtime.apply(RoomState(title: "Evening Live", isLinked: true), session: "room-1")
```

`StageViewController` automatically forwards `viewWillAppear`, `viewDidAppear`, `viewWillDisappear`, and `viewDidDisappear` to all mounted components.
