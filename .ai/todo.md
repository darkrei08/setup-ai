Status: active
Updated: 2026-12-11
Evidence: main 8ebd81d; dev 78c0a78; npm latest 4.1.1 public (dist-tags verified 2026-12-11)
Owner: maintainer

# TODO & tech debt

## Open

- [ ] Certify npm v4.1.1 from the registry. Evidence: npm `latest` is 4.1.1 and public (dist-tags verified 2026-12-11); registry-install certification is NOT recorded — only a local tarball install was verified previously. Do not write that it was certified.
- [ ] Decide on a v4.1.2 maintenance release for the PR #173 fixes. Evidence: `dev` is `78c0a78` and includes #173/#174 and merges #181-#185, #192; `main` is `8ebd81d` (v4.1.1 line). Whether a v4.1.2 is needed: NOT VERIFIED.
- [ ] Legacy full-file debt inventory: Wayfinder map #179, ticket #180. Evidence: NOT VERIFIED in this hygiene pass (no closing evidence checked).
- [ ] cliproxy-stack PR #9: transactional firewall replacement, `--ctorigdstport` matching, real-traffic tests, key rotation runbook. Evidence: NOT VERIFIED in this hygiene pass (other repository, unchanged here).

## Current release state

- GitHub `main` is `8ebd81d` and contains the v4.1.1 release line (tag `v4.1.1`); a GitHub Release v4.1.1 exists.
- npm: `latest` is 4.1.1 and public (dist-tags verified 2026-12-11); `package.json` is 4.1.1.
- v4.1.1 registry-install certification is NOT recorded; only a local tarball install was verified previously. Do not write that it was certified from the registry.
- `dev` is `78c0a78` and includes #173/#174, merges #181-#185, and #192. Native CI runs on `windows-latest` and `macos-latest` since #173.
- Commit review gate is now staged incremental (`gga run --diff-only`, fork `feat/staged-diff-only` c8493299, opt-in via pi-dotenv `agents/gga-pi`): full-file mode remains the explicit audit path. Policy: initial review + at most 2 correction rounds, then independent escalation; never `--no-verify`.
- Publication state lives in the Wayfinder map #153 and is reconciled branch by branch in #159; merged branches were deleted only when they were ancestors of `origin/main`.
- The old dirty branch is a preserved candidate, not the release branch. Do not use it as release state or publish from it.
- Gentle/Engram integration is pinned globally for agent workflows, but it is not committed source.

## Deferred

- Full native Windows/macOS verification for every installer module beyond the CI jobs on `windows-latest`/`macos-latest` since #173: NOT VERIFIED in this hygiene pass.
