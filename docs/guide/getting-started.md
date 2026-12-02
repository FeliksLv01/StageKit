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
    lazy var view: UILabel = {
        let label = UILabel()
        label.text = "On Mic"
        return label
    }()

    static func isActive(in store: Store) -> Bool {
        store[.isLinked] == true
    }
}
```

When `isActive(in:)` returns `false`, `StageRuntime` never even instantiates the component.

## 2. Register Components in a Stage

`registerComponents(in:)` supports conditional registration (`if`, `#if DEBUG`, feature flags) and modular extensions on `ComponentRegistry` — it never bloats as your feature set grows.

```swift
struct RoomStage: Stage {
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
try runtime.enter(session: "room-1") { store in
    store[.roomTitle] = "Evening Live"
    store[.isLinked] = true
}
```

`StageViewController` automatically forwards `viewWillAppear`, `viewDidAppear`, `viewWillDisappear`, and `viewDidDisappear` to all mounted components.
