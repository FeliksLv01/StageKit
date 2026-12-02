# Changelog

All notable changes to `StageKit` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Renamed to `StageKit`**: Unified package, macros, and API naming (`@Component`, `@Injected`, `StageRuntime`, `StageCanvas`, `StageViewController`, `LayoutNode`, `LayoutEngine`).
- **O(N) Flat Pure-Frame Layout Engine (`LayoutEngine`)**: Two-pass (`measure` -> `place`) declarative layout solver with zero `UIStackView` or global Auto Layout overhead.
- **Anchor Skeleton & Self-Declaring Components**: `Anchor` + `LayoutContribution` decouple view controllers and layout skeletons from concrete business components, while explicit layouts or `Codable` JSON trees override them seamlessly.
- **Type-Safe `DataBoard` & Protocol Messaging**: Session-scoped reactive KV bus with optional value caching and `context.component(conformingTo:)` / `components(conformingTo:)`.
- **Upgraded Service DI**: Added `.runtime` cross-session scope, service-to-service factory DI (`register { resolver in ... }`), and optional-type `@Injected` support.
- **Infinite-Feed Visibility & Resource Handoff**: Added `Visibility` (`.offScreen`, `.onScreen`, `.willCenter`, `.centered`) and TTL-guarded `HandoffPool`.
- **Open-Source Infrastructure**: Added MIT `LICENSE`, `CONTRIBUTING.md`, DocC comments, and bilingual `README.md` / `README_CN.md`.
