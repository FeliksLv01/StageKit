# Changelog

All notable changes to `PageComponentKit` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Flat Pure-Frame Layout Engine (`PageLayoutEngine`)**: O(N) two-pass (`measure` -> `place`) declarative layout solver with zero `UIStackView` or global Auto Layout constraint overhead.
- **Declarative & Serializable Layout Tree (`PageLayoutNode`)**: SwiftUI-inspired DSL (`PageVStack`, `PageHStack`, `PageZStack`, `PageSpacer`, `.padding`, `.frame`, `.fill`, `.offset`, `.safeArea`, `.layoutPriority`) with full `Codable` JSON support (including `.infinity` via `PageLength`).
- **Flat UIKit Canvas & Automatic Lifecycle Host**: `PageCanvasView` mounts all component views directly as flat subviews, and `PageHostingViewController` automatically forwards `UIViewController` appearance callbacks.
- **External Container Escape Hatch**: `registerExternalContainer(_:for:)` allows mounting selected components into React Native or external placeholder views while keeping full lifecycle management.
- **Open-Source Infrastructure**: Added MIT `LICENSE`, GitHub Actions CI workflow, `CONTRIBUTING.md`, DocC comments, and bilingual `README.md` / `README_CN.md`.

### Changed
- Removed `@PageManifest`, `PagePlacement`, `PageSlot`, `PagePassThroughView`, `PagePassThroughStackView`, and `PageDefinition.Region` in favor of `registerComponents(in:)` and `PageLayoutNode`.
- `PageConfigurationError` now conforms to `LocalizedError` and `CustomStringConvertible`.
- Migrated `LiveRoomDemo` to `PageCanvasView` and real JSON-serialized `PageLayoutNode` dynamic layouts.
