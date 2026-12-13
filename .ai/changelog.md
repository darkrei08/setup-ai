# Change & refactor log

## 2026-12-13 — Windows dotenv config sync (#235)

`Mod-Dotenv` in `setup-ai.ps1` is no longer a no-op: it clones (or reuses) the pi-dotenv checkout at `$DotenvDir`, then syncs `settings.json`, `pi-packages.txt`, and `extensions/*/config.json` from `pi/agent/` into `~/.pi/agent/`, backing up overwritten files as `<name>.bak.<run-id>` and logging `already_in_sync` when nothing changed. Credentials files such as `ha.json` are never copied. The Linux `setup_env.sh` path is unchanged; module descriptions and the Windows uninstall inventory were updated for the new behavior. Covered by `tests/powershell-dotenv-config-sync.ps1` in the pwsh container row; native Windows host verification is still pending CI (`windows-latest`).

## 2026-12-13 — Remove unused PowerShell remote-script wrappers

Removed the uncalled `Invoke-RemoteScript` and `Invoke-RemoteScriptNoPrompt` wrappers from `setup-ai.ps1`. All installer call sites already use the checksum-verified `Install-PinnedRemoteScript` helper; behavior and cross-platform module registries are unchanged. Focused syntax, parity, resilience, shellcheck, and PowerShell tests passed. The Bash container gates remain blocked by the pre-existing `opencode-postinstall.sh` fixture failures; the PowerShell container row passed.

## 2026-12-11 — Docs/status hygiene (#157) and 4.1.1 publication state

npm `latest` is 4.1.1 and public (dist-tags verified 2026-12-11); `main` is `8ebd81d`, `dev` is `78c0a78` including #173/#174, merges #181-#185, and #192. Finished `odd/tasks/` files moved to `odd/archive/` with status headers; `port-forwarding-test-hosts.md` stays open as blocked (D3 transferred to #194, native CI on `windows-latest`/`macos-latest` exists since #173). Registry-install certification of v4.1.1 remains NOT recorded. See `CHANGELOG.md` [Unreleased].

## 2026-12-07 — Windows live verification and the defects it exposed

Ran the candidate on a Windows 11 VM with a clean local profile instead of a dry run.
Core finished 18/18 modules (41 steps verified) and `--all` finished 26/26 (100 installed);
the Linux container matrix stayed green on all seven rows. The live path exposed defects
no unit test could catch: `winget` needed a machine-scope retry under elevation, an existing
Node runtime was reinstalled instead of accepted, PATH lost the npm and Git `sh` directories
at every session rebuild, prepending tool directories put Git's GNU `tar` ahead of System32's,
PowerShell passed the skill list to the skills CLI as a single argument, the Antigravity
installer's `agy` directory was never added to PATH, the pi settings check timed out because
pi 1.x opens its TUI without a terminal, and a quote or space in `%USERPROFILE%` broke the
gentle-ai configurator. Each fix carries a PowerShell test wired into the pwsh row of
`tests/container-matrix.sh`. macOS and Windows containers remain unverified.

## 2026-12-04 — Issue #164 dotenv package-skill ordering

The Bash, PowerShell, and Node registries now run `gentle-ai` after the agent CLIs
it configures but before Linux `dotenv`, allowing a fresh core or `--all` run to
register `gentle-pi` before `setup_env.sh` links its package-owned `gentle-ai`
skill. Dotenv remains ahead of LazyVim, extra Pi packages, and Pi workflows. The
cross-registry parity test guards each ordering dependency. Clean Debian and Arch
core and `--all` reruns passed the ordering gate; both `--all` runs later stopped
in the unrelated optional `extras` module.

## 2026-12-04 — Dotenv shared-skill ownership

`mod_dotenv` now runs upstream `setup_env.sh` with `SETUP_AI_SKIP_SKILLS=1`. The
setup-ai `skills` module is the only owner of the canonical shared-skill stack,
so `--only dotenv` no longer invokes dotenv's broader manifest and fails when
third-party canonical entries are absent. Covered by the dotenv platform-boundary
test and a Debian 13 disposable LXC source-equivalent run.

## 2026-12-03 — Fedora dotenv boundary

`mod_dotenv` now skips the upstream dotenv script with a warning when the detected
Linux package manager is not `apt-get` or `pacman`. Fedora/RHEL and openSUSE no
longer abort the whole setup at the dotenv module; their supported setup-ai modules
still use `dnf`/`zypper`. Added `tests/dotenv-platform-boundary.sh` with explicit
`dnf`/`zypper` skip and `apt-get`/`pacman` preservation checks, and included it in
the container gates. The upstream dotenv repository remains Debian/Ubuntu and
Arch-only.

## 2026-12-03 — Menu aligned to gentle-ai Rose Pine TUI

`bin/menu.mjs` now renders gentle-ai's Rose Pine palette, `▸` cursor, and `╔═╗`
double border instead of the previous cyan `+---+` frame and `>` cursor. The S3
menu test now asserts the Unicode cursor and border in place of the old
ASCII-for-legacy-consoles guarantee; legacy conhost fonts may garble the box
marks, which is the accepted tradeoff for matching gentle-ai's shell. Colors are
24-bit truecolor, which `stripAnsi`/`fit` already handle.

## 2026-10-30 — PowerShell dotenv workflow parity

`setup-ai.ps1` now matches `setup-ai.sh` on the dotenv workflow path: it installs and version-verifies `pi-extensible-workflows` inside the dotenv extensions directory (with `ignore-scripts=false` and the npm 12 opt-in), probes all three install roots for the transient-rename retry, and repoints stale extension/barrel symlinks. Covered by `tests/powershell-dotenv-workflows.ps1` (fake npm/pi), which fails against the previous `setup-ai.ps1`, and the pwsh container row now runs it. Native Windows runtime verification not run.

## 2026-10-30 — Launcher menu frame portability

`bin/menu.mjs` now derives the frame width from the terminal (`frameWidth`, clamp 18-70 on `columns - 3`), centres the banner title from its length, shows each preset's module count from the shared preset-selection helper, and uses ASCII action marks. `bin/setup-ai.mjs` passes the live `process.stdout.columns` on every draw. Covered by `tests/menu.test.mjs`. No installer or module behavior changed, so Bash/PowerShell needed no mirroring; native Windows console rendering was not verified.

## 2026-10-06 — Issue #83 Windows gentle-ai resolver

`Resolve-GentleAiCli` now probes `GOBIN`, `GOPATH\bin`, `%USERPROFILE%\go\bin` (where the vendor `go install` writes) before the legacy `%LOCALAPPDATA%\gentle-ai\bin`. Covered by `tests/gentle-ai-cli-resolution-pwsh.sh` (Linux pwsh). Native Windows verification not run.

## 2026-10-05 — Release alignment

Superseded-by: 2026-12-11 entry above (current state). Historical text: GitHub `main` contains the v4.0.0 release line, and `setup-ai` v4.0.0 is released and published. The old dirty branch remains a preserved candidate and is not the release branch. Native Windows/macOS runtime verification is still unavailable. Gentle/Engram integration is pinned globally for agent workflows, but is not committed source.

## 2026-10-04 — Historical issue #105 review

The issue #105 candidate passed the recorded ownership, lifecycle, parity, syntax, diff, and available container checks. Its native review was later approved and acknowledged. Native Windows/macOS runtime verification remained unavailable. This entry is historical and does not describe the release branch.
