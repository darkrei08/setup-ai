# Branch and Commit Reconciliation

Scope: repository-wide local branch audit and ordered integration for `darkrei08/setup-ai`.
Owner: control session `audit-and-reorder-local-branches`.

## Specs

- **S1** — User request (verbatim): "E segui diversi p workflow con l'aggiunta di excellence per avere la qualità più alta possibile, analizzando tutti i commit locali e i branch, analizza li se sono stati correttamente emergiati o si sono sovrapponibili. Rorganizza li pusciando appunto delle etichette e degli ordini corretti di questi ultimi e inizia a lavorare secondo il nuovo ordine, e dopodiché, una volta che le havorate e fatto le chiusure, inizia a mergiare tutto passo dopo passo, e quindi salva con diversi commit lo stato di avanzamento."

- **S2** — Delivery boundary: analyze all local branches and commits first; do not merge or push a branch until its ancestry, overlap, issue/PR state, checks, and target are evidenced.

- **S3** — Quality boundary: apply Engineering Excellence, repository `AGENTS.md`, GGA/native review gates, tests, and cross-platform checks where applicable; never claim a check from model output without direct evidence.

- **S4** — Integration boundary: merge only work that is independently scoped, verified, linked to an approved issue where PR policy requires it, and ordered so dependencies are integrated before dependents.

- **S5** — Progress boundary: preserve reviewable work-unit commits and record each state transition, merge, push, closure, and blocker with exact evidence.

## Tasks

- **T1** — Inventory all 44 local branches, ancestry, upstreams, worktrees, commit families, and remote PR/issue state; route: read-only workflows; commit: pending.
- **T2** — Classify branches as integrated, equivalent, stale/superseded, pending, or release candidate; identify overlaps and dependencies; route: reconciliation workflow; commit: pending.
- **T3** — Define labels and an integration order without mutating remote state; route: control session; commit: pending.
- **T4** — Validate each pending candidate against its issue/PR scope, tests, package/release contract, GGA, and native review; route: one isolated work unit at a time; commit: pending.
- **T5** — Prepare and execute approved PR/merge/push operations step by step; route: target-bound GitHub operations; commit: one per verified work unit.
- **T6** — Close or archive only branches/PRs/issues whose completion or supersession is evidenced; route: explicit delivery operations; commit: pending.
- **T7** — Rescan all refs, verify `main`, release/tag/package state, and persist the final report; route: final audit; commit: pending.

## Log

- **L1** — 2026-10-19: "E segui diversi p workflow con l'aggiunta di excellence per avere la qualità più alta possibile, analizzando tutti i commit locali e i branch, analizza li se sono stati correttamente emergiati o si sono sovrapponibili. Rorganizza li pusciando appunto delle etichette e degli ordini corretti di questi ultimi e inizia a lavorare secondo il nuovo ordine, e dopodiché, una volta che le havorate e fatto le chiusure, inizia a mergiare tutto passo dopo passo, e quindi salva con diversi commit lo stato di avanzamento."
- **L2** — Read-only workflow inventory completed. The repository has 44 local branches, two worktrees, default branch `main`, and no open pull requests. There is one open approved issue: #143.
- **L3** — Branch reconciliation found 16 branches at or behind `origin/main`, 4 whose remaining commits are patch-equivalent to `origin/main`, 5 unique local-only branches without upstreams, and 19 unique branches with remote tracking. These categories are not sufficient alone to decide delivery because squash merges and stale bases change commit identity.
- **L4** — Historical PR mapping shows many local branches already integrated through merged PRs (#108, #109, #111, #112, #113, #115, #116, #117, #118, #120, #121, #123, #124, #125, #126, #130, #134, #136, #137, #144). Closed PRs #114 and #119 must not be remerged without a new scoped decision.
- **L5** — The current `chore/release-4.0.3` candidate is two commits ahead of `origin/main`, clean, and changes four files. Direct checks passed for `npm test`, `bash -n setup-ai.sh`, and PowerShell parsing. A quality workflow identified a package-artifact contract question: `npm test` references repository tests while the package allowlist excludes `tests/`; this must be resolved before release delivery.
- **L6** — No push, merge, remote label mutation, issue closure, branch deletion, tag, release, or npm publication has been performed in this phase.
- **L7** — Working labels for ordering: `integrated` (merged PR or tip already contained in main), `equivalent` (only duplicate patch identity remains), `superseded` (closed or replaced candidate), `verification-only` (temporary CI branch explicitly marked not for merge), `mixed-unsafe` (historical branch with unrelated or destructive drift), and `pending-review` (candidate with a non-merged change that still needs an issue/PR and fresh verification).
- **L8** — `integrated`: branches associated with merged PRs #108, #109, #111, #112, #113, #115, #116, #117, #118, #120, #121, #123, #124, #125, #126, #130, #134, #136, and #137; also local `main` is one commit behind `origin/main` and must be fast-forwarded locally, not merged as a feature.
- **L9** — `superseded`: `feat/setup-ai-95-v4000-rebuild` (closed #114, replaced by #115), `fix/setup-ai-104-u2-rotator-npm` (closed #119, replaced by #121), and older receipt/ai-memory/CLIProxyAPI branches whose work is represented by the merged PR chain. They are not merge candidates.
- **L10** — `verification-only`: `verify/windows-*` branches contain temporary `.github/workflows/verify-windows.yml` commits explicitly labelled "not for merge". They must never be merged to `main`.
- **L11** — `mixed-unsafe`: `backup/setup-ai-release-confidence-20261005` and `chore/setup-ai-release-confidence` contain broad historical code, docs, memory, and artifact changes with no PR. They require explicit re-scoping into isolated work units; their tips must not be merged wholesale.
- **L12** — `pending-review`: `chore/release-4.0.3`, `docs/mcp-lazy-cliproxyapi-pointer`, `fix/winget-expected-exit-logging`, `feat/setup-ai-98-windows-lifecycle`, and `feat/setup-ai-cliproxyapi-keeper` have non-merged changes but no open PR. Their changes overlap already merged areas and require candidate-specific diff review and approved issue linkage before any merge.
- **L13** — Dependency-aware order: (1) fast-forward local `main` to `origin/main`; (2) repair and re-verify the 4.0.3 release candidate, including its npm package artifact contract; (3) create one scoped candidate at a time for any pending follow-up, starting with the smallest independent docs or logging slice and then lifecycle/gateway slices only if their remaining diff is still needed; (4) run GGA/native review and required checks per candidate; (5) push/open/merge only the approved PR; (6) archive integrated, superseded, and verification-only refs after the final rescan. No branch is merged merely because it is locally ahead.
- **L14** — Label/PR gate: the repository has no open PRs and only issue #143 is `status:approved`; that issue remains open because its runtime acceptance belongs to `pi-extensible-workflows`. A new PR must use an approved issue whose scope matches the candidate and exactly one `type:*` label; no unrelated branch may be attached to #143.
- **L15** — The 4.0.3 candidate's public `npm test` script references `tests/` while `package.json.files` excludes `tests/`. The repository checkout passes `npm test`, but the packed artifact cannot run that script. This is a blocking release-candidate defect to fix and test before delivery.
- **L16** — Fixed that defect in isolated branch `fix/release-4.0.3-package-test-contract` as `d97bf1d fix(release): include npm test files in package`. RED was reproduced from the extracted tarball; GREEN passed in the checkout and extracted package. The Linux container matrix passed for Node/Debian, Debian 13, Ubuntu 24.04, Arch, Fedora, openSUSE, and PowerShell Ubuntu. Native Windows and macOS remain unavailable.
- **L17** — Native Gentle review for the committed candidate was approved and acknowledged under lineage `review-099e723ef930c1cc`; authority was burned. Remote delivery remains pending because no approved issue currently matches the 4.0.3 release candidate and the repository has no open PR.
- **L18** — Created issue #145 with `bug`, `status:approved`, `priority:p2`, and `type:chore`; created the missing `type:chore` label after explicit user approval. Opened PR #146 with `Fixes #145`, pushed `fix/release-4.0.3-package-test-contract`, and merged it into `main` at `73d7c638d358dc6f70747965b54473e964c31916`. Issue #145 closed automatically. Local `main` was fast-forwarded to that remote commit.
- **L19** — PR #146 had no reported checks and `main` is not branch-protected; required local, container, GGA, package-artifact, and native-review evidence was completed before the user-authorized merge. Native Windows and macOS remain unavailable.
