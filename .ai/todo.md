# TODO & tech debt

## Open

- [ ] #48 Execute/record native review for #104 U2 candidate `/tmp/setup-ai-104-u2` (lineage `review-833752a5b4ede51e`) after provider quota recovery; do not mutate candidate before fresh STATUS and exact capture.
- [ ] #49 Commit and hand off #104 U2 only after native review acknowledgement and `gga` pass; use the existing U1b stack and no verify bypass.
- [ ] #51 Re-run GGA for #105 after provider/session-limit recovery; wrapper exit 0 without provider output is not a pass. Candidate `/tmp/setup-ai-105-branch` has the focused PowerShell test correction but no commit/PR handoff yet.
- [ ] #50 Verify Windows natively on a real Windows host or full VM; current Linux Proxmox/LXC host has no KVM or Windows target.
- [ ] #52 Resolve the `review-validator` model profile if native review requests corrections; current `cliproxyapi/claude-opus-5-5` route is unavailable and must not be guessed.
- [ ] #42 Resume remaining approved setup-ai backlog tasks after #104/#105 gates; #107 Windows uninstall inventory is researched but not yet delivered. Current open backlog inventory: #107, #105, #104, #102, #100, #97, #85, #84, #83, #57, #44, #36. Prioritize install-blocking correctness first, then ownership/lifecycle, then workflow/docs.

## Tech debt

- [ ] GGA provider failures can be wrapped as exit 0; make the provider-output check fail closed before relying on a review result.
- [ ] Native Windows/macOS verification cannot be completed from the current host; retain explicit evidence until a suitable host is available.
- [ ] Tuxevil Rotator cannot be queried locally without an explicit authenticated account/import; do not invent or use credentials.

## Someday / maybe

- [ ] Add a durable repository-level task handoff for the remaining approved issues and PR relationships once their candidate branches are known.

## Alignment checkpoint (2026-10-05)

- GitHub `main` is `1423116` and already contains the v4.0.0 release line; PRs #109, #111, #112, #113, #115, #117, #118, #120, #121, #123, and #124 are merged.
- GitHub tag/release `v4.0.0` exists and the publish workflow succeeded; npm `@darkrei08/setup-ai@4.0.0` exists and `latest` points to `4.0.0`.
- The local branch `chore/setup-ai-release-confidence` and its remote are both at `4cddd40`, three commits not on `origin/main` and thirty commits behind it. Its worktree remains mixed and dirty, with staged and unstaged installer/lifecycle changes plus untracked `.ai/`, `.engram/`, and `odd/` state.
- Do not push or publish the current dirty branch. First isolate any still-needed changes from the already-merged release line, run the required GGA/native review gates, and open a focused PR or discard/archive the obsolete candidate only with explicit authorization.
- The local package version is still `3.6.6`; do not tag or publish from this checkout. Keep GitHub and npm at the verified `4.0.0` state until a new release is intentionally prepared.
