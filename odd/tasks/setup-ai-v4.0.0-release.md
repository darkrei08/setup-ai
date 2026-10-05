# Setup-AI v4.0.0 release

## Goal
Complete the approved setup-ai issue slices, merge them through reviewed pull requests, and publish v4.0.0 only through the repository's trusted GitHub Actions workflow.

## Authorization
The user selected a full release path: complete the slices and gates, then create PRs, merge only after required review/checks, tag, and publish through `.github/workflows/publish.yml`. The target is v4.0.0, selected earlier because the JSONL schema change is breaking. The user also chose to expand beyond extras-only into the full Windows uninstall lifecycle, with the work partitioned into approvable issues/PRs. This does not authorize bypassing repository or native review gates.

## Scope and constraints
- Existing approved issue slices: #95 ai-memory installer, #96 GGA default, #97 canonical shared skills, and #98 extras tools/ownership. Expand the lifecycle scope through correctly specified, independently reviewable issues where required by the 400-line cap; do not reuse historical task references until matched to live GitHub issue identities.
- Resolve the existing issue acceptance text's stale 3.6.6 version references to the approved v4.0.0 target before release.
- Preserve the mixed worktree, staged #95 patch, unrelated README edit, ODD task files, and all other linked worktrees. Do not include local `main` commit `42b025f` or its ODD artifact deletions in release PRs.
- Keep issue work in separate reviewable commits/PRs, at most 400 changed lines per PR unless the repository owner explicitly approves a size exception. Tests and docs stay with their behavior.
- Run `gga run` for every commit; never bypass hooks. Run the configured cross-platform checks and native review on each exact isolated candidate.
- Do not invoke Alibaba/OpenCode Review or submit code externally. Do not publish with local `npm publish`; use `.github/workflows/publish.yml` only.
- Do not touch the dotenv repository or branch. Do not close issues or clean up branches until delivery evidence is complete and the exact cleanup scope is authorized.

## Acceptance criteria
- #95-#98 changes are partitioned by their approved issue and committed independently with focused tests.
- Every PR links its approved issue, has exactly one `type:*` label, and passes automated checks and required human review.
- No unrelated README or ODD artifact deletion enters a PR.
- The complete v4.0.0 release candidate passes repository tests, cross-platform matrix rows, `npm pack --dry-run`, and all review gates.
- An annotated `v4.0.0` tag points to a commit on `main`; the publish workflow succeeds; npm reports `@darkrei08/setup-ai@4.0.0` and the expected dist-tag.

## Tasks
- [x] T1: Reconcile current branch/worktree, exact issue identities, linked worktrees, and live release gates. Preserve all dirty worktrees; PR #94 is merged, and remaining work must be isolated from the mixed root.
- [x] T2: Partition the full Windows uninstall lifecycle into self-contained work units and reconcile issue identities. Created approved, scoped issues #103-#107; updated stale v3.6.6 acceptance text in #95 and #98 to v4.0.0. User decision: WinGet resources stay protected and inventory-only because exact ID/version cannot prove continued ownership after same-version manual reinstall.
- [>] T3: Finish and verify approved #95, #96, and #98 work; #97 is implemented on the merged PR #94 base. Align package and issue acceptance/version text to v4.0.0 where necessary.
- [ ] T4: Implement and verify the remaining full Windows uninstall ownership slices, preserving unowned legacy resources and user data.
- [ ] T5: Run repository/platform/package gates, GGA, and native review for every exact work-unit candidate; commit each through its required hook.
- [ ] T6: Open the correctly stacked issue-linked PRs with required labels, obtain reviews/checks, and merge only after all gates pass; PR #94 is already merged and remains part of the release base.
- [ ] T7: From clean `main`, create and push annotated tag `v4.0.0`, dispatch `.github/workflows/publish.yml`, then verify workflow success, GitHub release, npm version, and dist-tag.

## Reconciled starting evidence
- Current workspace: `/root/git/personale/setup-ai`, branch `chore/setup-ai-release-confidence`, HEAD `4cddd40`.
- The root worktree is mixed and must remain intact until slices are isolated: tracked dirty paths are `.gga`, `CHANGELOG.md`, `README.md`, `bin/setup-ai.mjs`, `docs/modules.md`, `setup-ai.ps1`, `setup-ai.sh`, `tests/agent-install-parity.sh`, and `tests/container-matrix.sh`; untracked paths include `odd/` and `tests/powershell-lifecycle.ps1`. Both installer scripts have staged and unstaged changes.
- `origin/main` is `fbb9998`; local `main` is `42b025f` and contains `chore: remove obsolete odd artifacts`. The current release branch includes that local-only commit; do not include it in a release PR.
- Existing worktrees: `/tmp/setup-ai-95` is dirty on `feat/setup-ai-95-ai-memory`; `/tmp/setup-ai-98-lifecycle` is clean and synced with origin on `feat/setup-ai-98-windows-lifecycle` at `70a450d`; the former `/tmp/setup-ai-ai-memory` worktree is missing/prunable. Two detached Gentle AI candidate-view worktrees also exist. Do not modify or clean any of these without explicit isolation/ownership confirmation. A new clean #95 candidate worktree `/tmp/setup-ai-95-v4000` is registered on `feat/setup-ai-95-v4000`, HEAD `ac1d70f`; it was created from the approved ai-memory commit without touching the dirty worktrees.
- PR #94 is MERGED into `main` at `c90027347113447c390daff7dbfb0783511ad191`; no open PRs currently exist. The merged base contains the reviewed #94/#97 work, while #95, #96, #98, and lifecycle issues still need their own issue-linked PRs.
- Issues #95-#98 are OPEN and `status:approved`. Their bodies are respectively ai-memory, GGA default, canonical extras skills, and extras tools; each still says v3.6.6. Live issue #54 is unrelated unattended setup, #55 is WSL, #57 is the OpenCode installer bug, and #58 is interrupted-run handling. Historical task numbers #52-#58 are not valid issue mappings for the lifecycle work.
- `origin/main` remains package version 3.6.5; the release target is v4.0.0. Candidate worktrees contain version-alignment commits, but those changes are not yet on `main`.
- The user has now explicitly authorized expanding beyond #98 to the full Windows uninstall lifecycle and partitioning it into self-contained issue/PR slices. The old extras-only scope conflict is resolved, but historical branches and issue references remain untrusted until mapped to live changes.
- Read-only source mapping on `/tmp/setup-ai-98-lifecycle` confirms receipt-backed Pi registrations, OpenCode env value, rotator npm package, and scheduled task; winget installs/upgrades and global npm packages other than rotator remain protected. No removal is proven for vendor-managed configuration, skill trees, LazyVim config, Cockpit MSI/data, or ambiguous resources.
- Source review confirmed two lifecycle concerns: `Remove-StaleQuietToolsSwitch` deletes User `GENTLE_PI_QUIET_TOOLS=0` without an ownership receipt, and OpenCode setup can overwrite a pre-existing non-spawnable User `OPENCODE_PI_BIN` without a receipt. Direct source tracing disproved the suspected rotator-package safety regression: task-receipt removal failure blocks npm uninstall; when the task is already absent, inventory can misreport a stale task receipt as simply absent. Treat that as a reporting gap, not an unsafe package-removal path.
- Historical tests have not been rerun in this session. The Linux host cannot prove native Windows/Task Scheduler/reparse-point behavior; record actual checks and unavailable rows.

## Approved lifecycle issue slices
- #103: Receipt-backed Pi package registration ownership; preserve shared Pi roots/settings/auth/session/package data.
- #104: Receipt-backed rotator npm package and Windows scheduled-task lifecycle; preserve unowned/stale state; excludes Linux systemd.
- #105: Receipt-backed direct global npm installs for OpenCode and the Claude npm fallback; excludes vendor installs, upgrades, pre-existing packages, `npm@latest`, rotator, and extras covered by #98.
- #106: Preserve pre-existing Windows `OPENCODE_PI_BIN`; never remove `GENTLE_PI_QUIET_TOOLS=0` without ownership proof.
- #107: Full Windows uninstall inventory; WinGet and vendor/shared resources remain inventory-only/protected.

All five issues were created with `status:approved`, scoped acceptance commands, and priority labels. No `ready-for-agent` label was applied, to avoid starting a second writer. Issue #95 and #98 acceptance text now targets v4.0.0.

## Issue #95 verification evidence
Clean candidate `/tmp/setup-ai-95-v4000`, branch `feat/setup-ai-95-v4000`, host Linux:

| Command/image | Exit | Evidence |
|---|---:|---|
| `bash tests/agent-install-parity.sh` | 0 | `PASS: 20 module entries match across Bash, PowerShell, and Node` |
| `bash -n setup-ai.sh` | 0 | No output |
| `node --check bin/setup-ai.mjs` | 0 | No output |
| `pwsh -NoProfile -Command '$null=[ScriptBlock]::Create((Get-Content -Raw setup-ai.ps1))'` | 0 | No output |
| `bash tests/container-matrix.sh` | 0 | `node:22-bookworm`, `debian:13`, `ubuntu:24.04`, `archlinux:latest`, `fedora:latest`, `opensuse/leap:latest`, and `mcr.microsoft.com/powershell:lts-ubuntu-22.04`; every exact row reported `EXIT 0`. |
| `npm pack --dry-run` before version alignment | 0 | `@darkrei08/setup-ai@3.6.6`, 16 files |
| `npm pack --dry-run` after version alignment | 0 | `@darkrei08/setup-ai@4.0.0`, 16 files |
| `bash -n setup-ai.sh`, `node --check bin/setup-ai.mjs`, PowerShell parse, `git diff --check` after version alignment | 0 each | No output |
| `GGA_PROVIDER=codex gga run` on staged metadata candidate | 0 | `STATUS: PASSED`; reviewed `setup-ai.sh` and `setup-ai.ps1`. `package.json`/`CHANGELOG.md` are outside `.gga` patterns. Commit hook subsequently passed both script files from cache; it did not call OpenCode. |

Windows containers and macOS were not runnable on the Linux host; native Windows/winget and macOS remain unverified. The verifier did not retain exact host distro, kernel, Docker, Node, npm, or pwsh versions. The candidate is clean at `e875c3c` (`chore(release): target v4.0.0`), following feature commit `ac1d70f`. The user authorized `/tmp/setup-ai-95-v4000` as the review target, but native inspect/start froze a 12-path, 874-line range from `origin/main` that includes PR #94 plus #95, rather than an isolated #95 work-unit slice. Native lineage `review-37c3b7c54eae92c3` is active at collect; no reviewers ran and no artifacts were submitted. Do not capture or acknowledge this broad range as #95-only; explicit user authorization is required before abandoning it and rebuilding the review candidate. PR #94 remains OPEN with no reviews/checks.

## Commit and PR phase
User decision (2026-09-27): complete commits, push branches, and open issue-linked PRs; stop before merge, tag, and publish. This overrides the coordinating session's hold (01a0de17). The over-broad lineage `review-37c3b7c54eae92c3` was abandoned (`operator_disposition`, no captures). The root staged ai-memory templates patch is already contained in `ac1d70f`; nothing to carry over.

- [x] C1: #104 rotator receipt-location/scope correction in `/tmp/setup-ai-98-lifecycle`. Preserved the approved narrow scope: a read-only Linux systemd-absence guard, with no receipt inspection or unit removal, retaining the npm package when the unit exists or manager state is uncertain. Added the immediate pre-uninstall recheck and TOCTOU regression in `70a450d` (`fix(rotator): recheck systemd guard before npm removal`), after `2aabdc9`. Writer TDD RED/GREEN and an independent verifier passed. Host checks passed: both rotator ownership tests, `bash -n setup-ai.sh`, `git diff --check`; `bash tests/container-matrix.sh` passed all seven rows (Node 22, Debian 13, Ubuntu 24.04, Arch, Fedora, openSUSE, PowerShell-on-Ubuntu). Both fake npm/systemctl ownership tests passed in Debian 13, Ubuntu 24.04, Arch, Fedora, openSUSE, and Node 22 containers. An initial container attempt lacked Node and failed; reruns with Node passed. GGA (`GGA_PROVIDER=codex gga run`) passed all three files; commit hook passed from cache. Native lineage `review-1900c89e8a59e6dd` was approved and acknowledged; its suggestion `R2-state-contract` and warning `R3-stale-systemd-receipt` are informational/non-blocking. Pushed branch `feat/setup-ai-98-windows-lifecycle`; verified origin HEAD equals `70a450d94406be088106ca528aecd1fade6bbe58`. Windows and macOS were unavailable; no native Windows/systemd operations were run.
- [>] C1a: User approved only #104, now planned as three stacked PRs: PR1 task receipt/fingerprint baseline, PR2 partial-registration rollback hardening, PR3 rotator npm receipt lifecycle (closes #104). The full task candidate was 420 lines; after moving partial-registration failure handling out, PR1 is still 415 lines, 15 over the 400-line cap. Writer checks pass; no commit. Try only a genuine simplification, not code-golf. If it cannot fit, ask whether to accept +15 lines or create a fourth stacked PR. Base is `fix/install-all-agents-93`; do not transplant the mixed 4,065-line branch. Preserve only the previously approved read-only Linux systemd dependency guard; no unit ownership or mutation. Detailed plan: `odd/tasks/setup-ai-104-receipts.md`. Native assessment is unassessable due the untracked test, so independent verification is required.
- [ ] C2: #95 branch `feat/setup-ai-95-v4000` (`e875c3c`, 204+/19- vs `fix/install-all-agents-93`) was pushed and received native approval, but no PR was opened. PR-preparation `shellcheck setup-ai.sh` in Debian 13 exited 1 with SC2034, SC2016, SC1091, SC2317, and SC2178; baseline-vs-candidate triage was interrupted by the #104 redirect. Resume after the #104 three-PR stack is stable.
- [ ] C3: Open the lifecycle branch as a draft PR against `fix/install-all-agents-93` referencing #103-#107; 4065+/341- exceeds the 400-line cap and mixes untracked concerns, so it needs a split or explicit owner scope/size decision before review.
- [x] C4a: #97 canonical shared skills isolated in `/tmp/setup-ai-97-shared-skills`, corrected after independent review, committed as `9cbf89d`, natively reviewed and acknowledged on the exact five-file range, pushed, and merged as PR #108 into `fix/install-all-agents-93`. The independent verifier passed parity, Bash/Node/PowerShell parsing, diff checks, extras dry-run, full container matrix, and `npm pack --dry-run`. Native review approved with informational warnings only (`R3-extras-uninstall`, `R4-false-agent-detection`).
- [x] C4b: #96 implemented in `/tmp/setup-ai-96-codex-v4000`, native review `review-06ed95be99c2049d` approved and acknowledged, independent verifier passed, merged as PR #109 (`a158f21`); issue #96 closed.
- [>] C4c: GGA with the Claude provider fails every `setup-ai.sh`/`setup-ai.ps1` commit on four pre-existing `main` defects; tracked as issue #110 and fixed first in `/tmp/setup-ai-110-gga-blockers`. Codex GGA is quota-limited until 2026-09-29 00:18 CEST.
- [ ] C4: #98 is being reimplemented in `/tmp/setup-ai-98-extras-v4000` from `origin/main`; #95 is being re-applied in `/tmp/setup-ai-95-v4000-final`; #103 in `/tmp/setup-ai-103-pi-ownership-v4000`.

## Next action
Continue the approved release slices. Do not tag or publish yet: #95, #96, #98, and the approved lifecycle slices remain outstanding, and the release candidate is not v4.0.0-ready.
