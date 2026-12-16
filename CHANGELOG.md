# Changelog

All notable changes to `@darkrei08/setup-ai` are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [4.4.0] - 2026-12-15

### Added

- Read-only lifecycle commands in the Node launcher: `status`, `doctor`, `versions`, `ownership`, `report`, `plan` (all with `--json`, schema v1), backed by `bin/lifecycle.mjs` over the existing receipts, settings readback and persistent logs. Doctor reports duplicate registrations, installer-owned stale pins, retired `pi-mcp-adapter` under native MCP, duplicate Engram entries, a below-policy effective `gentle-ai` (incl. vendor shadowing), PEW root version drift, and malformed settings — and exits non-zero on errors. `sync`/`repair`/`rollback` are reserved and refuse with a precise reason until their ownership/rollback contracts are proven. The interactive menu gains a read-only Lifecycle screen (key `l`) fed by the same snapshot (#282).

### Fixed

- Skills installation batches one CLI invocation per source with repeated `--agent` flags (upstream supported) instead of one invocation per agent: 6 sources instead of ~36 for six detected agents. Verified per-agent afterwards, unchanged (#281).
- Release gate: the container matrix attributes failures per gate (image digest, failing gate, exit code, duration, tail), never shares stdin with its gates, and fails rows on image-pull errors; suites that existed with no runner are assigned one (`docs/test-runners.md`). The publish workflow now refuses to publish unless the exact candidate commit's push-to-main CI is fully green.

### Certification

- v4.3.1 certified against the corrected harness with zero product defects found; evidence in `docs/release-v4.3.1-certification.md`.

## [4.3.1] - 2026-12-14

### Fixed

- Installation lifecycle convergence (map #275), from the 2026-12-14 operator log (run 20261214T103038Z: 18 modules ok, quality gate failed):
  - Retired `pi-mcp-adapter` is no longer installed or required by the quality gate (Pi >=0.99.0 ships built-in MCP; upstream gentle-ai retires it the same way). The gentle-ai module prunes pre-existing registrations, and the gate verifies adapter absence under native MCP, exactly-once `gentle-engram`, and preserved `mcp.json` servers (#276, #283).
  - Windows/Linux `settings.json` sync is ownership-aware instead of full-file overwrite: runtime registrations and target-only keys survive, explicit live npm pins win, malformed JSON fails closed byte-identical. Linux reconciliation is delegated to pi-dotenv `sync_pi` (pin bumped to v0.4.62, transactional merge) (#277).
  - A stale `gentle-ai` CLI (below the pinned ref version, full semver) is refreshed via the pinned installer before the configurator runs and re-probed fail-closed afterwards; the package-local gentle-pi binary is no longer mistaken for the CLI (#278).
  - PEW registration floats on the stable channel by default (no persisted `@<version>` pin blocking `pi update`); policy-aware readback migrates installer-owned pinned entries and preserves user pins. Resolved versions still pin plain npm roots per transaction (#279).

### Added

- Persistent operator-owned log/report directory outside the evictable npx cache (`%LOCALAPPDATA%\setup-ai\logs` / XDG state, `SETUP_AI_LOG_DIR` override) (#282 first slice).
- Lifecycle design (`docs/lifecycle-commands.md`) and PEW multi-root audit (`docs/pew-multi-root-audit.md`, #280/#282).
- Release gate now executes the dotenv config-sync and PEW policy regression suites.

## [4.3.0] - 2026-12-13

### Added

- Secure remote SSH access management (`remote/` Go module, CLI + Bubble Tea TUI): staged doctor (`CONFIG_INVALID`..`VERIFIED`/`NOT_RUN`), secret-free JSON inventory, native OpenSSH transport with pinned host keys re-verified on every path, `exec`/`connect`/`test` refused for unauthorized hosts, `provision --apply` disabled in v1.
- Standalone `setup-ai-remote` releases from annotated `remote-vX.Y.Z` tags (`remote-release.yml`): 5-target matrix, full-sha version stamp, `release-manifest.json` + SHA-256 sidecars, build-provenance attestations. v0.1.0 published and consumer-verified.
- Installer module `remote` (opt-in, sh/ps1/mjs parity): downloads the pinned `remote-v0.1.0` release, verifies SHA-256 against the manifest and the GitHub build attestation (`gh attestation verify`, fail-closed), installs to `~/.local/bin/setup-ai-remote`.

### Changed

- Remote transport/doctor hardening (REL-01..04): effective-options tests via `ssh -G`, stdin-arg quoting verified live for cmd/PowerShell, native stdlib host-key fingerprints (keyscan subprocesses eliminated), async TUI keys with stale-result guards and `NO_COLOR` support.
- Go test suite runs natively on Linux/macOS/Windows in CI via portable Go test fakes (REL-02); shell-script test fakes removed.

## [4.2.2] - 2026-12-13

### Fixed

- Windows `dotenv` module is no longer a no-op: `Mod-Dotenv` clones (or reuses) the pi-dotenv checkout and syncs `settings.json`, `pi-packages.txt`, and `extensions/*/config.json` into `~/.pi/agent/`, backing up overwritten files as `<name>.bak.<run-id>` and logging `already_in_sync` on repeat runs; credentials files such as `ha.json` are never copied (#235).

### Changed

- GGA gate mode is now declared in `.gga` (`GGA_MODE="diff-only"`, #238/#239), mirroring the pi-dotenv bridge profile: staged diff-only review travels with the clone instead of living only in locally installed hooks.
- Windows installer: two unused remote-script wrapper functions removed from `setup-ai.ps1` (module simplification, #236).

## [4.2.1] - 2026-12-11

### Fixed

- `mod_node` dry-run on a fresh machine no longer aborts at sourcing the not-yet-installed `nvm.sh`: the source is noted as planned and all remaining Node steps are planned; real installs keep the hard failure when `nvm.sh` is still missing (#186).
- Pi package identity: git/local manifest sources keep their full normalized identity instead of the basename, so an unrelated local or git `pi-extensible-workflows` source installs instead of being silently skipped; only the npm form is skipped as owned by pi-workflows (#188).
- Every installed `pi-extensible-workflows` copy (including the managed npm root) is now version-checked against the selected release during retry verification; a mismatch fails with root, expected and actual version instead of passing on the retry marker alone (#191).

### Changed

- `tests/cliproxyapi-compose.sh` uses bash globs instead of `find(1)`, so the container matrix passes on opensuse/leap images without findutils (#193).

## [4.2.0] - 2026-12-11

### Added

- 2026-12-10/11: native CI verification on `windows-latest` and `macos-latest` (#173), staged diff-only GGA review (`gga run --diff-only`, #174), Archify documentation in the README, fixes from #175-#178, documentation updates from #181-#185, and Gentle AI preset parity hardening (#192).

### Fixed

- CLIProxyAPI Compose ownership check no longer refuses the stack's own project on macOS when Docker reports the directory with duplicate slashes; normalization is spelling-only (no symlink resolution) and mirrored in PowerShell.
- `".github/workflows/publish.yml"` distinguishes a staged npm publication (`awaiting-approval`, owner 2FA) from a published-but-not-yet-visible version (`visibility-unverified`) and from other registry conflicts; the classifier is sourced from the default branch so recovery dispatches work for older tags, and `registry-verified` requires the npm provenance attestation in addition to integrity and `gitHead`.
- `link_dotenv_workflow_extensions` (bash) repoints a dangling target symlink and a barrel symlink-to-directory instead of failing, matching PowerShell (#187).
- Pi package ownership: installing a package whose registration is absent now replaces a valid same-identity receipt with a stale source instead of failing `pi_receipt_unverified` forever; foreign or corrupt receipts stay byte-identical (#189).
- The LLMLingua module recovers from a partial venv (`pyvenv.cfg` present, python missing) by recreating it with `uv venv --clear`, scoped to non-link uv-created venvs; a healthy venv keeps the verified-runtime early return (#190).

### Documentation

- 2026-12-11: v4.1.1 is published to npm as `latest` (public, dist-tags verified 2026-12-11). Status-file hygiene (#157): finished `odd/tasks/` files moved to `odd/archive/` with `Status`/`Updated`/`Evidence`/`Owner` headers, superseded files record `Superseded-by`, and `.ai/CONTEXT.md`/`.ai/todo.md` were reconciled to `main` `8ebd81d` / `dev` `78c0a78`.

## [4.1.1] - 2026-12-10

### Fixed

- CLIProxyAPI `remote` mode parses and validates the whole client JSON instead of rewriting `baseUrl` with grep and sed: non-empty string `apiKey`, existing string `baseUrl`, no duplicate or ambiguous keys, absolute http(s) URL without credentials, query or fragment, normalized final slash. The write is atomic, keeps the mode and owner, follows a symlink, refuses a read-only file, checks the hash first and always removes its temporary file. PowerShell has the same validation with `ConvertTo-Json -Depth 100`, an atomic replace and the original ACL or Unix mode.
- `.gga` is a self-contained profile again instead of a symlink into an adjacent private checkout, so a fresh clone reviews its commits.

### Changed

- `tests/release-gate.sh` is the single gate, run by the new `ci` workflow on pull requests and by the publish job before publication. `publish.yml` pins npm 12.2.3, enables provenance, creates the GitHub Release only after the registry accepted the package and skips a publish when the version already exists.
- ShellCheck is clean on `setup-ai.sh` (16 findings before).

## [4.1.0] - 2026-12-10

### Added

- The `base` module installs `ripgrep`, `fzf` and `shellcheck` on every platform (`apt`, `dnf`, `pacman`, `zypper`, Homebrew, WinGet).
- `CLIPROXYAPI_MODE` selects the optional module's behaviour: `local` (the Compose stack, default), `remote` (only points `~/.pi/agent/cliproxyapi.json` at an existing instance, no Docker and no second stack) or `disabled`.

### Changed

- The module registries and `docs/modules.md` describe the Node.js 22+ minimum instead of a pinned v22, matching the installers' >= 22.19 check.
- The PowerShell dry-run now writes its terminal run summary with `outcome=dry-run`, like Bash.

### Fixed

- Skill verification treats `pi` as a shared-root agent, as the `skills` CLI does, so skills read from `~/.agents/skills` are no longer reported as a warning.
- `.gitattributes` keeps text at LF (`*.bat`/`*.cmd` stay CRLF), and `CONTRIBUTING.md` plus the pull-request template document the contribution policy.

## [4.0.15] - 2026-12-08

### Fixed

- Windows: an existing extras skill junction that already points at the canonical `~/.agents/skills/<skill>` is accepted. `Resolve-Path` does not follow a junction, so every rerun reported a false "Preserving existing conflicting skill link" and failed the `extras` module.

## [4.0.14] - 2026-12-07

### Fixed

- The script version constants in `setup-ai.sh` and `setup-ai.ps1` follow the package version again. 4.0.13 shipped with `SCRIPT_VERSION="4.0.12"`, so the released banner printed `Version: 4.0.12` and every log line recorded `script_version=4.0.12`.
- The publish workflow runs `tests/version-parity.sh` before publishing, so a release that bumps only `package.json` fails the job instead of shipping a self-inconsistent package.

## [4.0.13] - 2026-12-07

### Changed

- The launcher menu now uses gentle-ai's Rose Pine palette, `▸` cursor, and `╔═╗` double border so setup-ai's shell matches gentle-ai's TUI framing and colors.

### Fixed

- Windows: `winget` installs retry with machine scope when an elevated user-scope install fails, so the base module no longer stops on `0x80070003`.
- Windows: an existing Node runtime that already meets the minimum version is accepted instead of reinstalling it.
- Windows: the Node, npm, Git `sh` and tool directories stay on PATH across the session rebuilds the run performs, and are appended rather than prepended so System32's `tar.exe` keeps precedence over Git's GNU `tar` (which read `C:\...` as a remote host and broke the Codex installer).
- Windows: the skills module passes each skill name as its own argument to the skills CLI. PowerShell joined the array into one argument, so the CLI reported `SKILLS_NO_MATCHING_SKILLS` for names the source publishes.
- Windows: the Antigravity installer's `%LOCALAPPDATA%\agy\bin` directory is added to the user PATH before the module verifies `agy`.
- Windows: the gentle-ai pi check runs `pi list` instead of a bare `pi`. pi 1.x opens its TUI and never returns without a terminal, so the check always hit its 120 second timeout on a fresh profile.
- Windows: the gentle-ai configurator refuses a user profile path containing a quote, apostrophe or space, because Git bash drops that character and the install fails with exit 127.
- Windows: en-US and it-IT input languages stay available, so typing keeps working on a machine whose default layout is neither.
- Core and `--all` runs now execute `gentle-ai` after its agent CLIs but before Linux `dotenv`, so `setup_env.sh` can link the package-owned `gentle-ai` skill; `dotenv` remains before LazyVim, extra Pi packages, and Pi workflows.
- Fedora, RHEL, and other unsupported dotenv distributions now log a warning and skip only the upstream dotenv module instead of aborting the full setup; the remaining setup-ai modules continue using their existing package-manager support.
- The Linux `dotenv` module now disables dotenv's independent shared-skill manifest because setup-ai owns canonical shared-skill installation through the `skills` module; selecting `--only dotenv` no longer fails on missing third-party canonical entries.

## [4.0.12] - 2026-12-04

### Fixed

- Linux `dotenv` now skips its competing shared-skill manifest because setup-ai owns canonical shared-skill installation through the `skills` module; `--only dotenv` no longer fails on missing third-party canonical entries.

## [4.0.11] - 2026-12-03

### Fixed

- Reissued the 4.0.10 runtime contents under a new patch version after npm retained an inaccessible staged-version reservation.

### Fixed

- Graphify and LLMLingua now provision the official `uv` runtime when an optional context module is selected on a machine that does not already have it.

## [4.0.9] - 2026-12-03

### Fixed

- Windows launcher and TOON context-tool tests now use native Windows command execution instead of spawning `.cmd` shims directly, so the published package test suite passes on Windows.

## [4.0.8] - 2026-12-03

### Fixed

- Dry-run planning no longer reports a false `gentle-ai` installer read-back failure after the installer download is only planned.

## [4.0.7] - 2026-12-03

### Fixed

- Dry-run planning no longer reports false installer or package read-back failures for `pi`, `pi-workflows`, `herdr`, `codex`, or `antigravity`; a pre-install Node.js version below the post-install minimum is reported as pending instead of fatal.

## [4.0.6] - 2026-11-07

### Removed

- The `sqz` module. It never installed anything: it required an existing `sqz` binary and accepted only the exact string `sqz 1.9.0`, and no `sqz` package exists in the npm registry, so the module could only fail on a machine that did not already have that binary. Registered module order, descriptions, optional set, launcher entry, docs and tests are updated together.

## [4.0.5] - 2026-10-30

### Fixed

- Windows now mirrors the Bash dotenv workflow path: `Mod-PiWorkflows` installs and version-verifies `pi-extensible-workflows` inside the dotenv extensions directory, the transient-rename retry probe covers that root too, and `Link-DotenvWorkflowExtensions` repoints a stale extension or barrel symlink instead of leaving it in place (`tests/powershell-dotenv-workflows.ps1`). Native Windows runtime verification is pending.

## [4.0.4] - 2026-10-30

### Changed

- The launcher menu frame now follows the terminal width (`clamp(18, 70, columns - 3)`) and centres its title from the title length, so the box stays closed in narrow panes instead of losing its right border; preset rows show how many modules each preset installs, and the action rows use ASCII marks so legacy console fonts render them. No installer or module behavior changed.

## [4.0.3] - 2026-10-19

### Fixed

- Reissued the 4.0.2 runtime contents under a new patch version after npm retained an inaccessible staged-version reservation for 4.0.2.
- Added a dependency-free `npm test` entrypoint and shipped its tests in the package for artifact-level verification.

## [4.0.2] - 2026-10-19

### Added

- Added a cross-platform `Gentle AI` installer preset selecting only `base`, `node`, `pi`, `pi-workflows`, and `gentle-ai`, with matching Node, Bash, PowerShell, and parity coverage ([#143](https://github.com/darkrei08/setup-ai/issues/143)).

### Documentation

- Documented the preset and recorded that role allowlists, bounded concurrency, and provider/model context-token safeguards remain runtime requirements of `pi-extensible-workflows` tracked by #143.

### Fixed

- PowerShell JSONL records now match bash for the same event. `step_expected` logs the observed native exit code in `rc` and `err` instead of a hardcoded `0`, and every `Write-Log ERROR` site passes a non-zero return code so it carries the `err` object that the bash record already had (`install_missing`, `version_mismatch`, `pi_enable_failed`, and the rest). Windows runtime verification is pending ([#84](https://github.com/darkrei08/setup-ai/issues/84)).
- `setup-ai.sh` opencode module now approves and rebuilds opencode-ai's blocked npm 12 postinstall and fails unless `opencode --version` exits 0, matching `setup-ai.ps1` ([#57](https://github.com/darkrei08/setup-ai/issues/57)).

### Changed

- Replaced the optional `tuxevil-rotator` module with `cliproxyapi`, which seeds generic example templates (local files or your own private Git store), then validates and starts the CLIProxyAPI + CPA Usage Keeper Compose stack without creating credentials, overwriting files, or recreating containers started from another directory.

- Skill installs now come from one declarative registry in Bash and PowerShell, and extras skills can be chosen one by one with `--extras` / `-Extras` and the launcher menu.
- The Node launcher menu is now progressive (preset, optional category drill-down, summary) and redraws in place instead of reprinting the banner on every keypress ([#44](https://github.com/darkrei08/setup-ai/issues/44)).
- JSONL records now use compact keys and structured failure metadata. This is a breaking change for consumers of the old field names ([#81](https://github.com/darkrei08/setup-ai/issues/81)).

## [4.0.0]

### Added

- Added the `ai-memory` module for the `ai-memory-kit` CLI and templates.
- The opt-in `extras` module runs HyperFrames' non-interactive core skills update, keeps Impeccable hook-free, installs `typescript-express-starter` and `@alibaba-group/open-code-review` globally with exact `package.json` identity checks, and installs the CLI-Anything Pi extension pinned to `34f519533bc175d2fe287ab8316b0dd99bb9cc43` without overwriting an unverified target. Only items this run installs get a `.setup-ai-owned` marker; `--uninstall` removes an extras item only when that exact marker (and, for packages, the package name) matches, and the CLI-Anything directory additionally needs `--purge`. setup-ai never runs Open Code Review or configures a provider for it. Mirrored in `setup-ai.ps1` ([#98](https://github.com/darkrei08/setup-ai/issues/98)).

### Changed

- Updated LazyVim to install the official Neovim x86_64 tarball and aligned agent installation updates across platforms.

### Fixed

- Repaired stale `@juicesharp/rpiv-ask-user-question` registrations that conflict with `gentle-pi`, while preserving valid neighboring settings.

## [3.6.5] - 2026-09-19

### Fixed

- A failed `gentle-ai install` no longer leaves the harmful `GENTLE_PI_QUIET_TOOLS=0` switch behind. The quiet-tools repair ran only after the install steps, so the very failure it should survive skipped it and left the user's shell profile worse than before the run. It now also runs at the top of the module; the call before the startup check stays, because `pi install npm:gentle-pi` rewrites the package entry into the form that re-registers the colliding extensions ([#61](https://github.com/darkrei08/setup-ai/issues/61)).
- The `gentle-ai` configurator receives a GitHub token. It downloads the engram binary through the API as an anonymous client, which is the same 60-requests-per-hour-per-IP quota that already broke the dotenv release download and opencode's vendor installer; on 403 the module aborted with `download engram binary: fetch latest engram version: GitHub API returned HTTP 403`. The token is exported around the call and restored afterwards, never passed as an argument, because `run_cmd` logs its argv into the human and JSONL logs ([#60](https://github.com/darkrei08/setup-ai/issues/60)).

### Documentation

- `docs/rdd-review-troubleshooting.md` and `AGENTS.md` now state that branches must not be created or switched while an RDD review is negotiating: the target is a snapshot of the live workspace, and a checkout in that window makes every `start` reconcile to `mutation_outcome: unknown` and then fail with `stale_target_identity` ([#12](https://github.com/darkrei08/setup-ai/issues/12)).

## [3.6.4] - 2026-09-19

### Fixed

- The rotator fix in 3.6.3 read the run-side `rotator-gateway.log`, which only holds the detached start attempt and did not even exist on the LXC. `No accounts configured` is written by `tuxevil-rotator` itself to `~/.tuxevil-rotator/gateway.log` (the file the Pi extension names in its own warning), so both logs are searched now and a missing one is not an error. The closing summary prints the login step accordingly ([#73](https://github.com/darkrei08/setup-ai/issues/73)).

## [3.6.3] - 2026-09-19

### Fixed

- The `rotator` module no longer reports success while the gateway cannot start. A machine with no Antigravity account makes `tuxevil-rotator` exit immediately, so port 51200 never opens and the module's 10s probe could only observe "no answer". It now reads the gateway log, logs `rotator accounts_missing` and queues an actionable line that the closing summary prints as `Then : …`, naming the interactive `tuxevil-rotator login`, the Google OAuth URL it prints, the browser callback it waits for on `localhost:51121`, and the following `status` and `start` steps. The same behaviour is mirrored in PowerShell ([#73](https://github.com/darkrei08/setup-ai/issues/73)).

## [3.6.2] - 2026-09-19

### Fixed

- The agent CLIs are installed before the tool that configures them. `gentle-ai` sat three modules ahead of `opencode`, and its installer refuses to finish when the OpenCode runtime is absent (`install OpenCode Gentle Logo plugin: OpenCode runtime version unavailable or unsupported`), which failed `--all` at module 12 of 17 on a fresh Debian 13 LXC and skipped the agent CLIs it was waiting for. `MODULE_ORDER`, the PowerShell `$ModuleOrder` and the launcher's mirrored list now put `codex`, `antigravity` and `opencode` first ([#69](https://github.com/darkrei08/setup-ai/issues/69)).
- `opencode` installs on a machine whose anonymous GitHub API quota is spent. Its vendor installer resolves the release through an unauthenticated API call and exits with `Failed to fetch version information` when that request is rate-limited, which failed the module and the run. setup-ai now resolves the version itself with a token (`GITHUB_TOKEN`, otherwise `gh auth token`) and passes `--version` to the installer, and falls back to the npm registry (`npm install -g opencode-ai`, with `--allow-scripts=opencode-ai` on npm 12+) when there is no token or when that path fails. `cockpit`'s release lookup uses the same token, on Unix and on Windows ([#68](https://github.com/darkrei08/setup-ai/issues/68)).
- `--dry-run` for `opencode` and `cockpit` writes no file and no longer reports a false warning when a lookup was only planned.

## [3.6.1] - 2026-09-19

### Fixed

- An unattended install no longer aborts in the skills step. Every `npx skills add` call in `mod_ee` and `mod_skills` redirects stdin from `/dev/null`, because the CLI opens a readline interface on fd 0 and dies with `EBADF: bad file descriptor, read` whenever there is no usable stdin (`nohup`, CI, `ssh -T`, a script). Reproduced in a Debian 13 LXC, where a `nohup npx @darkrei08/setup-ai --all --yes` run stopped after 24s at the dotenv module with `failed_step=bash .../dotenv/setup_env.sh` ([#62](https://github.com/darkrei08/setup-ai/issues/62)).
- `mod_dotenv` sets `SETUP_AI_SKIP_SKILLS=1` when the `ee` or `skills` module runs in the same pass, which is the contract `dotenv/setup_env.sh` documents. The shared skill stack is installed for every detected agent once instead of twice, and `--only dotenv` still installs it through dotenv. The sibling fix in the dotenv repository covers seven more `npx skills` calls ([dotenv#18](https://github.com/darkrei08/dotenv/issues/18)).
- The npm 12 install-script policy survives a pi rewrite. `npm install-scripts approve` records the approval in `package.json`'s `allowScripts` field, which pi owns and rewrites on `pi install` / `pi update --extensions`; the policy is now written as `allow-scripts=gentle-pi,node-pty,pi-tool-display` into the Pi npm root `.npmrc`, next to the existing `allow-remote`/`allow-git` opt-ins, with the same append-only write and read-back verification. Without it a machine can report a clean install while gentle-pi's postinstall never ran, leaving the package-local review binary absent and the advisories that pi-tool-display's postinstall patches still open ([#63](https://github.com/darkrei08/setup-ai/issues/63)).

### Changed

- The Debian/Ubuntu `base` module upgrades the installed packages before installing anything else (non-interactive, `-o Dpkg::Options::=--force-confold`, so a debconf or conffile prompt cannot stall the run and local conffile edits survive), bootstraps `nala` with apt-get, and then performs the bulk install through `nala install`. The package list gains `x11-apps`, `gedit`, `pulseaudio-utils`, `mesa-utils`, `rsync` and `sudo`. The other package managers and the Windows base set are unchanged ([#64](https://github.com/darkrei08/setup-ai/issues/64)).

## [3.6.0] - 2026-09-18

### Added

- `--dry-run`: reports the whole plan and installs nothing. Mutations routed through the command choke points plus every direct file writer report `would run` / `would do`, no sudo or secret prompt is reached, and the run ends with an explicit `nothing was installed, nothing was written` summary.
- `--uninstall [--yes] [--purge] [--only <csv>]`: one declared catalog of what the suite owns, with one generic remover per item kind instead of a function per module. `--yes` is required, destructive entries additionally need `--purge`, and `~/.pi/agent` (including `auth.json` and `sessions/`) is refused by a guard that compares both the literal and the resolved path.
- A Pi startup acceptance check: after the gentle-ai repair the installer runs `PI_OFFLINE=1 pi </dev/null` under a bounded timeout and fails the module with the first diagnostic when pi cannot load its extensions, instead of reporting success on a machine where `pi` aborts.
- `tests/pi-startup-check.sh`, the acceptance harness for that check (11 checks, no model call, no network), and `bin/check-workflow-retry-marker.mjs`, which fails when the retry-marker assertion or its call site is dropped.

### Fixed

- The installer no longer persists `GENTLE_PI_QUIET_TOOLS=0`, and it repairs the `npm:gentle-pi` entry into the object form excluding `-extensions/quiet-tools.ts` and `-extensions/pi-pretty.ts`. Both registrants collide with `npm:pi-tool-display` on the built-in tool names, and pi aborts with `Tool "read" conflicts`.
- The effective Pi config directory is resolved from `PI_CODING_AGENT_DIR` in every consumer instead of being rebuilt from `$HOME`: two PowerShell sites verified a directory the installer never created, and `$SkillAgentRoots`/`$piSettings` now follow the same resolution as the Bash siblings.
- The rotator module refuses to install `tuxevil-rotator` below Node 20 in **both** shells, instead of installing a gateway that crashes at startup with `ReferenceError: File is not defined` and reporting success.
- `base` no longer requests `github-cli` when another package already provides `gh`.
- `skills` and `ee` report the shared skills root at INFO for codex, instead of one `skill_not_copied_to_agent_root` WARN per agent and skill.
- Documented how to read the install log and the real live Pi config path, `~/.pi/agent/settings.json`, including the leftover symlink claim the README still carried.
- `TMP_DIR` was assigned twice, so `cleanup` removed only the second directory and the first leaked on every run; under `--dry-run` that leaked the log directory as well, because `LOG_DIR` derives from the first value.

### Changed

- The local patched workflow build is gone. The published `pi-extensible-workflows` already ships the transient-rename retry, so the module installs the published release and asserts the `renameWithRetry` marker against the loaded artifact, with a WARN plus remedy when it is missing. A local build from a checkout could not produce a better artifact than the published release.
- `--list`, the Windows refusal for the lifecycle flags, and the launcher are documented and keep all four version locations and the module registries in step.

### Removed

- `PI_WORKFLOWS_SOURCE_DIR`, `PI_WORKFLOWS_FIX_REF` (its default ref existed on no remote), `PI_WORKFLOWS_REMOTE`, `install_patched_pi_workflows`/`Install-PatchedPiWorkflows`, their rollback helpers, the Git-Bash relay bridge and the now-callerless modes of `assert_pi_package_registered`/`Assert-PiPackageRegistered`.

### Known

- `-DryRun` and `-Uninstall` are refused on Windows with exit 2 rather than silently doing nothing; the Windows implementation is still to be written.

## [3.5.2] - 2026-09-15

### Fixed

- Fixed stdout/stderr capture so command warnings remain visible without corrupting captured values.
- Approved and rebuilt `gentle-pi` immediately after installation for npm 12.
- Removed redundant npm-root marker setup where the existing remote-source helper already creates it.
- Forwarded unattended flags for `--all`, tightened cross-OS Pi registration checks, and hardened Windows task/path verification.

## [3.5.1] - 2026-09-15

### Fixed

- **An interrupted run no longer reports success**
  ([#58](https://github.com/darkrei08/setup-ai/issues/58)). `setup-ai.sh` traps
  `HUP`/`INT`/`TERM`, reports `outcome=interrupted` with
  `interrupted=true;signal=<name>`, marks the in-flight module failed and exits
  `128+signal`. `setup-ai.ps1` records Ctrl+C through a .NET SIGINT handler and
  produces the same summary with exit code 130.
- **`-Only <single module>` runs again on Windows.** `$selected.Count` threw under
  `Set-StrictMode` when the selection resolved to one module; it is
  `@($selected).Count` now.
- **The npm publish workflow works with trusted publishing.** It installs the npm
  that supports the OIDC exchange (>= 11.5.1) and skips provenance while the
  repository is private, which npm rejects with 422.

## [3.5.0] - 2026-09-15

### Added

- **npm publishing through GitHub Actions.** `.github/workflows/publish.yml` publishes a
  version tag to npm with trusted publishing (OIDC) and provenance, so a release never
  depends on a local npm login.

### Fixed

- **`--yes` / `-Yes` is now truly unattended**
  ([#54](https://github.com/darkrei08/setup-ai/issues/54)). It selects the non-interactive
  vendor path in both scripts: gentle-ai installs over its detected agents instead of the
  TTY selector, the pi installer runs detached from the controlling terminal (`setsid`,
  with a `python3` fallback where `setsid` is absent; a child PowerShell with an empty
  stdin pipe on Windows) so its keypress menu takes the no-TTY default, and codex runs
  with `CODEX_NON_INTERACTIVE=1`.
- **The launcher refuses unknown flags** instead of silently opening the module menu, and
  `--verbose` / `-v` runs the core set unattended.
- **WSL runs stay Linux-native**
  ([#55](https://github.com/darkrei08/setup-ai/issues/55)). When `setup-ai.sh` runs under
  WSL, the preflight removes every `/mnt/*` PATH entry (verified by readback) and refuses
  a `HOME` on the Windows filesystem, so a WSL install can no longer resolve the Windows
  `node`/`npm`/`pi` or write to the Windows profile.

## 3.4.4

- Stream command output live so package installs and sudo prompts are visible.
- Add clearer module progress banners and a spaced module-selection menu.

Issue and PR tracking (open vs. closed) lives in the GitHub
[issues](https://github.com/darkrei08/setup-ai/issues) and
[pull requests](https://github.com/darkrei08/setup-ai/pulls).

## [3.4.3] - 2026-09-15

### Fixed

- **ai-memory-kit release downloads.** Patch existing dotenv checkouts that use
  GitHub's branch-only codeload URL with a tagged `AIMEM_REF`, which caused a 404.

### Added

- **Verbose terminal output.** `--verbose` / `-v` renders spaced event blocks and
  indents child-command output while preserving the human and JSONL log artifacts.

## [3.4.2] - 2026-09-14

### Changed

- **Documentation split into focused pages.** The README is now a short overview with a
  `Documentation` index that links each section; the install matrix, the module reference,
  the logs, OpenCode Go and a new troubleshooting page live under `docs/`, which is now
  published (`package.json#files`). Fixes
  [#43](https://github.com/darkrei08/setup-ai/issues/43).

### Fixed

- **`docs/modules.md` matched to the code.** The `gentle-ai` module *executes*
  `gentle-ai install --scope global --agents <detected>` in non-interactive runs (it does
  not just log the command), and the `rotator` module logs `INFO service_skipped`, not a
  `WARN`, when the machine offers neither a unit nor a task.
- **`base` installs a clipboard backend on Linux.** `wl-clipboard` (Wayland) and
  `xclip` (X11) were missing, so `Ctrl+V` in `pi` attached nothing. Fixes
  [#51](https://github.com/darkrei08/setup-ai/issues/51).
- **`gentle-ai` persists `GENTLE_PI_QUIET_TOOLS=0` instead of only warning.**
  With `pi-hashline-edit-pro` installed, `pi` aborted at startup in any shell
  that had not sourced an rc file; the module now writes the switch to the shell
  rc files and `~/.config/environment.d/50-gentle-pi.conf` and logs
  `quiet_tools_disabled`. Fixes
  [#52](https://github.com/darkrei08/setup-ai/issues/52).

## [3.4.1] - 2026-09-14

### Changed

- **`dotenv` defaults to the `darkrei08/dotenv` fork and now runs before `pi-packages`.**
  The fork's `setup_env.sh` detects Arch/Omarchy vs. Debian instead of hardcoding
  `apt-get`, so the module can succeed on both. Running `dotenv` before
  `pi-packages` means the first run installs the manifest into the symlinked
  dotenv config instead of a directory `sync_pi` replaces later. Override the
  clone source with `DOTENV_REPO`. Fixes
  [#40](https://github.com/darkrei08/setup-ai/issues/40).

### Fixed

- **`opencode` resolves its install dir after the remote installer.** The
  installer appends `$HOME/.opencode/bin` to the shell rc only, so the
  non-interactive run could not see the binary and the module failed with
  `missing_command` (127), aborting the whole run. Fixes
  [#38](https://github.com/darkrei08/setup-ai/issues/38).
- **`gentle-ai` warns when a shadowing extension is installed.** `pi` aborts at
  startup when another extension registers the same `read`/`edit` tools as
  gentle-pi quiet-tools; the module now names the package and the
  `GENTLE_PI_QUIET_TOOLS=0` escape hatch. Partial fix for
  [#41](https://github.com/darkrei08/setup-ai/issues/41).

## [3.4.0] - 2026-09-14

### Added

- **Machine-readable run summary.** Every run now ends with one `run_summary` JSONL record
  and every executed step adds a `step_result` record: run id, outcome, started/ended
  timestamps, duration, per-module outcome with the failing step and its return code, and
  step counts. A failed run writes it too - the bash side does it from the exit trap,
  which also covers the failure paths that `exit` directly - the engineering report ends
  with the same summary, and both scripts emit the same fields in the same order. Existing
  event names and payloads are unchanged. See the README `Logs` section. Implements
  [#10](https://github.com/darkrei08/setup-ai/issues/10).
- **`rotator` module: the gateway is started, not just installed.** The module keeps a
  `systemd --user` unit (Linux) or a logon scheduled task (Windows) so the gateway
  survives a reboot, starts `tuxevil-rotator` in the background only when nothing answers
  on port 51200, and proves that start with a bounded re-probe before reporting it. A
  machine with neither mechanism still gets a detached process and a `WARN`, never a
  failed install.
- **`rotator` module: the Windows task supervises the gateway.** The task now also carries a
  five-minute repeating trigger, with `-MultipleInstances IgnoreNew` so a tick is skipped while
  the gateway it started is still running and `-ExecutionTimeLimit 0` so the scheduler never
  kills a long-running one. Each tick checks the port before it starts anything, so a gateway
  owned by a session or by the detached fallback is not doubled, and a gateway that dies comes
  back without waiting for the next logon, the next `setup-ai` run, or the next Pi session.
  Linux already restarts through the unit's `Restart=on-failure`/`RestartSec=5` and needs no
  code change.
- **`rotator` module: Linux detection verified across distributions.** The apt/dnf/pacman/
  zypper families and their derivatives resolve through `ID_LIKE`, including CachyOS ->
  pacman; a distribution the installer cannot map still fails closed at preflight with
  `unsupported_distribution`.
- **`pi` npm 12 install-script approval.** npm 12 blocks a dependency's install
  scripts until that package is explicitly approved, and `pi install` runs a plain
  `npm install` with no post-processing, so gentle-pi's postinstall was silently
  skipped on a fresh machine. The installer now approves and rebuilds the packages it
  depends on, and verifies the result. See `docs/pi-extensions.md`.
- **Native RDD review troubleshooting note.** Documents the `start` failure that
  reconciles to `status: blocked` / `outcome: native-mutation-status-reconciled` /
  `mutation_outcome: unknown` with a clean authority store, the read-only commands that
  prove the store is untouched, the one verified candidate cause (the provider's pinned
  package-local reviewer binary is not installed), the hypotheses ruled out, and the two
  continuations. See `docs/rdd-review-troubleshooting.md`.

### Fixed

- **`rotator` module: the gateway restart loop is bounded.** The `systemd --user` unit
  carried `Restart=on-failure` with no start limit, so a machine with no account logged in
  (the state the module documents and expects) respawned `tuxevil-rotator` every 5s forever:
  measured at 8 starts per minute, ~1.6-3.5s CPU and ~43-53MB per attempt, with the unit
  enabled at boot. The unit now carries `StartLimitIntervalSec=300` and `StartLimitBurst=5`,
  and the module clears the resulting `failed` state with `systemctl --user reset-failed`
  before starting, so a unit that burned through its burst is still startable after
  `tuxevil-rotator login`.
- **`opencode` module: the `opencode-pi` Pi extension could not spawn the CLI on Windows.**
  The extension runs `child_process.spawn("opencode")` with no shell, so the npm `.cmd`/`.ps1`
  shims in `%APPDATA%\npm` are not executable for it: every Pi session warned
  `spawn opencode ENOENT` while `opencode --version` worked in a terminal. The module now probes
  that no-shell spawn, resolves the packaged `node_modules/opencode-ai/bin/opencode.exe` behind
  the shim, and persists `OPENCODE_PI_BIN` for the current user (idempotent: an already
  spawnable launcher is kept and a re-run writes the same value, and a re-run on an install
  that already spawns writes nothing). On Linux/macOS the same probe verifies the PATH entry
  instead of assuming it.
- **`rotator` module: the cockpit-sync Pi extension source was uninstallable.** It
  passed `github:darkrei08/pi-cockpit-tools-sync`, which `pi install` resolves as a local
  path (`Path does not exist: <cwd>/github:darkrei08/pi-cockpit-tools-sync`). The accepted
  form is `git:github.com/darkrei08/pi-cockpit-tools-sync`, and the readback checks that
  source instead of a string an earlier run may have left in settings.
- **`pi` install-script approval is verified, not assumed.** The rebuild of a present
  package is no longer an optional step, so a blocked postinstall that fails now fails
  the run; an unreadable npm state fails closed instead of continuing on a warning; and
  the load-bearing `gentle-pi` review binary is read back from disk after the rebuild.
- **`pi` install-script approval survives a package update.** Approving with npm's
  default `allow-scripts-pin=true` wrote `gentle-pi@<version>`, so the next `pi update
  --extensions` moved the package onto a version that no longer matched the entry: the
  postinstall was re-blocked, the package-local `gentle-ai` review binary disappeared, and
  every pi session rendered `Receipt-driven development: unknown` (and could not start a
  native review) until setup-ai ran again. Approval is now name-only
  (`--no-allow-scripts-pin`), which covers the versions pi installs later, and npm converts
  an existing pin into the name-only entry. Closes
  [#26](https://github.com/darkrei08/setup-ai/issues/26).

## [3.3.2] - 2026-09-12

### Added

- **`pi-packages` module: declarative Pi extension injection.** Closes
  [#18](https://github.com/darkrei08/setup-ai/issues/18) (partly). A manifest
  (`pi-packages.txt`) lists the extra Pi packages a machine needs, one source per
  line (`npm:<pkg>[@<version>]`, `git:<host>/<owner>/<repo>[@<ref>]`, or a local
  path). It is resolved from `PI_PACKAGES_FILE`, then `<pi agent dir>/pi-packages.txt`
  (the dotenv/config repo, since `~/.pi/agent` is normally a symlink into it), then
  the installer directory; nothing found installs nothing. Every entry is verified
  by reading `pi`'s own `settings.json` back, and `pi-extensible-workflows` is
  skipped because the `pi-workflows` module owns it. See `docs/pi-extensions.md`
  and `pi-packages.example.txt`.

### Fixed

- **npm 12 `EALLOWREMOTE` broke `pi install` and `pi update --extensions`.** Closes
  [#18](https://github.com/darkrei08/setup-ai/issues/18). npm 12 defaults
  `allow-remote=none`, so any managed install that resolves a URL/tarball
  dependency aborted. setup-ai now writes `allow-remote=all` (append-only, only for
  npm >= 12) into the `.npmrc` of each npm root Pi installs into —
  `~/.pi/agent/npm` (the prefix `pi` passes) and the `extensions` / dotenv
  extension roots — and verifies the file by reading it back. Never written
  globally.

- **`EPERM` on workflow state writes (Windows/WSL).** Closes
  [#18](https://github.com/darkrei08/setup-ai/issues/18) (partly). The published
  `pi-extensible-workflows` writes `state.json` as a bare `write(.tmp)` + `rename()`
  with no retry, so a transient lock fails the run. The `pi-workflows` module now
  builds the patched local checkout (`PI_WORKFLOWS_SOURCE_DIR`, fix ref
  `PI_WORKFLOWS_FIX_REF`) and installs it into both Pi roots, proving the retry in
  the source, in the built artifact and in the installed artifact. It never pushes,
  publishes, or switches the branch of a checkout the user owns; when the patch
  cannot be produced it reports `patched_build_unavailable` and keeps the published
  release. Windows uses a detected Git Bash for the POSIX-only core build script.
  Two defects found by running the installer on a real machine are covered by tests:
  `npm install` now runs **only** in directories with a local `package.json` (a root
  without a manifest is skipped with `root_not_npm_project`, because npm otherwise walks
  up and rewrites an ancestor project's manifest — observed rewriting
  `<dotenv>/pi/agent/package.json` and creating ~169 MB of `node_modules` there), and the
  swap of the published package for the patched build is now performed **after** every
  failure-prone step and rolls back when it fails, so the environment is never left
  without a registered workflow package.

- **The bash package readback could never match, so `pi-packages` and the patched
  workflow both aborted.** Closes
  [#19](https://github.com/darkrei08/setup-ai/issues/19). The bash verifier reduced every
  source to its basename, and the embedded Node helper then resolved that basename as a
  local path, so no `npm:`/`git:` source could equal pi's recorded entry: the first
  manifest line failed with `package_not_registered`, the swap rolled back on its own
  post-install check, and the rollback's restored-state check reached `exit 1` even when
  the published release had actually come back. Both sides now compare the same full
  identity against the agent directory, a leading `~` is expanded in both
  implementations, and the dead basename helper is gone.

  Five more defects around the same invariant (prove what was installed, fail closed
  when that proof is unavailable, keep both platform scripts interchangeable) are fixed
  with it: the published install in `mod_pi_workflows` is now read back on bash too, as
  the PowerShell sibling already did; a managed root that carries the package without its
  entry point fails closed instead of being skipped; a PowerShell rollback that cannot
  read a root's `package.json` sets the rollback-failure latch instead of throwing past
  it and degrading to an unproven published release; a rerun with the local source
  already registered converges instead of rolling back forever; and the
  `pushd`/`Push-Location` calls before every `npm install` are now checked, so a failed
  directory change can no longer make npm write into an unrelated project.

- **The skill verification failed for every agent the upstream CLI does not copy into.**
  `npx skills add --global` installs into `${HOME}/.agents/skills` and copies into an agent's own
  config directory only when it supports that agent, so the Codex-only special case added for
  [#8](https://github.com/darkrei08/setup-ai/issues/8) broke the next agent instead of fixing the
  class: a full install on Windows stopped at `ee` with "engineering-excellence SKILL.md missing
  for targeted agent 'opencode'", and then at `skills` with the same message for `gemini-cli`,
  after the CLI had installed both skills and reported where they went. Both platform scripts now
  accept the shared root for every detected agent, next to that agent's own directory, and report
  a WARN naming each agent whose own directory the CLI skipped, so a shared artifact never stands
  silently in for a per-agent copy.

## [3.3.1] - 2026-09-12

### Fixed

- **Linux dotenv symlink-safe scans.** Closes [#16](https://github.com/darkrei08/setup-ai/issues/16).
  The compatibility probes no longer follow dangling symlinks in an existing
  `vekexasia/dotenv` checkout, so installation reaches `setup_env.sh` as expected.

## [3.3.0] - 2026-09-12

### Added
- **Optional `rotator` module.** Closes [#14](https://github.com/darkrei08/setup-ai/issues/14).
  Detects cockpit-tools data markers, probes the local tuxevil-rotator gateway, installs
  the multi-account `tuxevil-rotator` CLI idempotently, and installs the
  `pi-cockpit-tools-sync` Pi extension when Pi is available. Login, import, and start
  remain explicit user actions; setup-ai never writes tokens, auth.json, or provider
  configuration.

### Fixed
- **Codex skills verification.** Closes [#8](https://github.com/darkrei08/setup-ai/issues/8).
  `skills add --global --agent codex` exits `0` and really installs the skill, but to the
  shared `~/.agents/skills/` directory, not the `~/.codex/skills/` path the post-install gate
  asserted — so the `ee`/`skills` modules failed with a false `module_failed`. The gate now
  verifies each agent against a set of candidate skill roots (codex: `~/.codex/skills` **or**
  `~/.agents/skills`) in both `setup-ai.sh` and `setup-ai.ps1`, and still fails loudly when the
  skill is present in none of them.

## [3.2.0] - 2026-09-10

### Added
- **`gentle-ai` module (cross-OS).** Closes [#6](https://github.com/darkrei08/setup-ai/issues/6).
  Reinstates the gentle-ai / `gga` ecosystem configurator (removed from the 3.1.0
  module set) across `setup-ai.sh`, `setup-ai.ps1` and `bin/setup-ai.mjs`. The
  module installs the CLI via each OS's official method, then runs
  `gentle-ai install` — gentle-ai's own **interactive per-agent/per-IDE selector**
  (Pi, Claude Code, Cursor, Codex, ...) that also wires each selected agent's
  **MCP** servers so the tools show up under `/mcp`. For pi it additionally
  installs the first-class `gentle-pi` harness and `pi-mcp-adapter`, then verifies
  `gentle-pi` is registered in pi's `settings.json`. The interactive selector runs
  only with a real TTY; non-interactive/CI runs log the exact command instead of
  hanging. A quality gate verifies the binary is on PATH and gentle-pi is
  registered. Idempotent and safe to re-run.

## [3.1.0] - 2026-09-10

### Added
- **`skills` module (cross-OS).** Closes [#2](https://github.com/darkrei08/setup-ai/issues/2).
  Installs vekexasia/dotenv's agent-skill stack on
  **every OS** via `npx skills add` — previously these skills only landed on Linux
  through the Linux-only `dotenv` delegation. Skills: `herdr` (herdrdev/herdr);
  `triage grill-me grilling wayfinder domain-modeling prototype research`
  (mattpocock/skills); `typescript-advanced` (pedronauck/skills); `show-me`
  (humanlayer/skills). Installed for every detected agent; `skills add --copy` is
  idempotent so it is safe alongside the Linux `dotenv` run. Mirrored across
  `setup-ai.sh`, `setup-ai.ps1`, and `bin/setup-ai.mjs`, with a post-install
  verification gate that checks each skill's `SKILL.md` in the pi skills dir.
- **Bilingual pi-workflows guide** (`docs/pi-workflows-guide.md`, IT/EN). Closes
  [#3](https://github.com/darkrei08/setup-ai/issues/3): install,
  optional `@piewf/*` packages, Herdr extension vs. terminal binary, `/workflow`
  picker vs. `workflow` tool, foreground/background, run IDs, settings, model
  selection, roles/aliases, Neovim boundary, OS notes, troubleshooting.

### Changed
- README: new **pi workflows** section linking the guide; documented the new
  `skills` module and clarified the PowerShell 7.3+ requirement.

### Fixed
- Carried forward the 3.0.6 installer hardening (Node ≥ 22.19 guard extracted to a
  reusable check, exact-path install verification, PowerShell failure surfacing).

### Known issues
- **Windows `EPERM` on `state.json` rename** affects both the pi-extensible-workflows
  runtime and the Gentle RDD native review
  ([#1](https://github.com/darkrei08/setup-ai/issues/1)). Root cause is an unretried
  temp-file→rename in the workflow runtime; workaround is a Defender exclusion
  (elevated) or serialized/retried runs.

## [3.0.6] - unreleased on npm (git only)

### Fixed
- npm local/version verification in `setup-ai.sh` / `setup-ai.ps1`; exit-code,
  path, and install-result checks hardened; `AGENTS.md` review rules added; `.gga`
  configured with `PROVIDER=codex`.

## [3.0.4] - prior

### Changed
- Version realignment (npm 3.0.3 frozen); README leads with the npm package to
  avoid `EALLOWGIT` on `github:` installs; header versions synced.

### Fixed
- `fix(engram)`: stop duplicate `gentle-engram`; `pi-engram init` is the sole source.
- `fix(launcher)`: never exit silently; robust menu fallback + UTF-8 on Windows.
- `fix(ee)`: use skills-CLI agent names (`claude-code`, `gemini-cli`) + add
  `codex`/`opencode`.
- `fix(installer)`: unblock nvm on Linux and PATH on Windows.

## [3.0.0] - initial v3

### Added
- v3 cross-OS modular installer (`setup-ai.sh`, `setup-ai.ps1`) + zero-dep npx
  launcher (`bin/setup-ai.mjs`).

[3.3.2]: https://github.com/darkrei08/setup-ai/releases/tag/v3.3.2
[3.3.1]: https://github.com/darkrei08/setup-ai/releases/tag/v3.3.1
[3.1.0]: https://github.com/darkrei08/setup-ai/releases/tag/v3.1.0
