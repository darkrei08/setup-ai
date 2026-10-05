# Historical: push dotenv changes and publish setup-ai 3.6.6

> Superseded for release tracking by `odd/tasks/setup-ai-v4.0.0-release.md`. Keep the dotenv facts as historical context; do not follow the stale v3.6.6 release target.

## Goal
Push the reviewed dotenv GGA configuration/hook changes and publish the existing setup-ai 3.6.6 candidate through the repository's GitHub Actions release workflow.

## Scope
T1-T3 are completed based on the evidence below. The current user authorized setup-ai T4 only; preserve all dotenv source, release, and branch state as unrelated and out of scope.

- The four reviewed dotenv source files were committed and pushed as a completed historical task; do not touch them or the dotenv branch now.
- The existing `chore/setup-ai-release-confidence` branch is the setup-ai T4 candidate.
- Publish setup-ai only through `.github/workflows/publish.yml`; do not publish locally.
- Do not bypass the repository's release workflow or merge an unreviewed candidate.
- Keep the agent-extras Herdr pane open; do not close it.
- After successful setup-ai release verification, perform only the explicitly authorized setup-ai branch cleanup. Do not clean up the dotenv branch.

## Tasks
- [x] Commit `4b11386` and push the approved dotenv change on `feat/gpt6-model-routing`.
- [x] Push `chore/setup-ai-release-confidence` to GitHub and verify the remote branch.
- [x] Validate the 3.6.6 package candidate and its release gate.
- [ ] Complete setup-ai T4 only. Use PR #94 as the authorized no-merge tracker and `fix/install-all-agents-93` as stack base; do not change or merge #94 without its human review gate. Child issue requests now exist as #95 ai-memory, #96 GGA Codex default, #97 canonical skills, and #98 extras developer tools/ownership. All are OPEN; the user approved #95-#98 and `status:approved` is applied to each. No child PRs exist. The `type:feature` label now exists. Finalize one honest partition and keep each child PR <=400 changed lines (otherwise stop with `size:exception`). Then commit and push coherent Conventional Commit work units on the authorized feature chain, resolve the 3.6.6 changelog placement, run `gga run` and required tests, and do not open child PRs until their issue approval/type-label gate is satisfied. After required human review/merge gates, merge to clean `main`, create annotated `v3.6.6` only after merge, dispatch `.github/workflows/publish.yml`, verify workflow success and npm version visibility, then perform only the explicitly authorized setup-ai branch cleanup. Never publish locally or touch dotenv source/release/branch state.
- [ ] After setup-ai release verification, perform only the explicitly authorized setup-ai branch cleanup; leave dotenv branch state untouched.

## Acceptance checks
- Both requested repository branches are present remotely at the intended commit.
- `@darkrei08/setup-ai@3.6.6` is published by the repository's trusted-publishing workflow and visible on npm.
- If PR/merge authorization or a required release prerequisite is missing, stop before that action and record the exact gate.

## Evidence
- Dotenv native review lineage `review-030630b79afec014` approved and acknowledged for the four source files.
- Committed the reviewed changes as `4b11386` (`fix(gga): align dotenv review model and install hook`) and pushed `feat/gpt6-model-routing`; `ls-remote` confirmed `4b11386e7fe10d2ae1263ec9f3e8671bff470175`.
- `@darkrei08/setup-ai` local `package.json` is 3.6.6; npm latest remains 3.6.5.
- `npm pack --dry-run` succeeds for 3.6.6.
- Pushed `chore/setup-ai-release-confidence` at `4cddd40d02994074c5e5c27a5e7ea16e1c4f3a3d`; `ls-remote` confirmed the same hash.
- At the earlier gate check, the branch was not an ancestor of `origin/main` (`fbb99987e9cec6dbc40da8358030efbbd05fefcc`), `v3.6.6` was not tagged, and no PR existed. The documented workflow refuses publication until the tagged commit is on `main`; the current PR #94 state is recorded below.
- User first deferred setup-ai PR/publication until agent-extras T1-T3; the current user authorized setup-ai T4 only, including setup-ai branch cleanup after release verification. Dotenv remains unrelated and out of scope.
- At an earlier T4 check, no PR existed; current PR #94 evidence is recorded below. No merge, tag, workflow run, or npm publication has started.
- At final status, `dotenv/agents/link-skills.test.mjs` is untracked work for that separate task and was preserved, not staged or pushed.
- `docs/releasing.md` requires a clean `main` checkout, an annotated tag, and `.github/workflows/publish.yml`; workflow verifies the tag is an ancestor of `origin/main`.
- Local `npm whoami` reports `ENEEDAUTH`; the documented release workflow uses npm trusted publishing (OIDC), so local `npm publish` is not appropriate.
- Pushes, tag, workflow result, and resulting commit identities are pending.

## Current setup-ai T4 state (verified 2026-09-24 09:50 UTC; historical snapshot)
- Setup-ai 3.6.6 is not released: local `package.json` is 3.6.6, but `npm view @darkrei08/setup-ai@3.6.6 version` returned E404 and npm `latest` remains 3.6.5. No local/remote `v3.6.6` tag or GitHub release exists.
- The newest `publish.yml` run is successful run `35454763362` from 2026-09-19 at `43ad9fa71c945fdf098f20f19ca1519a19b1c7aa`; it is not the 3.6.6 release.
- Candidate branch `chore/setup-ai-release-confidence` is at `4cddd40d02994074c5e5c27a5e7ea16e1c4f3a3d` locally and remotely, five commits ahead of `origin/main` (`fbb99987e9cec6dbc40da8358030efbbd05fefcc`).
- The working tree has seven modified tracked paths (504 additions, 40 deletions), plus untracked `odd/`. These are not per-PR slice counts. Exact per-PR line counts remain pending an honest one-pass diff partition.
- PR #94 remains OPEN, non-draft, base `main`, head `fix/install-all-agents-93`, merge state CLEAN, empty `reviewDecision`, and no checks. It covers the first two commits from issue #93. The user explicitly authorized it as the no-merge tracker and authorized stacking the feature chain on its head; this does not change PR state.
- The `status:approved` label was previously recorded as existing; `type:feature` is currently absent. Every PR must have an approved issue and exactly one `type:*` label. Do not claim child PRs or their issues exist yet.
- The user authorized stacking the feature-branch chain onto `fix/install-all-agents-93`. PR #94 remains the tracker, not a child slice. Provisional child order: (1) ai-memory already on the candidate plus 3.6.6 version/history, (2) `.gga` Codex pin, (3) canonical shared-skill staging/linking, (4) remaining extras tooling and safe ownership/uninstall. Stack the first child onto `fix/install-all-agents-93`, then stack each following slice in order. Each child must be <=400 changed lines; if not, stop and record a `size:exception` rationale.
- Preserve the existing changelog-placement gate: extras remain under `Unreleased` while `package.json` is 3.6.6; resolve this before release.
- This status update used read-only GitHub/npm checks; no source, tag, PR, merge, workflow, or publication state was changed. Dotenv source, release, and branch state remain unchanged; keep the Herdr pane open.

## T4 execution checkpoint (2026-09-24 11:33 UTC)
- Independent candidate checks passed: `bash tests/agent-install-parity.sh` (21 entries match); `bash -n setup-ai.sh`; `node --check bin/setup-ai.mjs`; the host PowerShell parse command; extras dry-run; `npm pack --dry-run` (`@darkrei08/setup-ai@3.6.6`, 16 files); and `git diff --check`. `shellcheck` is unavailable (exit 127).
- `bash tests/container-matrix.sh` exited 0 across Node 22, Debian 13, Ubuntu 24.04, Arch, Fedora, openSUSE Leap, and the Ubuntu-based PowerShell image. Its passing output is suppressed; Fedora package installation is separated by `;` and may mask its failure, and its PowerShell row's `$null` quoting is weak. A separate safely quoted PowerShell parser check passed. The extras dry-run passed separately in all six Linux images, each with `DRY RUN: nothing was installed, nothing was written`, `modules_success=1`, and `steps_failed=0`. Windows live execution and macOS runtime remain unverified.
- Live release gates: PR #94 is OPEN/non-draft/CLEAN with no review decision and no checks; no v3.6.6 tag or GitHub release exists; npm latest is 3.6.5 and querying 3.6.6 returns E404. No merge, tag, workflow dispatch, or publication occurred.
- Created GitHub issues #95-#98 and the `type:feature` label. The child issues remain OPEN without `status:approved`; no child PRs were created. The current branch still has 5 commits beyond `origin/main`, including `42b025f` deleting six unrelated ODD artifacts; do not silently include that cleanup in a product PR. The release-candidate tracked diff is 504 additions/40 deletions across seven intended files, plus an unrelated one-line README edit preserved and excluded; two ODD task docs are untracked. Exact child-slice counts remain pending.
- The current working `.gga` change results in `PROVIDER="codex"`; compared directly with PR #94's head, that is 3 additions/8 deletions. `CHANGELOG.md` still places extras under `Unreleased` despite package version 3.6.6.

## Authorization update (2026-09-24 17:18 UTC)
- The user approved implementation of issues #95-#98. Applied `status:approved` to each with `gh issue edit <number> --add-label status:approved`; `gh issue view` confirmed the label on all four.
- No source edits, commits, pushes, child PRs, merges, tags, release workflow runs, or npm publication were made in this update.
- The worktree remains dirty on `chore/setup-ai-release-confidence`; preserve all existing candidate changes, the unrelated README edit, and untracked ODD task artifacts.

Next action: finish one honest partition of the existing candidate into approved #95-#98 issue slices, keeping #96 independent and sequencing overlapping installer work. Exclude unrelated README/task-artifact changes. Then continue through the required review, PR, merge, tag, trusted workflow, and npm gates. Preserve dotenv, the unrelated README edit, and the open Herdr pane.
