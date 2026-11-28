# AGENTS.md (Projects)

Tuist-managed targets that complement the SPM package: two demo apps (`NodeApp`, `KernelApp`) and their test bundles (`NodeAppTests`, `KernelAppTests`). The package test targets (`BitcoinTests`, `BitcoinKernelTests`) live under `Tests/` and run with `swift test`, not through this workspace.

User-facing usage instructions live in [`README.md`](README.md). Detailed operational rationale lives in [`Development/Guides/demo-apps.md`](../Development/Guides/demo-apps.md). This file is the concise always-on delta for agents editing the Tuist project.

## Commands

- Generate workspace: `swift package --disable-sandbox tuist generate -p Projects/ --no-open`
- Build an app locally: `swift package --disable-sandbox tuist build <NodeApp|KernelApp> -p Projects/ --platform <macos|ios>`
- Test an app locally: `swift package --disable-sandbox tuist test <NodeApp|KernelApp> -p Projects/ --platform <macos|ios>`
- Test everything locally on macOS: `swift package --disable-sandbox tuist test Bitcoin-Workspace -p Projects/ --platform macos`
- CI-equivalent generation and `xcodebuild` recipe: follow [`Development/Guides/demo-apps.md` § “What CI runs”](../Development/Guides/demo-apps.md#what-ci-runs); the exact environment variable and derived-data paths matter

If `tuist test` reports an empty test action, regenerate the workspace from the repository root and then use the CI `xcodebuild` path in the demo app guide.

## Critical rules

- **Workspace generation**: `Projects/Bitcoin.xcworkspace` and the generated project files are outputs of `tuist generate`, not source of truth. Edit `Project.swift`, `Tuist.swift`, resources, or xcconfigs; regenerate the workspace when those inputs change.
- **Source membership**: `Sources/<Target>`, `Sources/Shared`, and `Sources/SharedTests` are Xcode-synchronized `buildableFolders`. Creating or moving an ordinary source file in the correct folder is enough; do not edit the generated project or rerun generation just for source membership.
- **Resources are different**: resource lists still use explicit paths or globs because a synchronized `Resources/` folder would also bundle adjacent xcconfigs and entitlements. Read the demo app guide before changing resource packaging.
- **Shared test imports**: files in `Sources/SharedTests/` that `@testable import` an app module must use the per-bundle compiler flags `NODEAPP_TESTS` and `KERNELAPP_TESTS`, never `canImport`, to choose the module. Foundation-only helpers such as `VolatileDefaults.swift` import no app module and need no flag.
- **Test settings isolation**: tests must never write `UserDefaults.standard`. Use `makeVolatileDefaults()` from `Sources/SharedTests/VolatileDefaults.swift` and forward its `fileID`/`function`/`distinguisher` parameters.
- **Tor dependency**: keep the `swift-tor` requirement in `Project.swift` at `.exact(...)`; do not relax it without an explicit ask.
- **String catalog**: `Resources/NodeApp/Localizable.xcstrings` is Xcode-owned. Use Xcode's string-catalog editing support when available, commit the fully populated file, and never reformat it with a generic JSON formatter.
- **Privacy manifests**: if a vendor sync changes required-reason API use, update both app manifests and both package-product manifests together.
- **Project-structure edits**: read [`Development/Guides/demo-apps.md`](../Development/Guides/demo-apps.md) before changing target structure, dependency pins, resource packaging, entitlements, test infrastructure, or Tor behavior.

## Validation

Use the narrowest useful validation first:

- Workspace generation: `swift package --disable-sandbox tuist generate -p Projects/ --no-open`
- Changed app: `swift package --disable-sandbox tuist test <NodeApp|KernelApp> -p Projects/ --platform <macos|ios>`
- Cross-app or shared-test changes: `swift package --disable-sandbox tuist test Bitcoin-Workspace -p Projects/ --platform macos`
- CI-shaped validation: use the exact `build-for-testing` and `test-without-building` recipe in [`Development/Guides/demo-apps.md` § “What CI runs”](../Development/Guides/demo-apps.md#what-ci-runs)

`TorIntegrationTests` is network-gated and intentionally disabled in CI. Run it only manually with the command in [`Development/Guides/demo-apps.md` § “Manual Tor integration testing”](../Development/Guides/demo-apps.md#manual-tor-integration-testing).

## Platforms

- **Toolchain: Xcode 27+** for the demo apps; the SPM package's toolchain requirement is unchanged
- **macOS 15+** — primary, built and tested in CI
- **iOS 18+** — both apps build and test on the iOS Simulator in CI
- **visionOS 2+ / tvOS 18+** — staged as commented CI matrix rows; tvOS carries `KernelApp` only because `Bitcoin` uses `execvp()`

## Boundaries

- **Never**: introduce intermediate static-framework wrappers around SPM products; relax the `swift-tor` pin from `.exact(...)` to `.upToNextMajor(...)` or `.branch(...)`; enable `TorIntegrationTests` in CI; commit Xcode-generated `xcuserdata` or per-developer scheme overrides.
- **Ask first**: add a new demo app target; bump platform deployment targets; add a third-party Tuist plugin.

## Maintenance

- Update `README.md` for user-facing workflow changes, this file for concise agent rules, and `Development/Guides/demo-apps.md` for detailed rationale together.
- When a new demo app target is added to `Project.swift`, also add it to `README.md`'s demo-app table and to `tuist-apps.yml`'s matrix.
- When CI platform coverage for the apps changes, update `tuist-apps.yml`'s matrix, the Platforms section above, and the detailed platform notes together.
- When a new SPM product is added to the root `Package.swift`, decide whether either demo app should consume it.
