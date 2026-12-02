# Changelog

All notable changes to `StageKit` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- `@Component` binds `@StoreState` properties to each session alongside `@Injected` services. Optional state properties resolve existing instances.
- **Renamed to `StageKit`**: Unified package, macros, and unprefixed Swift API (`@Component`, `@Injected`, `StageRuntime`, `StageCanvas`, `StageViewController`, `StageLayout`).
- **Pluggable `StageLayout` Architecture**: Flat `StageCanvas` hosting with `StageLayout` + `StageLayoutContext` (`UILayoutGuide` anchors, and `store`), supporting flat Auto Layout / SnapKit, pure `CGRect` Frame / PinLayout / Yoga, and runtime hot-swapping without recreating views.
- **VitePress Documentation & GitHub Pages Workflow**: Added bilingual (`en` / `zh`) VitePress documentation site in `docs/` with fast Ubuntu `.github/workflows/docs.yml` deployment.
- **Combine-Backed `Store` & Zero Global `State`**: Replaced `DataBoard` with a session-scoped `Store` of typed `StageState` slices with Combine `@Published` properties and type-keyed transient events and removed the monolithic `State` generic from `Stage`, `Component`, `Context`, and `StageLayout`.
- Removed the `Store` subscript. Expose domain accessors such as `extension Store { var chat: ChatState { state() } }` for layouts, activation predicates, and session preparation.
- Session switches run `prepare` once and install the prepared slices after component and service validation succeeds. Event subscriptions survive the switch.
- **Upgraded Service DI**: Added `.runtime` cross-session scope, service-to-service factory DI (`register { resolver in ... }`), and optional-type `@Injected` support.
- **Infinite-Feed Visibility & Resource Handoff**: Added `Visibility` (`.offScreen`, `.onScreen`, `.willCenter`, `.centered`) and TTL-guarded `HandoffPool`.
- **Open-Source Infrastructure**: Added MIT `LICENSE`, `CONTRIBUTING.md`, DocC comments, and bilingual `README.md` / `README_CN.md`.
