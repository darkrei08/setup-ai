# Setup-AI #95 ShellCheck cleanup

## Goal
Resolve all five ShellCheck diagnostics newly introduced by `feat/setup-ai-95-v4000`, without changing installer or matrix-test behavior.

## Scope
- Candidate: `/tmp/setup-ai-95-v4000`, base `54952275f60ee990cfef947fe81fa667691fe723`.
- Source edit surfaces: `setup-ai.sh`, `tests/container-matrix.sh`.
- Address only the five candidate-only SC2016 diagnostics; leave baseline diagnostics unchanged.
- Preserve the literal `$REF` sed patterns and deferred `AI_MEMORY_DRY_RUN` command string.
- No issue closure, merge, tag, npm publish, or commit bypass.

## Tasks
- [x] Add the smallest accurate ShellCheck annotations for the five intentional literal-expansion findings. Added two line-scoped directives above the `$REF` sed commands and one above `AI_MEMORY_DRY_RUN`; runtime strings are unchanged.
- [x] Verify candidate-only diagnostics are gone, baseline findings remain unchanged, and run required Bash/container checks. ShellCheck 0.11.0 candidate and base have identical findings (11 in `setup-ai.sh`, 3 in `tests/container-matrix.sh`); the five new SC2016 markers are absent. `bash -n` passed both files. `bash tests/container-matrix.sh` passed all seven rows. A disposable CachyOS identity (`ID=cachyos`, `ID_LIKE=arch`) selected `PM=pacman` through the fallback and exited 0.
- [>] Run native review on the exact candidate; commit, push, and open the issue-linked PR only after review gates pass.

## Current blocker
- Native lineage `review-62f3d59dda8f8865` is active at reviewer-result collection (high risk; four lenses required). A host-relay reviewer forecast was obtained, but it did not identify the model; no reviewer was authorized or run. The user requires Sonnet 5 and forbids substituting Opus or guessing a model. Pause here until the exact native reviewer route is confirmed/configured. No commit, push, or PR has been made.

## Evidence
- ShellCheck 0.11.0: baseline `setup-ai.sh` has 11 findings; candidate has those plus two SC2016 findings at lines 1378/1380.
- Baseline `tests/container-matrix.sh` has three findings; candidate has those plus three SC2016 findings on the `AI_MEMORY_DRY_RUN` assignment.
- `tests/agent-install-parity.sh` has no findings; `tests/pi-startup-check.sh` has the same nine findings in baseline and candidate.
- Candidate worktree was clean at `e875c3cd47184e57281fe1bde7bce7e6f89482e4`; remote branch matches. Issue #95 is open/approved; no PR exists.
- Verification host: Linux x86_64, kernel `7.0.14-16-pve`, Docker `26.1.5+dfsg1`. Matrix images: Node 22 Bookworm, Debian 13, Ubuntu 24.04, Arch Linux latest, Fedora latest, openSUSE Leap latest, and PowerShell LTS Ubuntu 22.04; all exits 0. The isolated `ID_LIKE` fallback also passed in a disposable Arch container with CachyOS identity.
- ShellCheck still exits 1 because baseline diagnostics remain unchanged. Native macOS and Windows install/winget behavior were not run from this Linux host; the PowerShell container row only parses `setup-ai.ps1`.

## Next step
Apply only the five candidate-only ShellCheck annotations, then verify against the recorded baseline.