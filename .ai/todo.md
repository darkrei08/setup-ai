# TODO & tech debt

## Open

- [ ] Certify npm v4.1.1 after the staged publication is approved or rejected (blocked on the package owner with 2FA).
- [ ] Decide on a v4.1.2 maintenance release for the PR #173 fixes once the stage is resolved.
- [ ] cliproxy-stack PR #9: transactional firewall replacement, `--ctorigdstport` matching, real-traffic tests, key rotation runbook.

## Current release state

- GitHub `main` contains the v4.1.1 release line (tag `v4.1.1`) and a GitHub Release v4.1.1 exists.
- npm: v4.1.1 is **staged, not public** (`latest` is 4.1.0; the 4.1.1 version endpoint and tarball return 404). It needs owner approval with 2FA (`npm stage approve` / npmjs.com), then a manual finalization dispatch of `publish.yml`.
- v4.1.1 has **not** been installed from the registry or certified; only a local tarball install was verified. Do not write that it was.
- `dev` is ahead of `main` with the PR #173 fixes (JSON editor hardening, native platform CI, expanded release gate); they are not in the staged v4.1.1 artifact.
- Publication state lives in the Wayfinder map #153 and is reconciled branch by branch in #159; merged branches were deleted only when they were ancestors of `origin/main`.
- The old dirty branch is a preserved candidate, not the release branch. Do not use it as release state or publish from it.
- Gentle/Engram integration is pinned globally for agent workflows, but it is not committed source.

## Deferred

- Revisit native Windows/macOS verification only when the required hosts or full VMs are available.
