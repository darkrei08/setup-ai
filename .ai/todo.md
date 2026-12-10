# TODO & tech debt

## Open

- [ ] Certify npm v4.1.1 after the staged publication is approved or rejected (blocked on the package owner with 2FA).
- [ ] Decide on a v4.1.2 maintenance release for the PR #173 fixes once the stage is resolved.
- [ ] Promote `dev` to `main` (release merge) before any `publish.yml` recovery dispatch for v4.1.1: the classifier is sourced from the default-branch checkout and only exists there after promotion.
- [ ] Preserved staged units B-E (maintainer checkout only, snapshot `refs/preserve/pr174-staged`): #175 pi-workflows verification+parity, #176 safe uninstall (P0), #177 scoped package id, #178 graphify lookup.
- [ ] Legacy full-file debt inventory: Wayfinder map #179, ticket #180.
- [ ] cliproxy-stack PR #9: transactional firewall replacement, `--ctorigdstport` matching, real-traffic tests, key rotation runbook.

## Current release state

- GitHub `main` contains the v4.1.1 release line (tag `v4.1.1`) and a GitHub Release v4.1.1 exists.
- npm: v4.1.1 is **staged, not public** (`latest` is 4.1.0; the 4.1.1 version endpoint and tarball return 404). It needs owner approval with 2FA (`npm stage approve` / npmjs.com), then a manual finalization dispatch of `publish.yml`.
- v4.1.1 has **not** been installed from the registry or certified; only a local tarball install was verified. Do not write that it was.
- `dev` contains PR #174 (merge `a39715a`, head `3bfb863`): stage-aware npm publishing (`bin/registry-state.mjs`, sourced from the default branch at dispatch time), Compose path-spelling normalization, Windows symlink-test skip. Native CI on that head: gate/Windows/macOS green (macOS passed on rerun after two runner-side cancellations with no logs; same SHA). They are not in the staged v4.1.1 artifact.
- Commit review gate is now staged incremental (`gga run --diff-only`, fork `feat/staged-diff-only` c8493299, opt-in via pi-dotenv `agents/gga-pi`): full-file mode remains the explicit audit path. Policy: initial review + at most 2 correction rounds, then independent escalation; never `--no-verify`.
- Publication state lives in the Wayfinder map #153 and is reconciled branch by branch in #159; merged branches were deleted only when they were ancestors of `origin/main`.
- The old dirty branch is a preserved candidate, not the release branch. Do not use it as release state or publish from it.
- Gentle/Engram integration is pinned globally for agent workflows, but it is not committed source.

## Deferred

- Revisit native Windows/macOS verification only when the required hosts or full VMs are available.
