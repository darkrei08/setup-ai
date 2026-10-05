# Issue #98: PowerShell extras dry-run parity

## Goal
Make the Windows `extras` dry-run description match the Bash installer, so users can see the actual optional tools and actions before installation without executing them.

## Scope
- `setup-ai.ps1`: the static `extras` entry in `Show-DryRunPlan`.
- `tests/powershell-lifecycle.ps1`: assert the complete extras plan in selected and `-All` dry-run cases.
- Preserve the current branch, staged content, and unrelated worktree edits. Do not change package versions, release state, issue/PR state, or other lifecycle behavior.

## Acceptance criteria
- PowerShell and Bash name the same extras actions: canonical skills and links, Impeccable, HyperFrames skills, both global npm packages, and pinned CLI-Anything assets.
- Regression tests fail on the current abbreviated PowerShell description and pass after the fix.
- Dry-run remains read-only; no installers or module functions run.
- `tests/powershell-lifecycle.ps1`, PowerShell parsing, and `git diff --check` pass. Run the applicable platform matrix and report unavailable Windows/macOS runtime rows honestly.

## Tasks
- [x] T1: Expand the regression assertions first; run the focused PowerShell lifecycle test and capture RED. `pwsh -NoLogo -NoProfile -File tests/powershell-lifecycle.ps1` failed before the source edit because the full extras description was absent.
- [x] T2: Update only the PowerShell extras description; rerun the focused test and capture GREEN. The summary explicitly names `design-taste-frontend`, `humanizer`, and `heroui-react`, their harness links, HyperFrames, Impeccable without hooks, both global npm packages, and pinned CLI-Anything assets. Both the initial parity assertion and the explicit-skill-name refinement had RED then GREEN; `pwsh -NoLogo -NoProfile -File tests/powershell-lifecycle.ps1` passed with `PASS: PowerShell dry-run and uninstall lifecycle`.
- [x] T3: Independently run scoped cross-platform verification, inspect the final diff, preserve all unrelated state, and record exact evidence. The focused lifecycle test, parser check, diff check, and preservation checks passed; Windows-native runtime could not run on this Linux host.

## Verification evidence
- `pwsh -NoLogo -NoProfile -File tests/powershell-lifecycle.ps1`: pass, `PASS: PowerShell dry-run and uninstall lifecycle`.
- `pwsh -NoProfile -Command '$null=[ScriptBlock]::Create((Get-Content -Raw setup-ai.ps1))'`: pass.
- `git diff --check`: pass.
- Independent verification confirmed both selected-extras and `-All` assertions include the complete named action list, and the previously staged ai-memory templates slice is unchanged.
- Host: Debian 13 Linux x86_64 with PowerShell Core 7.6.6. Native Windows and macOS runtimes were unavailable; no containers were run. Windows-specific execution remains unverified.
- The working tree contains unrelated mixed changes, including an existing 493-addition/30-deletion unstaged `setup-ai.ps1` lifecycle patch. That pre-existing patch was not attributed to this narrow description correction or modified beyond its `extras` plan string. The staged ai-memory slice and all other paths were preserved.
- `gentle_review assess` returned risk `unassessable` because untracked files require explicit declaration; its fail-closed plan required writer self-verification and a separate verifier, both of which ran and passed. `gentle_review inspect` is blocked pending an intended-untracked selection. No review START or approval occurred; the accumulated working tree is not an isolated reviewed work-unit candidate.

## Constraints
- TDD is enabled. Test before implementation.
- Keep the change within the issue #98 extras dry-run slice; no release, commit, push, PR, or issue-close action is authorized here.
- Do not invoke Alibaba/OpenCode Review. Prior lifecycle review authority was explicitly abandoned and did not approve this candidate.
