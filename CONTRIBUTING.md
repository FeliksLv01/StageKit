# Contributing to PageComponentKit

Thank you for your interest in contributing to `PageComponentKit`!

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

1. **Keep the layout engine pure and O(N)**: `PageLayoutNode` and `PageLayoutEngine` must remain platform-independent (no `UIKit` imports) and measure each leaf at most once per layout pass.
2. **Add tests for every change**: Cover layout geometry in `PageLayoutEngineTests`, runtime/session behavior in `PageRuntimeTests`, service scoping in `PageServiceScopeTests`, and UIKit canvas behavior in `PageLayoutHostTests`.
3. **Commit messages**: Use Conventional Commits (e.g. `feat(layout): ...`, `fix(runtime): ...`, `docs(readme): ...`).
4. **Pull requests**: Keep PRs focused, explain the motivation clearly, and verify `swift test` passes before opening.
