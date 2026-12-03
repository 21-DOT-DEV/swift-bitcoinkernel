# AGENTS.md (.github)

This directory contains GitHub configuration and CI workflows. Detailed operational rationale lives in [`Development/Guides/ci.md`](../Development/Guides/ci.md). Read that guide before changing workflow authentication, retry behavior, platform coverage, composite actions, or validation commands.

## Non-negotiable boundaries

- Do not broaden GitHub Actions `permissions` without a clear justification.
- Do not print or log secrets or tokens.
- Do not add new third-party actions without asking.
- Do not weaken the authorization-header pairing rules or retry gates to make a workflow pass.

## Critical workflow rules

- **Least privilege**: set `permissions: {}` at the workflow level and grant the minimum each job needs at the job level. `actions/checkout` normally needs `contents: read`.
- **Authentication pairing**: any job that resolves Swift packages on the runner runs `./.github/actions/github-git-auth` immediately after `actions/checkout`, with `persist-credentials: false` on every checkout in that job. The exceptions and the `docc-release.yml` self-repository variant are in [`Development/Guides/ci.md` § “`github-git-auth` pairing rules”](../Development/Guides/ci.md#github-git-auth-pairing-rules).
- **Package-resolution flags**: every `xcodebuild` invocation in an auth-using job carries `-scmProvider system -disablePackageRepositoryCache`; every `swift`-family step that resolves packages carries `--disable-dependency-cache`.
- **Fetch retries**: fetch-only steps use `./.github/actions/retry-on-fetch-flake`; never write an ad-hoc retry loop. New retry signatures require matching self-test rows.
- **Timeouts**: every job declares `timeout-minutes`, with the dominant duration leg named in a comment. Package-resolution steps carry their own bounds.
- **Workflow scripting**: use `env:` blocks for context values rather than inline `${{ }}` interpolation in `run:` scripts. Prefer temporary files over fragile shell capture for multiline or UTF-8 output.
- **Failure artifacts**: `tuist-apps.yml` uploads `.xcresult` records with `if: (failure() || cancelled())`, one record per retry attempt and one artifact name per matrix row.
- **Intermittent failures**: use `flake-hunt.yml` before theorizing; do not use `-retry-tests-on-failure` for flake investigation.

## Workflow inventory

| Workflow | Purpose |
|----------|---------|
| `apple-builds.yml` | Package build, test, cross-compile, and DocC validation on Apple platforms |
| `tuist-apps.yml` | Build and test the Tuist demo apps on macOS and the iOS Simulator |
| `docker-builds.yml` | Linux build and test through `docker build .` |
| `docc-release.yml` | Build DocC archives and upload release assets |
| `flake-hunt.yml` | Manually repeat one demo-app test bundle to investigate intermittent failures |
| `development-docs.yml` | Validate planning-document frontmatter, generated indexes, and Vale structure |
| `actions-selftest.yml` | Self-test local composite actions, including authentication and retry behavior |
| `vendir-check.yml` | Reproduce the vendored Bitcoin Core files at the locked upstream commit and require no difference |
| `workflow-lint.yml` | Lint workflows and composite actions, including the mechanical authorization rules |

## Platform coverage

- **Package**: macOS build and test; iOS and visionOS build-only cross-compiles; tvOS build-only cross-compile of `BitcoinKernel` only; Linux through Docker. watchOS is blocked by POSIX prohibitions and is not in the matrix.
- **Demo apps**: macOS and iOS Simulator build plus test. visionOS and tvOS rows are staged but commented out. The demo apps require Xcode 27 to build; the package workflows' older runner usage is unaffected because SPM consumers never see `Projects/`.

## Validation

Use the validation commands in [`Development/Guides/ci.md` § “Validation commands”](../Development/Guides/ci.md#validation-commands).

When changing CI itself, also inspect the relevant `workflow-lint.yml` and `actions-selftest.yml` jobs rather than assuming a green package build covers workflow behavior.

## Maintenance

- Update the concise inventory above and the detailed guide together when a workflow's trigger, purpose, permissions, or platform coverage changes.
- Keep security rationale and long incident history in `Development/Guides/ci.md`; keep this file limited to rules an agent must see before editing `.github/`.
