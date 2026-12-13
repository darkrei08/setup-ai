#!/usr/bin/env node
// ============================================================================
// AI Dev Suite — cross-OS launcher
//
// Detects the OS and runs the right installer script:
//   win32            -> setup-ai.ps1  (via PowerShell 7.3+)
//   darwin / linux   -> setup-ai.sh   (via bash)
//
// With no selection flag on an interactive terminal it shows an progressive
// preset/category menu, then passes the chosen modules to the platform script as
// --only. Zero runtime dependencies.
//
// Usage:
//   npx @darkrei08/setup-ai                 # interactive menu (or core if no TTY)
//   npx @darkrei08/setup-ai --all
//   npx @darkrei08/setup-ai --only pi,codex,opencode
//   npx @darkrei08/setup-ai --yes           # core set, no prompt
//   npx @darkrei08/setup-ai --verbose       # core set, unattended, spaced output
//   npx @darkrei08/setup-ai --dry-run       # report the install plan without writing
//   npx @darkrei08/setup-ai --uninstall [--yes] [--only ...] [--purge]
//   npx @darkrei08/setup-ai --list | --help
// ============================================================================

import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import process from "node:process";
import { chosenNames, createRenderer, initState, reduce, splitKeys, view } from "./menu.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
const PKG_ROOT = join(__dirname, "..");

// Canonical module list (mirrors the registries in setup-ai.sh / setup-ai.ps1).
// core:false => optional (unchecked by default in the menu).
const MODULES = [
  { name: "base",         core: true,  category: "System", desc: "System packages (build tools, git, gh, python, neovim, jq, imagemagick, go, clipboard)" },
  { name: "node",         core: true,  category: "System", desc: "Node.js 22+ + pinned npm (nvm on Unix, winget on Windows)" },
  { name: "bun",          core: true,  category: "System", desc: "Bun runtime" },
  { name: "toon",         core: false, category: "Context", desc: "TOON CLI converter (installed; verify: toon --version)" },
  { name: "lea",          core: false, category: "Context", desc: "LEA context encoder (installed vendored module; verify: node -e encodeLEA)" },
  { name: "graphify",     core: false, category: "Context", desc: "graphify code knowledge graph and MCP server (uv tool install graphifyy[mcp]; verify: graphify --version)" },
  { name: "llmlingua",    core: false, category: "Context", desc: "LLMLingua CPU library only (installed uv venv; verify: Python import)" },
  { name: "pi",           core: true,  category: "Agents", desc: "pi.dev coding agent CLI" },
  { name: "ai-memory",    core: true,  category: "Memory & review", desc: "ai-memory-kit aimem CLI and templates" },
  { name: "skillopt-sleep", core: false, category: "Memory & review", desc: "SkillOpt-Sleep runtime for recurring-task mining and gated skill evolution (optional)" },
  { name: "go",           core: true,  category: "System", desc: "Go toolchain" },
  { name: "ee",           core: true,  category: "Skills & workflows", desc: "Engineering Excellence skill (npx skills add, all detected agents)" },
  { name: "skills",       core: true,  category: "Skills & workflows", desc: "Upstream agent skills (herdr, grilling, research, typescript-advanced, show-me, archify, ...) via npx skills add" },
  { name: "herdr",        core: true,  category: "System", desc: "herdr terminal multiplexer" },
  { name: "claude-code",  core: true,  category: "Agents", desc: "Anthropic Claude Code CLI" },
  { name: "codex",        core: true,  category: "Agents", desc: "OpenAI Codex CLI" },
  { name: "antigravity",  core: true,  category: "Agents", desc: "Google Antigravity CLI (agy)" },
  { name: "opencode",     core: true,  category: "Agents", desc: "opencode agent CLI (opencode-ai)" },
  { name: "gentle-ai",    core: true,  category: "Memory & review", desc: "gentle-ai / gga ecosystem configurator (per-agent select + MCP) + gentle-pi" },
  { name: "dotenv",       core: true,  category: "System", desc: "darkrei08/pi-dotenv config (clones + syncs pi/agent config; Linux also runs setup_env.sh)" },
  { name: "lazyvim",      core: true,  category: "Editors", desc: "Neovim x86_64 tarball and LazyVim starter (headless sync)" },
  { name: "pi-packages",  core: true,  category: "Skills & workflows", desc: "Extra Pi packages from a declarative manifest (pi-packages.txt)" },
  { name: "pi-workflows", core: true,  category: "Skills & workflows", desc: "pi-extensible-workflows (published release + npm 12 remote sources for pi installs)" },
  { name: "cockpit",      core: false, kind: "software", category: "Extras", desc: "cockpit-tools desktop GUI app (optional, CC BY-NC-SA)" },
  { name: "cliproxyapi",  core: false, category: "Gateway", desc: "CLIProxyAPI + CPA Usage Keeper: local Docker Compose stack (default), or a remote client (CLIPROXYAPI_MODE=remote), or disabled (optional, opt-in)" },
  { name: "remote",       core: false, category: "System", desc: "setup-ai-remote SSH management CLI (pinned release download, SHA-256 + attestation verified; verify: setup-ai-remote version)" },
  { name: "extras",       core: false, kind: "software", category: "Extras", desc: "Optional shared Taste, Humanizer, HeroUI, Emil design, MJML email, and Impeccable skills" },
];

// Registry entries of the Extras module (ids mirror SKILL_REGISTRY in setup-ai.sh and
// $SkillRegistry in setup-ai.ps1). Menu-only: picked one by one, passed as --extras.
const EXTRA_ITEMS = [
  { extra: true, name: "taste", kind: "skill", core: false, category: "Extras", desc: "Taste skill (design-taste-frontend)" },
  { extra: true, name: "humanizer", kind: "skill", core: false, category: "Extras", desc: "Humanizer skill" },
  { extra: true, name: "heroui", kind: "skill", core: false, category: "Extras", desc: "HeroUI skill (heroui-react)" },
  { extra: true, name: "emilkowalski", kind: "skill", core: false, category: "Extras", desc: "Emil Kowalski design and animation skills" },
  { extra: true, name: "mjml-email", kind: "skill", core: false, category: "Extras", desc: "Responsive MJML email skill" },
];

const isWin = process.platform === "win32";
const menuModules = [...MODULES, ...EXTRA_ITEMS];

const argv = process.argv.slice(2);
const has = (f) => argv.includes(f);
const getVal = (f) => {
  const i = argv.indexOf(f);
  if (i >= 0) {
    const value = argv[i + 1];
    if (value && !value.startsWith("-")) return value;
    return null;
  }
  const eq = argv.find((a) => a.startsWith(f + "="));
  return eq ? eq.split("=").slice(1).join("=") : null;
};

function runScript(passArgs) {
  let cmd, cmdArgs;
  if (isWin) {
    const ps1 = join(PKG_ROOT, "setup-ai.ps1");
    const psExe = process.env.SETUP_AI_PWSH || "pwsh";
    // SEC-10 (accepted risk): Bypass is scoped to this package's own setup-ai.ps1,
    // the file the launcher exists to run. SEC-12 (accepted risk): SETUP_AI_PWSH
    // selects the pwsh binary; only exploitable if another principal controls
    // the operator environment, and the ps1 side pins+hashes what it executes.
    cmdArgs = ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ps1, ...passArgs];
    cmd = psExe;
  } else {
    const sh = join(PKG_ROOT, "setup-ai.sh");
    cmd = "bash";
    cmdArgs = [sh, ...passArgs];
  }
  const child = spawn(cmd, cmdArgs, { stdio: "inherit" });
  child.on("error", (err) => {
    if (isWin && cmd === "pwsh") {
      console.error("PowerShell 7.3+ is required to run setup-ai.ps1. Install PowerShell 7.3 or newer and retry.");
    } else {
      console.error(`Failed to launch installer: ${err.message}`);
    }
    process.exit(1);
  });
  child.on("exit", (code, signal) => {
    // A signal-terminated child reports code === null; that is a failure, not
    // success, so never collapse it to 0.
    if (code === null) {
      console.error(`Installer terminated by signal ${signal ?? "unknown"}.`);
      process.exit(1);
    }
    process.exit(code);
  });
}

// Translate a chosen module list into the platform script's flag.
function toScriptArgs(mode, csv, unattended = false, extras = getVal("--extras")) {
  let args;
  if (isWin) {
    if (mode === "all") args = ["-All"];
    else if (mode === "only") args = ["-Only", csv];
    else if (mode === "yes") args = ["-Yes"];
    else if (mode === "list") args = ["-List"];
    else if (mode === "help") args = ["-Help"];
    else args = [];
  } else {
    if (mode === "all") args = ["--all"];
    else if (mode === "only") args = ["--only", csv];
    else if (mode === "yes") args = ["--yes"];
    else if (mode === "list") args = ["--list"];
    else if (mode === "help") args = ["--help"];
    else args = [];
  }
  if (extras) args.push(isWin ? "-Extras" : "--extras", extras);
  if (unattended) args.push(isWin ? "-Yes" : "--yes");
  if (has("--verbose") || has("-v")) args.push(isWin ? "-Verbose" : "--verbose");
  if (has("--dry-run")) args.push(isWin ? "-DryRun" : "--dry-run");
  return args;
}

// ---- interactive progressive menu -----------------------------------------
function interactiveMenu() {
  return new Promise((resolve, reject) => {
    const stdin = process.stdin;
    if (typeof stdin.setRawMode !== "function") {
      return reject(new Error("stdin is not a raw-capable TTY"));
    }
    try {
      stdin.setRawMode(true);
    } catch (err) {
      return reject(err);
    }
    stdin.resume();
    stdin.setEncoding("utf8");

    const render = createRenderer(process.stdout);
    const draw = (state) => render(view(state, menuModules, process.stdout.columns));
    let state = initState(menuModules);
    draw(state);

    const cleanup = () => {
      if (escTimer) { clearTimeout(escTimer); escTimer = null; }
      try {
        stdin.setRawMode(false);
      } catch (err) {
        console.error(`Could not restore terminal mode: ${err instanceof Error ? err.message : err}`);
      }
      stdin.pause();
      stdin.removeListener("data", onData);
      stdin.removeListener("end", onEnd);
    };

    // If stdin closes before a choice (e.g. npx consumed it), fall back instead
    // of hanging or exiting silently.
    const onEnd = () => { cleanup(); reject(new Error("stdin closed before a choice was made")); };

    let keyBuffer = "";
    let escTimer = null;
    const applyKeys = (keys) => {
      for (const key of keys) {
        state = reduce(state, key, menuModules);
        if (state.done) break;
      }
      if (state.done === "quit") {
        cleanup();
        process.stdout.write("\nAborted.\n");
        process.exit(130);
      } else if (state.done === "confirm") {
        cleanup();
        resolve(chosenNames(state, menuModules));
      } else {
        draw(state);
      }
    };
    const onData = (chunk) => {
      if (escTimer) { clearTimeout(escTimer); escTimer = null; }
      const { keys, rest } = splitKeys(keyBuffer + chunk);
      keyBuffer = rest;
      applyKeys(keys);
      if (keyBuffer && !state.done) {
        // Lone ESC (or split CSI) with no continuation: flush as keys after a
        // short grace period so Escape navigation stays responsive (#233 GGA).
        escTimer = setTimeout(() => {
          escTimer = null;
          const pending = keyBuffer; keyBuffer = "";
          applyKeys(splitKeys(pending).keys.length ? splitKeys(pending).keys : [pending]);
        }, 35);
        escTimer.unref?.();
      }
    };
    stdin.on("data", onData);
    stdin.on("end", onEnd);
  });
}

// ---- numbered fallback (no TTY) -------------------------------------------
function defaultSelection() {
  return menuModules.filter((m) => m.core).map((m) => m.name);
}

async function main() {
  // Always emit a first line so the user sees the launcher started, even if
  // something downstream fails (this is what "npx returns to prompt silently"
  // needed).
  console.log(`setup-ai launcher · ${process.platform}`);

  if (has("--help") || has("-h")) return runScript(toScriptArgs("help"));
  if (has("--list")) return runScript(toScriptArgs("list"));

  // An unknown flag is a mistake, not a reason to open the module menu: `--verbose`
  // used to be forwarded while the run still turned interactive.
  const knownFlags = new Set(["--help", "-h", "--list", "--all", "--only", "--extras", "--yes", "-y", "--verbose", "-v", "--dry-run", "--uninstall", "--purge"]);
  const unknown = argv.filter((arg, i) => {
    if (arg === "--only" || arg.startsWith("--only=") || argv[i - 1] === "--only") return false;
    if (arg.startsWith("--extras=") || argv[i - 1] === "--extras") return false;
    return !knownFlags.has(arg);
  });
  if (unknown.length > 0) {
    console.error(`Unknown argument(s): ${unknown.join(", ")}. Run with --help to see the supported flags.`);
    process.exitCode = 2;
    return;
  }

  if (isWin && has("--purge")) {
    console.error("--purge is not implemented on Windows; the uninstall lifecycle is unavailable.");
    process.exitCode = 2;
    return;
  }

  if (has("--purge") && !has("--uninstall")) {
    console.error("--purge is only valid with --uninstall.");
    process.exitCode = 2;
    return;
  }

  const hasExtras = argv.some((arg) => arg === "--extras" || arg.startsWith("--extras="));
  if (hasExtras && !getVal("--extras")?.trim()) {
    console.error("--extras requires a non-empty comma-separated entry list.");
    process.exitCode = 2;
    return;
  }
  if (hasExtras && has("--uninstall")) {
    console.error("--extras cannot be combined with --uninstall.");
    process.exitCode = 2;
    return;
  }

  const unattended = has("--yes") || has("-y") || has("--verbose") || has("-v") || has("--dry-run");
  if (has("--uninstall")) {
    const uninstallArgs = [isWin ? "-Uninstall" : "--uninstall"];
    const hasOnly = argv.some((arg) => arg === "--only" || arg.startsWith("--only="));
    const only = getVal("--only");
    if (hasOnly && (!only || !only.trim())) {
      console.error("--only requires a non-empty comma-separated module list.");
      process.exitCode = 2;
      return;
    }
    if (only) uninstallArgs.push(isWin ? "-Only" : "--only", only);
    if (has("--yes") || has("-y")) uninstallArgs.push(isWin ? "-Yes" : "--yes");
    if (has("--purge") && !isWin) uninstallArgs.push("--purge");
    if (has("--dry-run")) uninstallArgs.push(isWin ? "-DryRun" : "--dry-run");
    if (has("--verbose") || has("-v")) uninstallArgs.push(isWin ? "-Verbose" : "--verbose");
    return runScript(uninstallArgs);
  }
  if (has("--all")) return runScript(toScriptArgs("all", undefined, unattended));

  const hasOnly = argv.some((arg) => arg === "--only" || arg.startsWith("--only="));
  if (hasOnly) {
    const only = getVal("--only");
    if (!only || !only.trim()) {
      console.error("--only requires a non-empty comma-separated module list.");
      process.exitCode = 2;
      return;
    }
    return runScript(toScriptArgs("only", only, unattended));
  }

  // --verbose and --dry-run ask for output, not for a menu: they run the core set unattended.
  if (has("--yes") || has("-y") || has("--verbose") || has("-v") || has("--dry-run") || hasExtras) return runScript(toScriptArgs("yes")); // toScriptArgs forwards --dry-run.

  // No selection flag: try the interactive menu; fall back cleanly if the
  // terminal/stdin can't drive it (common under some npx/CI shells).
  let chosen = null;
  if (process.stdin.isTTY && process.stdout.isTTY) {
    try {
      chosen = await interactiveMenu();
    } catch (err) {
      console.log(`\n(interactive menu unavailable: ${err.message})`);
      chosen = null;
    }
  } else {
    console.log("No interactive terminal detected.");
  }

  if (!chosen) {
    console.log("Installing the CORE set. Customize with:");
    console.log("  npx github:darkrei08/setup-ai --only pi,codex,opencode");
    console.log("  npx github:darkrei08/setup-ai --all        (everything)");
    console.log("  npx github:darkrei08/setup-ai --list       (see modules)\n");
    chosen = defaultSelection();
  }

  if (!chosen.length) {
    console.log("Nothing selected — exiting.");
    process.exit(0);
  }
  // Items are redundant when the whole extras module is chosen; otherwise they ride on --extras.
  const itemNames = new Set(EXTRA_ITEMS.map((i) => i.name));
  const items = chosen.includes("extras") ? [] : chosen.filter((n) => itemNames.has(n));
  const modules = chosen.filter((n) => !itemNames.has(n));
  if (items.length && !modules.includes("extras")) modules.push("extras");
  return runScript(toScriptArgs("only", modules.join(","), unattended, items.join(",")));
}

main().catch((err) => {
  console.error(`setup-ai launcher error: ${err?.message || err}`);
  process.exit(1);
});
