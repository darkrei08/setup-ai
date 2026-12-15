# Test runners

Every regression suite has exactly one owner runner. A suite that no runner
invokes is not coverage: it rots silently and its failures are invisible. This
inventory is the contract; the CI workflows and `tests/release-gate.sh` are the
implementation.

## Tiers

| Tier | Runner | What it must prove | Cost |
| --- | --- | --- | --- |
| 1. Fast PR gate | `tests/release-gate.sh` (CI `gate` job, `publish` job) | Every offline fixture, installer parse, security pin, package content | ~2 min |
| 2. Native platform | CI `platform` job (windows-latest, macos-latest) | Bash under Git Bash/system bash, PowerShell parse and runtime, base package managers | ~2 min |
| 3. Full integration matrix | `tests/container-matrix.sh` (CI `containers` job, push to `main` only) | The same gates on every distribution family the installer claims, from real images | ~2-15 min |
| 4. Packaged release verification | manual, recorded in the PR | `npm pack` tarball installed into an isolated prefix: launcher, module list, dry run | minutes |

Tier 1 runs on every pull request. Tier 2 runs on every pull request. Tier 3
runs only after merge to `main`, so a tag must not be published before that run
finishes: `.github/workflows/publish.yml` now refuses to publish unless the CI
run for the exact candidate commit reports `gate`, both `platform` jobs and
`containers` as `success`. A cancelled, skipped or failed job is not evidence.

## Coverage rules

- A new suite belongs to tier 1 unless it needs a real distribution, a real
  PowerShell host, or a package manager.
- A suite that only fails inside a container is not "flaky": either its fixture
  is environment-sensitive and it becomes tier 1 only, or it is fixed. Record
  which, here.
- The gate never runs a development helper that is not an assertion suite.
- The matrix reports, for every failed row: image, digest, failing gate, exit
  code, duration and the tail of the failure. A row that cannot name its failing
  gate is a defect in the matrix, not a test result.

## Assignment

| Suite | Runner |
| --- | --- |
| `agent-install-parity.sh` | 1 gate |
| `brew-pins.sh` | 1 gate |
| `cliproxyapi-compose.sh` / `.ps1` | 1 gate, 2 platform, 3 matrix |
| `configurator-retry-check.sh` | 1 gate, 3 matrix |
| `context-tools.test.mjs` | 1 gate (`npm test`) |
| `dotenv-platform-boundary.sh` | 1 gate, 3 matrix |
| `dotenv-workflows-link.sh` | 1 gate, 3 matrix |
| `dry-run-guards.sh` | 1 gate |
| `engram-mcp-gate.sh` | 1 gate |
| `extras-dry-run.sh` | 1 gate (host only: asserts on console output) |
| `extras-uninstall.sh` | 1 gate (host only: asserts on console output) |
| `gentle-ai-cli-resolution.sh` | 1 gate, 3 matrix |
| `gentle-ai-cli-resolution-pwsh.sh` | 1 gate |
| `gentle-ai-preset-parity.sh` | 1 gate, 2 platform |
| `graphify-lookup.sh` | 1 gate |
| `jsonl-schema.sh` | 1 gate, 3 matrix |
| `launcher-flags.test.mjs` | 1 gate (`npm test`) |
| `legacy-rotator-uninstall.sh` | 1 gate, 3 matrix |
| `llmlingua-venv.sh` | 1 gate, 3 matrix |
| `menu.test.mjs` | 1 gate (`npm test`) |
| `module-resilience.sh` | 3 matrix |
| `opencode-postinstall.sh` | 3 matrix |
| `pi-ownership.sh` | 1 gate, 3 matrix (node row: it needs `node`) |
| `pi-package-id.sh` | 1 gate |
| `pi-startup-check.sh` | 3 matrix |
| `pi-workflow-policy.sh` | 1 gate |
| `pi-workflows-retry.sh` | 1 gate |
| `powershell-dotenv-config-sync.ps1` | 1 gate, 3 matrix |
| `powershell-dotenv-workflows.ps1` | 3 matrix |
| `powershell-engram-mcp-gate.ps1` | 1 gate |
| `powershell-gentle-ai-profile.ps1` | 3 matrix |
| `powershell-graphify-lookup.ps1` | 1 gate |
| `powershell-keyboard-layouts.ps1` | 3 matrix |
| `powershell-lifecycle.ps1` | 1 gate, 2 platform |
| `powershell-llmlingua-venv.ps1` | 1 gate |
| `powershell-node-minimum.ps1` | 3 matrix |
| `powershell-path-after-installer.ps1` | 1 gate |
| `powershell-pew-policy.ps1` | 1 gate |
| `powershell-pi-package-id.ps1` | 1 gate |
| `powershell-pi-workflows-retry.ps1` | 1 gate |
| `powershell-run-summary.ps1` | 1 gate, 2 platform, 3 matrix |
| `powershell-session-path.ps1` | 3 matrix |
| `powershell-skill-arguments.ps1` | 3 matrix |
| `powershell-uninstall-inventory.ps1` | 3 matrix |
| `powershell-uninstall-reparse.ps1` | 1 gate |
| `powershell-user-path.ps1` | 3 matrix |
| `registry-state.test.mjs` | 1 gate (`npm test`) |
| `rotator-task-receipts.ps1` | 1 gate, 3 matrix |
| `sec01`..`sec14` pin suites | 1 gate |
| `skills-registry.sh` | 3 matrix |
| `skills-batching.sh` | 1 gate |
| `uninstall-path-in-home.sh` | 1 gate |
| `version-parity.sh` | 1 gate, 2 platform, 3 matrix |
| `container-c1-repro.sh` | manual: its header carries the exact `docker run` line |
| `pi-session-container.sh` | manual, opt-in: installs and starts a real `pi` per distribution |

## History

- v4.3.1 (tag `v4.3.1`) shipped with a red container matrix
  (`actions/runs/49359492299`): `tests/configurator-retry-check.sh` died on an
  unbound `GENTLE_AI_REF` and `tests/powershell-dotenv-workflows.ps1` called an
  unstubbed `Sync-PiWorkflowRegistrationPolicy`. Both are fixed here, and the
  matrix now attributes failures per gate. The tag itself is immutable; the
  certification evidence for its product files is recorded in the release PR.
