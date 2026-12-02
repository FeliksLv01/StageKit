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

1. **Keep `StageCanvas` flat and layout-agnostic**: Never hardcode `UIStackView` or proprietary layout engines into core `StageKit`; keep positioning inside pluggable `StageLayout` implementations.
2. **Add tests for every change**: Cover runtime/session behavior in `StageRuntimeTests`, service scoping in `ServiceScopeTests`, architecture features in `StageArchitectureTests`, and UIKit canvas/layout behavior in `StageCanvasTests`.
3. **Commit messages**: Use Conventional Commits (e.g. `feat: ...`, `fix: ...`, `docs: ...`).
4. **Pull requests**: Keep PRs focused, explain the motivation clearly, and verify `swift test` passes before opening.
