# Setup-AI #104 rotator receipt lifecycle

## Goal
Implement only approved issue #104: remove the rotator npm package and Windows scheduled task only when installer-owned receipts still match, delivered as three stacked issue-linked PR work units.

## Authorization
The user selected #104-only extraction from the mixed lifecycle branch and chose three stacked PRs after U1 measured 420 lines, 20 above the cap. Split Windows task ownership into receipt/fingerprint baseline, then partial-registration rollback hardening; the third PR adds npm ownership and closes #104. Use base `fix/install-all-agents-93` for PR1; stack PR2 on PR1 and PR3 on PR2. Use Sonnet 5 (`anthropic/claude-sonnet-5`), not Opus. Do not merge, tag, or publish to npm without explicit confirmation.

## Scope and constraints
- Do not transplant the mixed 4,065-line branch. Reimplement only rotator receipt behavior on the approved base.
- Exclude Pi-package ownership, OpenCode environment receipts, generic launcher/install dry-run behavior, Linux systemd unit ownership/creation/removal, and all unrelated modules.
- The previously approved Linux behavior is a read-only systemd dependency-presence guard only: preserve the npm package if a canonical unit exists or manager state is uncertain; never inspect ownership receipts or modify/remove the unit.
- Keep each PR at or below 400 changed lines. Stop and ask before exceeding that bound; never remove useful tests or explanatory comments, or compress code, just to fit.
- TDD: on, from the configured developer role at `~/.pi/agent/pi-extensible-workflows/roles/developer.md` (`Use TDD (red -> green) to work`). U1a/U1b runner: `pwsh -NoLogo -NoProfile -File tests/powershell-lifecycle.ps1`; U2 runners: `bash tests/rotator-npm-ownership.sh` and `pwsh -NoLogo -NoProfile -File tests/powershell-lifecycle.ps1`. Record observed RED before implementation, GREEN, and refactor checks.
- Use fake npm/systemctl/schtasks state only; no real package manager, systemd, or Task Scheduler mutation.
- Run `GGA_PROVIDER=codex gga run` for each work-unit commit. Run native review on each exact candidate. Do not push/open a PR until its review is approved and acknowledged.

## Work units
1. **U1a Windows task receipt/fingerprint baseline (in progress, PR1).** Add per-attempt task ownership marker, full identity/configuration fingerprint, readback validation, and rollback after a completed registration fails verification. Never overwrite or claim a pre-existing task. Do not add public uninstall or remove npm. Keep PR1 at or below 400 lines.
2. **U1b partial-registration rollback (pending, PR2).** Handle a Task Scheduler command that creates the task and then reports failure; rollback only when a fresh readback proves the current task carries this attempt's unique marker. Preserve unrelated/mismatching tasks. Stack on PR1 and keep the incremental PR at or below 400 lines.
3. **U2 rotator npm ownership (pending, PR3).** Add fresh-install-only npm receipt/marker capture and safe uninstall on Bash and PowerShell. Require valid receipt, package/root/metadata revalidation, task removal before npm removal on Windows, fail-closed behavior when task state is unknown/unowned/changed, and the approved read-only Linux dependency guard. Preserve package and receipts on command or post-removal verification failure. Extend focused tests; this is the work unit that closes #104.

## Acceptance checks
Run on each work unit, as applicable:
- `bash tests/rotator-npm-ownership.sh`
- `pwsh -NoProfile -File tests/powershell-lifecycle.ps1`
- `bash -n setup-ai.sh`
- `pwsh -NoProfile -Command '$null=[ScriptBlock]::Create((Get-Content -Raw setup-ai.ps1))'`
- `git diff --check`
- `bash tests/container-matrix.sh`

For U2, run both fake npm/systemctl ownership tests in the claimed Linux container matrix. Record unavailable native Windows/macOS checks. The issue acceptance's shared PowerShell test path must be a focused #104-only file in these isolated PRs, not the unrelated mixed-branch suite.

## Execution route
- The task PRs touch multiple non-trivial files and require reading to prepare the write. The package-owned writer does not expose a per-launch model override, so use the native bounded-agent fallback with explicit `anthropic/claude-sonnet-5:high`; edit surfaces are `setup-ai.ps1` and `tests/powershell-lifecycle.ps1`. User explicitly requested Sonnet 5.
- Parent owns branch/worktree, task reconciliation, GGA, native review, and any PR operations. Writer does not commit, push, open a PR, or touch other worktrees.

## Current evidence
- Live issue #104 is OPEN and `status:approved`; requested base is `fix/install-all-agents-93`.
- Mixed branch `feat/setup-ai-98-windows-lifecycle` is 4,065 additions/341 deletions across 16 files. It is not a valid #104-only PR.
- The issue base contains no receipt-backed rotator lifecycle. The full standalone PowerShell feature exceeds 400 lines; splitting task ownership from npm ownership is required.
- Isolated worktree `/tmp/setup-ai-104-task-receipts` is on `feat/setup-ai-104-task-receipts` at base `54952275f60ee990cfef947fe81fa667691fe723`, tracking `origin/fix/install-all-agents-93`.
- `setup-ai.ps1`, `README.md`, and `tests/container-matrix.sh` exist at the base; `tests/powershell-lifecycle.ps1` and `tests/rotator-npm-ownership.sh` did not. U1 added only the focused #104 PowerShell test file.
- Writer's latest follow-up fixes the per-attempt marker, uses JSON serialization for an identity-bound task fingerprint, and verifies rollback ownership after a partial registration error. Writer reports RED/GREEN and focused, parser, diff, and container-matrix checks passing; Windows/macOS runtime remains unavailable.
- The complete task candidate was 420 changed lines. After separating U1b's partial-apply exception path, U1a is still 415 lines (125 additions/9 deletions in `setup-ai.ps1`, plus 281 test additions), 15 over the cap. U1a RED/GREEN and the writer-reported focused/parser/diff/container-matrix checks pass. No useful tests/comments were removed, and nothing is staged/committed.
- Native risk assessment returned `unassessable` because the new test is untracked; fail-closed plan treats it as high and requires an independent verifier for each candidate. Before commit, either find a genuine simplification without code-golfing or ask the user to authorize a 15-line exception or a fourth stacked PR.
- A mistaken read-only state check ran in the mixed root worktree; diagnosis confirmed no mutations and unchanged branch/HEAD/file set. Its pre-existing staged and unstaged edits remain untouched.

## Progress
- [ ] U1a Windows task receipt/fingerprint baseline.
- [ ] U1b rollback after partial task registration failure.
- [ ] U2 rotator npm receipt and dependency-safe removal.

## Next action
Check whether a semantics-preserving refactor can naturally bring U1a under 400 lines; if not, ask the user to choose a 15-line exception or a fourth stacked PR.