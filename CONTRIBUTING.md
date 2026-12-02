# Contributing to StageKit

Thank you for your interest in contributing to `StageKit`!

## Development Setup

- macOS with Xcode 27+ (Swift 6.4 toolchain)
- Run package tests:
  ```sh
  swift test
  ```
- Build the iOS Demo (`Demo/LiveRoomDemo.xcodeproj`):
  ```sh
  xcodebuild build \
    -project Demo/LiveRoomDemo.xcodeproj \
    -scheme LiveRoomDemo \
    -destination "generic/platform=iOS Simulator"
  ```

## Guidelines

1. **Keep the layout engine pure and O(N)**: `LayoutNode` and `LayoutEngine` must remain platform-independent (no `UIKit` imports) and measure each leaf at most once per layout pass.
2. **Add tests for every change**: Cover layout geometry in `LayoutEngineTests`, runtime/session behavior in `StageRuntimeTests`, service scoping in `ServiceScopeTests`, architecture features in `StageArchitectureTests`, and UIKit canvas behavior in `StageCanvasTests`.
3. **Commit messages**: Use Conventional Commits (e.g. `feat: ...`, `fix: ...`, `docs: ...`).
4. **Pull requests**: Keep PRs focused, explain the motivation clearly, and verify `swift test` passes before opening.
