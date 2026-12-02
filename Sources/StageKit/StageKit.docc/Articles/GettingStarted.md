# Getting Started with StageKit

Build your first decoupled UIKit stage in minutes.

## Installation

Add `StageKit` to your `Package.swift`:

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

`StageKit` supports **iOS 15.0+** and Swift 6.4 (Xcode 27+). If your target does not enable `.defaultIsolation(MainActor.self)`, annotate your components and `Stage` types with `@MainActor`.

## 1. Define Components

Annotate each UI unit with `@Component`. The macro generates ``Component`` conformance, a kebab-case ``ComponentID`` (e.g. `RoomTitleComponent` -> `"room-title"`), and compiles ``Injected`` metadata.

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

> Tip: When `isActive(for:)` returns `false`, `StageRuntime` skips instantiating the component entirely.

## 2. Register Components in a Stage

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

## 3. Attach a Pluggable Layout & Host

```swift
let runtime = try StageRuntime(RoomStage())
let viewController = StageViewController(runtime: runtime, layout: RoomAutoLayout())
try runtime.apply(RoomState(title: "Evening Live", isLinked: true), session: "room-1")
```

``StageViewController`` automatically forwards `viewWillAppear`, `viewDidAppear`, `viewWillDisappear`, and `viewDidDisappear` to mounted components.
