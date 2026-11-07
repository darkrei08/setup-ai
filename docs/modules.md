# Modules

Run `--list` to see them. Core modules install by default; optional ones
(GUI apps) only via `--all` or an explicit `--only`.

The order below is the execution order (`MODULE_ORDER` in `setup-ai.sh`,
`$ModuleOrder` in `setup-ai.ps1`, `MODULES` in the Node launcher — the three must
stay identical):

```
base node bun [toon] [lea] [sqz] [llmlingua] pi dotenv ai-memory [skillopt-sleep] lazyvim pi-packages go ee skills pi-workflows herdr claude-code codex antigravity opencode gentle-ai [cockpit] [cliproxyapi] [anythingllm] [extras]
```

## base

System packages (build tools, `git`, `gh`, `python`, `neovim`, `jq`,
`imagemagick`, `go`, plus the clipboard tools `wl-clipboard` and `xclip` and the
desktop helpers `x11-apps`, `gedit`, `pulseaudio-utils` and `mesa-utils` on Linux)
through the platform package manager: `apt-get`, `dnf`, `pacman`, `zypper`, or
`brew` on macOS. On Debian/Ubuntu the module first upgrades the installed
packages non-interactively (`--force-confold`, so local conffile edits are kept)
and installs `nala`, then performs the bulk install through `nala install`.

## node / bun / go / pi

The runtimes the rest of the toolchain needs. Node.js v22 via `nvm` on
Unix/macOS, `winget` on Windows; `bun`; the Go toolchain; the `pi` CLI through
`pi.dev/install.sh` (or `install.ps1`).

## toon / lea / sqz / llmlingua *(opt-in)*

The context-tool modules are optional and can be selected independently with
`--only toon,lea,sqz,llmlingua` or from the menu.

- **TOON** installs the pinned official `@toon-format/cli@2.3.0` globally with
  Bun. The vendored formatter delegates TOON encode/decode helpers to that
  executable. Verification: `toon --version` -> `2.3.0`.
- **LEA** is not a CLI. It copies the vendored
  `vendor/wz-ai-context-formats.cjs` module into
  `~/.local/share/setup-ai/lea/wz-ai-context-formats.cjs`. Verification:
  `node -e 'const m=require("<path>/wz-ai-context-formats.cjs"); const o=m.encodeLEA({sources:{S1:"fixture"},evidence:[{id:"E1",source:"S1",content:"ok"}]}); if(!o.includes("### SOURCE DICTIONARY")) process.exit(1)'` -> exit 0.
- **sqz** is declared-only by setup-ai: it is not downloaded or replaced. An
  existing installed binary is required. Verification: `sqz --version` ->
  `sqz 1.9.0`.
- **LLMLingua** installs only the library and its CPU-only PyTorch dependency in
  `~/.local/share/setup-ai/llmlingua/venv`, using uv and Python 3.12. It does not
  download a compressor model. Verification:
  `$HOME/.local/share/setup-ai/llmlingua/venv/bin/python -c 'from llmlingua import PromptCompressor; import torch; assert PromptCompressor.__name__ == "PromptCompressor"; assert "+cpu" in torch.__version__; assert not torch.cuda.is_available()'` -> exit 0.
  The verified CPU plan downloaded 852.8 MiB and installed
  `llmlingua==0.2.2` with `torch==2.6.0+cpu`; CUDA packages are rejected before
  download.

The LLMLingua module never uses the unrelated MinerU virtual environment.

## dotenv

Linux-only: clones and runs [darkrei08/dotenv](https://github.com/darkrei08/dotenv),
whose `setup_env.sh` detects **Arch/Omarchy vs Debian/Ubuntu** and installs the
dotfiles (neovim, herdr, tmux, wezterm) plus the Pi configuration. It runs
**before** `pi-packages`, so the manifest is already in place in the live
`~/.pi/agent/pi-packages.txt`.

Manual equivalent, without the installer:

```bash
git clone https://github.com/darkrei08/dotenv.git ~/git/personale/dotenv
~/git/personale/dotenv/setup_env.sh
```

`setup_env.sh` populates `~/.pi/agent` with a selective `rsync` from the checkout's
`pi/agent` directory (settings, models, prompts, skills, themes, ...). It is a real
directory, not a symlink, and it never deletes runtime state (`auth.json`,
`sessions/`, pi-managed installs), so re-runs are idempotent.

For provider setup, use dotenv's canonical guides for [Tuxevil](https://github.com/darkrei08/dotenv/blob/main/pi/agent/README.md) and [CLIProxyAPI](https://github.com/darkrei08/dotenv/blob/main/cliproxyapi/README.md).

Any other distro exits 1 with an explicit message, and on Windows the module logs
`skipped_non_linux`.

## ai-memory

Provides the `ai-memory-kit` `aimem` CLI and templates at
v0.1.0. The installer uses `AIMEM_REF` for the source ref (default `v0.1.0`),
`AIMEM_VERSION` for the expected installed version (default `0.1.0`), and
`AIMEM_PREFIX` for the install root (default `$HOME/.local`). It verifies the
exact paths `${AIMEM_PREFIX}/bin/aimem` and, on Windows,
`${AIMEM_PREFIX}/bin/aimem.cmd`; missing files or a version mismatch trigger a
repair and the installed version is checked again.

The tagged codeload URL is patched from `/tar.gz/refs/heads/$Ref` to
`/tar.gz/$Ref` before the upstream installer runs, because GitHub rejects the
branch-shaped URL for release tags. On Linux/macOS, the current `ai-memory`
module invokes the ai-memory-kit installer with `--no-skill`. Its uninstall-owned
paths are `${AIMEM_PREFIX}/bin/aimem` and `${AIMEM_PREFIX}/share/ai-memory-kit`;
`--uninstall --yes --only ai-memory` removes them without `--purge`; keep `AIMEM_PREFIX` under `$HOME` so the uninstall safety boundary can remove the owned paths.

## lazyvim

Installs the official Neovim x86_64 tarball under `/opt/nvim-linux-x86_64` on
Linux x86_64 and puts its `bin` directory ahead of the distro package for the
current run and future shells. Other Linux architectures use their platform
Neovim package; macOS and Windows use their platform package. When
`~/.config/nvim` is absent, it clones the [LazyVim starter](https://github.com/LazyVim/starter),
removes only the starter's `.git` metadata, and runs `nvim --headless "+Lazy! sync" +qa`.
An existing Neovim configuration is preserved. On Linux, the `dotenv` module runs
first and owns its own Neovim configuration, so the starter clone is skipped when
that configuration already exists.

## pi-packages

Reads a declarative manifest, one source per line (`npm:<pkg>[@<version>]`,
`git:<host>/<owner>/<repo>[@<ref>]`, or a local path), and verifies every package
by reading `~/.pi/agent/settings.json` back instead of trusting the install
command. Start from `pi-packages.example.txt`; see
[pi-extensions.md](./pi-extensions.md).

## ee

Installs the Engineering Excellence skill for every detected agent
(pi, claude, gemini, cursor, antigravity-cli, codex, opencode) via `npx skills add`.

## skills

Installs darkrei08/dotenv's agent-skill stack on **every OS** via `npx skills add`
(dotenv itself is Linux-only): `herdr` (herdrdev/herdr);
`triage grill-me grilling wayfinder domain-modeling prototype research`
(mattpocock/skills); `typescript-advanced` (pedronauck/skills); `show-me`
(humanlayer/skills) — for every detected agent. `skills add --copy` is
idempotent, so it is safe alongside the Linux `dotenv` run.

## skillopt-sleep

Optional runtime for the personal SkillOpt fork. It clones the configured fork
(default `https://github.com/darkrei08/SkillOpt.git`) into `~/.skillopt/src`,
creates an isolated Python virtual environment, installs the fork in editable
mode, and verifies `python -m skillopt_sleep --help`. It does not run a sleep
cycle, schedule jobs, send transcripts, or adopt proposals during installation.

Configure `SKILLOPT_REPO`, `SKILLOPT_REF`, `SKILLOPT_HOME`, or `SKILLOPT_VENV`
before selecting `--only skillopt-sleep`. Runtime operation and Engram safety
rules are documented in the dotenv repository's `skillopt/README.md`.

## Agent modules

The core registry installs the requested agent CLIs: `pi`, `claude-code`, `codex`,
`antigravity`, `opencode`, and `herdr`. The `ee`, `skills`, and `gentle-ai`
modules continue to target every detected compatible agent, including Gemini CLI
and Cursor when they are already installed by their vendors.

Claude Code uses Anthropic's official Unix installer (`https://claude.ai/install.sh`).
Unattended Unix runs use the installer helper without a controlling TTY; the
installer has no separate documented non-interactive environment variable. On
Windows, setup-ai uses Anthropic's documented `npm install -g @anthropic-ai/claude-code`
method. Authentication remains a user action: run `claude` once after installation
when login is required.

The other modules use the vendor commands listed in
[install-matrix.md](./install-matrix.md). Vendor-owned launchers and auth/config
state are not removed by setup-ai's Bash uninstall catalog.

## pi-workflows

Installs `pi-extensible-workflows` (published release, verified down to the
loaded artifact) and enables npm 12 remote sources for pi installs. The optional
`@piewf/cli` and `@piewf/herdr` companions are **not** installed: full guide and
opt-in instructions in [pi-workflows-guide.md](./pi-workflows-guide.md) §3.

## herdr

The herdr terminal multiplexer, through its official installer.

## extras *(opt-in)*

Skills come from one declarative registry (`SKILL_REGISTRY` in `setup-ai.sh`,
`$SkillRegistry` in `setup-ai.ps1`; entries `id|module|source|skills|agents`). Each
install runs `npx skills@latest add <source> --skill <skill> --global --agent <agent>
--copy --yes` (extras agents default to `pi`). `--extras taste,humanizer,heroui`
(`-Extras` on Windows) installs only the chosen entries; `--only extras` installs
everything below. The menu lists each entry under Extras.

Stages Taste (`design-taste-frontend`), Humanizer, HeroUI (`heroui-react`), Emil's
design and animation skills, and the MJML email skill in `~/.agents/skills`, the
canonical shared-skill root. Existing canonical or
agent-specific copies and links are preserved when they conflict; matching
copies are left in place. The skills are linked for Claude Code, Codex, OpenCode,
Gemini CLI, and Antigravity CLI under its `.gemini/antigravity-cli/skills` root.
The `skills` CLI harness key is `antigravity-cli`, distinct from setup-ai's
`antigravity` module key and gentle-ai's `antigravity` harness name. Pi reads the
canonical root directly. Impeccable is installed globally with
`--no-hooks`, so the installer does not create project-local hook files.

The module also runs HyperFrames' core skills update (`npx hyperframes skills
update`, with stdin redirected so it never waits on a prompt) and installs `typescript-express-starter`
and `@alibaba-group/open-code-review` globally. Each package is verified by reading
`<npm root -g>/<package>/package.json` and matching its exact `name`. A package that
was already present is verified and left in place; only a package installed by this
run receives a `.setup-ai-owned` marker. setup-ai never runs Open Code Review,
configures an LLM provider for it, or submits code anywhere.

CLI-Anything's Pi extension is fetched at the pinned revision
`34f519533bc175d2fe287ab8316b0dd99bb9cc43`, the checkout is verified against the pin,
and `.pi-extension/cli-anything` is copied to
`${PI_CODING_AGENT_DIR:-~/.pi/agent}/extensions/cli-anything` with a
`.setup-ai-owned` marker. An existing target that does not match the pinned assets is
preserved and the module fails instead of overwriting it.

## gentle-ai

Installs the gentle-ai / `gga` ecosystem configurator, then runs
`gentle-ai install` — its own **interactive per-agent/per-IDE selector** (Pi,
Claude Code, Cursor, Codex, ...) that also wires each selected agent's **MCP**
servers, so the tools show up under `/mcp`. For pi it additionally installs the
first-class `gentle-pi` harness and `pi-mcp-adapter`, so pi reads gentle-ai in
its own MCP list. The adapter enables all configured servers while connecting idle
servers lazily, so `/mcp` may show a server as cached/not listening without it
being disabled; `node ~/.pi/agent/npm/node_modules/pi-mcp-adapter/cli.js doctor`
verifies the configured catalogs. The interactive selector runs only with a real TTY;
non-interactive/CI runs execute `gentle-ai install --scope global --agents
<detected>` over the detected agents, so they never hang. In
non-interactive/CI mode, a matching HTTP 403 from the GitHub API gets two
bounded retries (15s, then 45s); after exhaustion, the module fails and names
`gh auth login` or `GITHUB_TOKEN`/`GH_TOKEN` as the remedies. In interactive TTY
mode, any non-zero selector exit gets the same two bounded retries because its
TTY-owned output cannot be captured to identify the 403 signature. Idempotent:
safe to re-run.

When the native RDD review refuses to start (`blocked` / `mutation_outcome: unknown`),
the read-only checks and the two continuations are in
[rdd-review-troubleshooting.md](./rdd-review-troubleshooting.md).

The module runs **after** `codex`, `antigravity` and `opencode`: `gentle-ai
install` fails with `install OpenCode Gentle Logo plugin: OpenCode runtime
version unavailable or unsupported` when a CLI it configures is still absent, so
the run has to install them first.

## codex / antigravity / opencode

The other agent CLIs, each through its official installer.

**opencode** installs the `opencode-ai` CLI and makes the `opencode-pi` Pi
extension able to use it. On Linux, the vendor installer resolves its version
through GitHub with `GITHUB_TOKEN` or `gh auth token` when a token is available;
if that path fails, the module falls back to the npm registry with
`npm install -g opencode-ai` (and `--allow-scripts=opencode-ai` on npm 12+). If
both paths fail, setup-ai reports the opencode module as failed and the log
contains the vendor and npm errors. macOS installs it through Homebrew, and
Windows through the npm registry directly.

That extension starts the CLI with `child_process.spawn` and no shell, so on
Windows the npm `.cmd`/`.ps1` shims in `%APPDATA%\npm` are not executable for it
and Node fails with `spawn opencode ENOENT` even when `opencode --version` works
in a terminal. The module probes that same no-shell spawn, resolves the packaged
`node_modules/opencode-ai/bin/opencode.exe` behind the shim, and persists
`OPENCODE_PI_BIN` for the current user. On Linux/macOS the installer appends its
bin dir to the shell rc only, so the module resolves `$HOME/.opencode/bin` for
the run and verifies it.

## cockpit *(opt-in)*

The cockpit-tools desktop GUI app (CC BY-NC-SA).

## cliproxyapi *(opt-in)*

Sets up a Docker Compose stack that runs CLIProxyAPI and CPA Usage Keeper together,
in `~/.config/setup-ai/cliproxyapi` (override with `CLIPROXYAPI_DIR`). On the first
run it copies generic example templates from `templates/cliproxyapi/` for the
missing files only and stops, so you can replace every `REPLACE_WITH` value.
Setup-ai never generates credentials and never overwrites an existing file; copied
files are mode 600. Two layouts are offered through `CLIPROXYAPI_STORAGE`:

- `local` (default): `config.yaml` and `keeper.env` plus an `auths/` directory next to
  the compose file. Works immediately, no GitHub account needed.
- `gitstore`: a single `.env` pointing at your own empty private Git repo, where
  CLIProxyAPI keeps `config.yaml` and linked OAuth accounts (it needs a fine-grained
  token with Contents read/write on that repo only). A directory that already has only
  a `.env` is treated as `gitstore`.

Link provider accounts afterwards in the management panel at
`http://127.0.0.1:8317/management.html`, or with
`docker compose exec cli-proxy-api ./CLIProxyAPI -codex-login -no-browser`.
Once the files have no example values, it runs `docker compose config -q`,
`docker compose up -d`, and verifies both services are running with
`docker compose ps --status running --services`. Missing Docker/Compose or
configuration is logged with setup guidance. `--dry-run` does
not invoke Docker. This module manages the existing Compose stack; it does not
install CLIProxyAPI binaries.

## anythingllm *(opt-in)*

Runs the official `mintplexlabs/anythingllm:latest` container detached as
`anythingllm`, bound to `127.0.0.1:3001` only, with the persistent volume
`anythingllm_storage` on `/app/server/storage` and `--restart unless-stopped`. It
adds the `host.docker.internal:host-gateway` mapping, which resolves inside the
container to the Docker bridge gateway (`172.17.0.1` by default), so the proxy
must listen on an address that gateway can reach (`0.0.0.0:8317`), not on
`127.0.0.1` alone. Point `ANYTHINGLLM_LLM_BASE_PATH` somewhere else when the proxy
lives on another host.

The LLM provider is the OpenAI-compatible one pointed at the local proxy:
`LLM_PROVIDER=generic-openai`, `GENERIC_OPEN_AI_BASE_PATH` (default
`http://host.docker.internal:8317/v1`, override with `ANYTHINGLLM_LLM_BASE_PATH`),
`GENERIC_OPEN_AI_MODEL_PREF` from `ANYTHINGLLM_LLM_MODEL` and the client key from
`ANYTHINGLLM_LLM_KEY`. Because CLIProxyAPI fans out to every configured provider,
that single setting is what gives AnythingLLM the whole model catalog. Setup-ai
never generates a key and never reads another application's config: the variables
come from your environment, are handed to Docker through `--env-file`, and never
appear in argv or in the command log. Without both variables no new container is
created: the module logs a warning and a post-install action.

Verification is the instance's own ping endpoint: `curl -fsS
http://127.0.0.1:3001/api/ping` must answer exactly `{"online":true}`. The probe
retries for about a minute and then fails, so a container that never becomes
healthy is reported instead of assumed. Missing Docker is logged with setup
guidance, and `--dry-run` never invokes Docker. An existing `anythingllm`
container is reused and verified without needing those variables, never
recreated, because its volume holds your documents: recreate it by hand (`docker
rm -f anythingllm`) to change provider settings. A same-named container that is
not the documented shape (image, `127.0.0.1:3001` binding, `anythingllm_storage`
on `/app/server/storage`) is an error, never started or claimed. After the ping,
`/api/setup-complete` is read back with `jq` and must report
`LLMProvider=generic-openai` with the base path the container was created with; `jq`
comes with the `base` module, and without it the module fails instead of guessing.
After the first visit, create the admin account and generate an API key in Settings
-> API Keys to use the `/api/v1` HTTP API.

## Uninstall

Legacy rotator cleanup is uninstall-only and requires setup-ai ownership evidence.
Unreceipted global npm installs and `~/.tuxevil-rotator` account data are preserved.

Use `--uninstall` to print the owned-item inventory; removal requires `--yes`.
Use `--only` to restrict modules, and `--purge` to remove destructive items such as
`~/.nvm`, `~/.bun`, and the dotenv checkout. `--uninstall --dry-run` reports removals
without deleting anything. The catalog never touches
`~/.pi/agent/auth.json` or `~/.pi/agent/sessions/`.

For `extras`, the two global packages are removed only when their `package.json`
name and `.setup-ai-owned` marker both match exactly, and the CLI-Anything extension
directory only when its marker names the pinned revision and `--purge` is given.
Anything else is reported as `skipped (not verified as setup-ai-owned)`. The shared
skills, Impeccable files, and HyperFrames skill updates are not removed.

On Windows, `setup-ai.ps1 -Uninstall` performs receipt-backed inventory/removal
for the selected modules. It refuses `-DryRun` for install runs with exit 2;
Windows cannot currently plan an installation without changing state.

Back to the [README](../README.md) · Related:
[install matrix](./install-matrix.md) · [logs](./logs.md) ·
[troubleshooting](./troubleshooting.md).
