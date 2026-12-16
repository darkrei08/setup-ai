# Migration handoff

Machine-readable inventory: [RECOVERY-MANIFEST.json](RECOVERY-MANIFEST.json).
This document says what is preserved, what was verified, and how to resume on
another server. It is written by the 2026-12-16 emergency consolidation round and
is meant to be updated, not recreated, by the next one.

## Status

- Remote: `https://github.com/darkrei08/setup-ai.git` (GitHub, `origin`, account `darkrei08`).
- Integration baseline `dev`: `f87d17b5d1bb88e9cc860df0da10f1a5eaa38694` (4.4.0 + PR #298).
- Release `main`: `827a43c13b10c51e0d42760d838fd38dbfffc5d8` (v4.4.0).
- Consolidation branch: `prestaged/dev-20261216-152634`.
- No destructive Git operation was used in the round: no reset, no force push, no
  branch deletion, no `git clean`, no stash drop, no history rewriting.

The file cannot embed its own commit SHA. Resolve the consolidation tip with:

```bash
git ls-remote origin refs/heads/prestaged/dev-20261216-152634
```

## What is preserved and where

Every local ref that carried commits absent from any remote was pushed before any
other work. Names are the recovery contract: `prestaged/recovery/<original-branch>-<timestamp>`.

| Original branch | Recovery ref | Workstream | State |
| --- | --- | --- | --- |
| `audit/setup-ai-directives` | `prestaged/recovery/audit-setup-ai-directives-20261216-152634` | agent and installer guidance alignment | unmerged, docs only |
| `backup/dev-odd-tasks-20261214` | `prestaged/recovery/backup-dev-odd-tasks-20261214-20261216-152634` | ODD lifecycle task tracking | unmerged, docs only |
| `backup/main-checkout-20261208` | `prestaged/recovery/backup-main-checkout-20261208-20261216-152634` | contribution policy + dotenv clone source | unmerged, contains `994f4e1`, `0a47bf6`, `938daaa` |
| `backup/main-unpublished-20261208` | `prestaged/recovery/backup-main-unpublished-20261208-20261216-152634` | same two commits as above without the dirty-checkpoint commit | superseded by the previous row, kept as-is |
| `backup/setup-ai-release-confidence-20261005` | `prestaged/recovery/backup-setup-ai-release-confidence-20261005-20261216-152634` | ai-memory module + GGA provider routing | unmerged |
| `chore/branch-reconciliation` | `prestaged/recovery/chore-branch-reconciliation-20261216-152634` | branch reconciliation notes | unmerged, docs only |
| `docs/deferred-publication` | `prestaged/recovery/docs-deferred-publication-20261216-152634` | deferred publication policy | unmerged, docs only |
| `feat/ai-memory-module` | `prestaged/recovery/feat-ai-memory-module-20261216-152634` | ai-memory skill install with pinned CLI | unmerged |
| `feat/context-tools` | `prestaged/recovery/feat-context-tools-20261216-152634` | TOON/LEA/sqz/LLMLingua modules | unmerged, experimental |
| `feat/setup-ai-95-ai-memory` | `prestaged/recovery/feat-setup-ai-95-ai-memory-20261216-152634` | first ai-memory module attempt | older than the row above, kept for history |
| `fix/windows-dotenv-workflow-defects` | `prestaged/recovery/fix-windows-dotenv-workflow-defects-20261216-152634` | Windows dotenv workflow link repair | unmerged |
| `fix/winget-expected-exit-logging` | `prestaged/recovery/fix-winget-expected-exit-logging-20261216-152634` | WinGet expected-exit log level | unmerged, likely superseded |
| `perf/fast-anything-integration` | `prestaged/recovery/perf-fast-anything-integration-20261216-152634` | read-only fast-anything profiling | unmerged |

Already preserved by the earlier emergency round on the same day, verified present:

- `prestaged/recovery/setup-ai--20261216-154200` (integration state of the then-local `dev`).
- `prestaged/stash/setup-ai--0-20261216-154500`,
  `prestaged/stash/setup-ai--1-20261216-154500`,
  `prestaged/stash/setup-ai--2-20261216-154500` (the three local stashes).
- `prestaged/worktree/setup-ai-g03-20261216-160000` and
  `prestaged/worktree/-root-.herdr-worktrees-setup-ai-g03-20261216-163000`: the
  G03 plan/actions checkpoint, identical content (patch-id
  `c358abf111f03e9451a88aaece8d56ef827af741`).
- `prestaged/worktree/setup-ai-cert431-20261216-160000` and
  `prestaged/worktree/-root-.herdr-worktrees-setup-ai-cert431-20261216-163000`: the
  cert431 worktree test edits, identical content (patch-id
  `47f7223916b6b5ef2d3ae1e6e9698548e8a1d761`).

The duplicate `-163000` refs hold exactly the same content as the `-160000` ones:
same tree SHA (`9d5a9d93` for g03, `d9289424` for cert431), same parent, and an
empty `git diff` between each pair. Keeping both costs two refs and removes any
doubt about which snapshot survived.

### Unreachable objects

`git fsck --unreachable --no-reflogs` found 103 commits that no ref reached: the
leftovers of branches that were reconciled, rebased or merged earlier, dated between
2026-09-21 and 2026-12-12. They are preserved anyway on
`prestaged/recovery/unreachable-commits-20261216-152634` (`168bb1b`), a
preservation-only commit that lists all 103 as parents and carries the `dev` tree.
It is not a candidate to merge; it exists so one remote ref keeps every one of those
commits reachable on GitHub, where a single-ref check can prove they survived.

## The G03 checkpoint (unmerged feature work)

`feat/lifecycle-plan-actions` never got past the GGA gate: six review rounds kept
finding semantic gaps between `planActions` and the Doctor findings, and the review
was never bypassed. The work is 247 insertions / 15 deletions across
`bin/lifecycle.mjs`, `bin/setup-ai.mjs`, `docs/lifecycle-commands.md`,
`tests/lifecycle.test.mjs`, staged in the old worktree
`/root/.herdr/worktrees/setup-ai-g03` and preserved on the refs listed above.
It is a feature, not a stabilization item, so it is deliberately **not** merged
into the consolidation branch.

Next attempt, when the project resumes: derive the operations from Doctor finding
ids instead of redefining their semantics in `planActions`.

## Issues and pull requests

Open at handoff time, unchanged by this round except for evidence comments:

| Ref | Title | Status |
| --- | --- | --- |
| #275 | Map: Installation Lifecycle, Native Compatibility & Dynamic Version Management | map, open |
| #280 | Audit PEW multi-root installation and loaded module instances | open, needs a disposable credential for the runtime count |
| #281 | Skills module runs per-agent invocations (~36 clones) | open, benchmark evidence recorded for one source |
| #282 | No lifecycle commands and reports die in npx cache | open, read-only commands shipped in 4.4.0 |
| #283 | Engram/MCP ownership conflicts are not reconciled on Windows | open, container and CI evidence only |
| #295 | Windows `npx` aborts with `cmd.exe ENOENT` | open, needs the Windows guest |
| #238 | Diff-only GGA hooks are not rolled out beyond pi-dotenv profiles | research, needs a provider decision |

No pull request was open when the round started. Issue status was left honest:
nothing is closed that does not have every acceptance criterion verified.

## Verification evidence

Scope: the release gate was run against the `dev` baseline (`f87d17b`) in a clean
worktree. It proves that the integration branch the consolidation branches from is
sound. It does **not** certify the individual recovery commits: none of them was
built, tested or reviewed against the gate, and none is a candidate for merging as
it stands. They are preserved, not verified.

Host: Debian GNU/Linux 13 (trixie), x86_64, kernel 7.0.14-30-pve.
Toolchain: node v22.23.4, npm 12.2.3, pwsh 7.6.6, shellcheck present.

- `bash tests/release-gate.sh` on `origin/dev` (`f87d17b`) in a clean worktree:
  **PASS**, exit 0, full log `== Release gate passed ==`, package content
  `106 files`. Recorded as the stabilization baseline.
- Secret audit before publication: every candidate ref and worktree diff was
  concatenated (585,931 bytes) and scanned for private keys, provider tokens and
  long literal credentials. Result: no secret. The 40/64-character hits are git
  and sha256 digests inside evidence documents.
- Patch-id equality between each dirty worktree and its preserved ref: exact match
  for both `g03` and `cert431`.
- Tree identity of the duplicated preservation refs: the g03 pair shares tree
  `9d5a9d931e503174474dc7855b8a6eb515be4a38` and the cert431 pair shares tree
  `d9289424235e126ae4301a404b5a6e73b4fa03f9`, each with the same parent and an empty
  `git diff`, so the two names really hold the same snapshot.
- Remote ref verification: `git ls-remote --heads origin` shows every preserved ref
  at the expected SHA (see `RECOVERY-MANIFEST.json`).

Not run, and therefore not claimed:

- Windows and macOS native jobs of `ci.yml` locally: they only run on GitHub-hosted
  runners. CI runs them on this pull request, and their result is the evidence.
- `tests/container-matrix.sh`: the full distribution matrix runs on `main` pushes;
  it is out of scope for a `dev` consolidation and Docker is intentionally stopped
  on this host.
- Anything that needs the Windows guest VM136 (#283, #295).

## Backup status

- Git history: fully remote. Every ref listed above is on GitHub.
- Non-Git, machine-local state that is **not** on GitHub and has no authorized
  secure destination configured on this host:
  - `~/.pi/agent` (Pi configuration, `auth.json`, sessions, extension registry).
  - Engram's local database (`/root/.engram`, about 145 MB) and the CLIProxyAPI
    checkout under `/root/git/personale/cliproxy` (config and gitstore in
    `cliproxy-stack/data/cliproxy`).
  - `~/.claude`, `~/.agents/skills`, `~/.herdr` worktree metadata.
  - `/root/git/personale/pi.dev/pi-dotenv`, the dotfiles repository this installer
    clones; it has its own remote and its own emergency round.
- No off-host encrypted backup destination exists in this environment, so none was
  invented. Two different things are at stake and only one of them is reproducible:
  - **Reinstallable tools**: `npx @darkrei08/setup-ai --all` reinstalls pi, codex,
    herdr, gentle-ai, the skills and the extensions. Nothing is lost by skipping a copy.
  - **State that is not reinstallable**: `~/.pi/agent/auth.json` provider credentials,
    Pi and agent session transcripts, the Engram database, and the CLIProxyAPI
    configuration and gitstore. Reinstalling cannot recreate them; they must be copied
    to a secure destination by the operator, or they are lost when the old server goes.
    Treat them as data, not as setup.
- `gh` CLI is authenticated with `repo`, `workflow`, `gist`, `read:org`,
  `delete_repo`, `user`. The token itself is deliberately not recorded anywhere.

## Reproducing the development environment

Operating system and architecture: Linux, macOS or Windows on x86_64 or arm64.
The installers claim Debian/Ubuntu, Fedora/RHEL, Arch and their `ID_LIKE`
derivatives in containers, plus macOS and Windows natively.

Required toolchain (versions are the ones verified on the old host):

| Tool | Version | Used for |
| --- | --- | --- |
| node | >= 18, verified 22.23.4 | launcher, tests |
| npm | 12.2.3 | package, publish |
| bash | any POSIX bash | `setup-ai.sh`, `tests/*.sh` |
| pwsh | 7.3+, verified 7.6.6 | `setup-ai.ps1`, `tests/*.ps1` |
| shellcheck | any current | release gate |
| git | any current | everything |

There is no `package-lock.json` and no runtime dependency, so nothing has to be
installed: `npm test` runs straight on a fresh clone. Do not run `npm ci` (it fails
without a lockfile) and there is no reason to run `npm install`, which would only
write a lockfile the repository deliberately does not carry.

Optional but present on the old host: `docker` (container matrix, not running
during the round), `uv`, `bun`, `go`, `rg`, `fzf`, `jq`, `python3`.

Bootstrap, test and verification commands:

```bash
git clone https://github.com/darkrei08/setup-ai.git
cd setup-ai
git switch dev
npm test                        # launcher, menu, context-tools, registry-state
bash tests/release-gate.sh      # the full local gate, same one CI runs
node bin/setup-ai.mjs --list    # launcher smoke test
```

Environment variables the installer reads. Names only; no values belong in the
repository: `GITHUB_TOKEN`/`GH_TOKEN`, `OPENCODE_API_KEY`, `PI_CODING_AGENT_DIR`,
`PI_AGENT_DIR`, `DOTENV_REPO`, `DOTENV_DIR`, `CLIPROXYAPI_BASE_URL`,
`CLIPROXYAPI_DIR`, `CLIPROXYAPI_MODE`, `CLIPROXYAPI_STORAGE`, `SETUP_AI_LOG_DIR`,
`AIMEM_*`, `SKILLOPT_*`, `LLMLINGUA_*`, `TOON_*`, `UV_*`, `BUN_*`, `HERDR_*`,
`CODEX_*`, `GENTLE_AI_*`, `SETUPAI_REMOTE_VERSION`, `PI_PACKAGES_FILE`, `DRY_RUN`.

External services and local integrations:

- npm registry (public package `@darkrei08/setup-ai`) and GitHub releases.
- CLIProxyAPI at `http://127.0.0.1:8317` (local, not required to build or test).
- GitHub Actions for the `gate`, `platform` (Windows, macOS) and `containers` jobs.
- GGA (`gga v2.10.1`) with the committed `.gga` profile, provider
  `kilo:reviewer-model`, resolved by the Pi-based adapter
  `pi-dotenv/agents/gga-pi/bin/kilo`. On a machine provisioned by `pi-dotenv` the
  pre-commit hook is installed by `gga install` and must stay in place: never commit
  with `--no-verify`.

Machine-specific assumptions that a new server must reproduce or adapt:

- `~/.pi/agent` for Pi state, `~/.agents/skills` for the shared skill root, and the
  `agents/gga-pi` toolchain from `pi-dotenv`.
- The GGA pre-commit hook in `.git/hooks` hardcodes absolute paths
  (`/root/git/personale/pi.dev/pi-dotenv/agents/gga-pi/bin` and the GGA checkout).
  On a new server run `gga install` in the clone, or export that directory on
  `PATH` when committing, so the `kilo:reviewer-model` provider resolves.
- The dotfiles repository lives at `pi-dotenv` and is cloned by the installer; the
  path is a convention, not a hard requirement of the shipped scripts.

No submodules, no Git LFS objects, no sub-repositories are required by the build.

## Resume on the new server

```bash
git clone https://github.com/darkrei08/setup-ai.git && cd setup-ai
git fetch origin 'refs/heads/prestaged/*:refs/remotes/origin/prestaged/*'
git switch dev
git pull --ff-only
bash tests/release-gate.sh
gga install                      # restore the review gate in this clone
npx @darkrei08/setup-ai --all --verbose --yes   # rebuild the toolchain
```

Then pick work in this order:

1. **#295** (`cmd.exe ENOENT` on Windows) and **#283** (Engram/MCP ownership): both
   need a Windows guest; without one they stay open and unverified.
2. **#281**: extend the batching benchmark to the remaining sources with a pinned
   CLI (the local policy blocks `npx` for a mutating install, so pin deliberately).
3. **#280**: only with a disposable credential provisioned inside the isolated
   directories; otherwise close it on the written matrix with the operator's
   explicit agreement.
4. **#238**: land the `GGA_MODE`-aware bridge in `pi-dotenv` first; the variable is
   inert everywhere except this repository's hardcoded hook.
5. G03 plan/actions: restart from the preserved ref, deriving actions from Doctor
   finding ids.
