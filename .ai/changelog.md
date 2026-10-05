# Change & refactor log

## 2026-10-04 — Persisted review and backlog state

Recorded the setup-ai architecture, cross-platform conventions, ownership-safe installer rules, verification policy, and remaining #104/#105/#107 work. The primary worktree remains intentionally dirty and must not be reset or mixed with isolated candidates.

#105's PowerShell OpenCode safety correction removed the unconditional rebuild of an unmarked pre-existing package and added a parity regression assertion. Focused ownership/lifecycle/parity/syntax checks and the 7-row available container matrix passed. A later test correction added `Write-ExtrasMarker` to the extracted PowerShell test functions; the focused test and container matrix pass again. Native Gentle review for the corrected #105 candidate was started but remains incomplete; do not claim it is approved until final acknowledgement.
