# Changelog

All notable changes to `StageKit` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Renamed to `StageKit`**: Unified package, macros, and unprefixed Swift API (`@Component`, `@Injected`, `StageRuntime`, `StageCanvas`, `StageViewController`, `StageLayout`).
- **Pluggable `StageLayout` Architecture**: Flat `StageCanvas` hosting with `StageLayout` + `StageLayoutContext` (`UILayoutGuide` anchors, `state`, and `dataBoard`), supporting flat Auto Layout / SnapKit, pure `CGRect` Frame / PinLayout / Yoga, and runtime hot-swapping without recreating views.
- **VitePress Documentation & GitHub Pages Workflow**: Added bilingual (`en` / `zh`) VitePress documentation site in `docs/` with fast Ubuntu `.github/workflows/docs.yml` deployment.
- **Combine-Backed `Store` & Zero Global `State`**: Replaced `DataBoard` with Combine-powered `Store` (`set`, `emit`, subscript, `publisher(for:)`, `subscribe(to:)`) and removed the monolithic `State` generic from `Stage`, `Component`, `Context`, and `StageLayout`.
- **Upgraded Service DI**: Added `.runtime` cross-session scope, service-to-service factory DI (`register { resolver in ... }`), and optional-type `@Injected` support.
- **Infinite-Feed Visibility & Resource Handoff**: Added `Visibility` (`.offScreen`, `.onScreen`, `.willCenter`, `.centered`) and TTL-guarded `HandoffPool`.
- **Open-Source Infrastructure**: Added MIT `LICENSE`, `CONTRIBUTING.md`, DocC comments, and bilingual `README.md` / `README_CN.md`.
