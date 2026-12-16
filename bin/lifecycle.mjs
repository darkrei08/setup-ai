// Lifecycle read model for setup-ai (design: docs/lifecycle-commands.md).
//
// Read-only by construction: every function here reads files and probes
// `--version` output; nothing writes, installs, or touches the network.
// The same snapshot feeds the CLI commands (status/doctor/versions/
// ownership/report/plan) and the interactive menu's lifecycle screen, so
// rendering never duplicates service logic. Zero runtime dependencies.

import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { accessSync, constants, existsSync, lstatSync, readdirSync, readFileSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";

export const SCHEMA_VERSION = 1;
export const LIFECYCLE_COMMANDS = ["status", "doctor", "versions", "ownership", "report", "plan"];
export const MUTATING_COMMANDS = ["sync", "repair", "rollback"];

// Output hygiene: lifecycle results are machine-readable and may be handed
// to delegated agents, so emitted strings must never carry URL userinfo
// (credential-bearing sources) or terminal control sequences (hostile or
// broken `--version` output). Internal matching always uses raw values;
// redaction happens only at emission (components, findings, receipts).
export function redactText(value) {
  if (typeof value !== "string") return value;
  return value.replace(/[\u0000-\u001f\u007f]/g, "").replace(/([a-z][a-z0-9+.-]*:\/\/)[^/\s@]+@/gi, "$1***@");
}

const SEMVER_RE = /(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?/;

export function defaultLogDir(env = process.env, platform = process.platform, home = homedir()) {
  if (env.SETUP_AI_LOG_DIR) return env.SETUP_AI_LOG_DIR;
  if (platform === "win32") {
    const base = env.LOCALAPPDATA || join(home, "AppData", "Local");
    return join(base, "setup-ai", "logs");
  }
  return join(env.XDG_STATE_HOME || join(home, ".local", "state"), "setup-ai", "logs");
}

export function defaultStateDir(env = process.env, platform = process.platform, home = homedir()) {
  if (platform === "win32") {
    const base = env.LOCALAPPDATA || join(home, "AppData", "Local");
    return join(base, "setup-ai");
  }
  return join(env.XDG_STATE_HOME || join(home, ".local", "state"), "setup-ai");
}

export function piAgentDir(env = process.env, home = homedir()) {
  return env.PI_CODING_AGENT_DIR || join(home, ".pi", "agent");
}

export function parseVersion(text) {
  const m = SEMVER_RE.exec(String(text ?? ""));
  if (!m) return null;
  return { text: m[0], major: +m[1], minor: +m[2], patch: +m[3], prerelease: m[4] ?? null, tuple: [+m[1], +m[2], +m[3]] };
}

export function compareVersions(a, b) {
  if (!a || !b) return null;
  // Numeric tuple only: both installers compare gentle-ai/pi versions by
  // tuple, so e.g. 5.3.0-rc.1 satisfies a v5.3.0 minimum there and here.
  for (let i = 0; i < 3; i++) if (a.tuple[i] !== b.tuple[i]) return a.tuple[i] - b.tuple[i];
  return 0;
}

// Canonical package identity, mirroring the installer helpers: npm specs
// lose their version range (scoped names keep the scope), everything else
// compares by its exact source string.
export function packageIdentity(spec, agentDir) {
  const s = String(spec ?? "").trim();
  if (s.startsWith("npm:")) {
    const rest = s.slice(4);
    const at = rest.startsWith("@") ? rest.indexOf("@", 1) : rest.indexOf("@");
    // npm identities compare case-insensitively, like the installer's helper.
    return "npm:" + (at > 0 ? rest.slice(0, at) : rest).toLowerCase();
  }
  // git/local sources use the installer's full identity normalization.
  return installerIdentity(s, agentDir) ?? s;
}

function entrySource(entry) {
  if (entry == null) return "";
  if (typeof entry === "string") return entry;
  if (typeof entry === "object" && typeof entry.source === "string") return entry.source;
  return "";
}

export function readSettings(agentDir) {
  const path = join(agentDir, "settings.json");
  if (!existsSync(path)) return { status: "missing", path, packages: [], parsed: null };
  // A FIFO/device at settings.json would block the read forever: non-regular
  // paths are schema-invalid evidence, never read.
  let regular = false;
  try { regular = lstatSync(path).isFile(); } catch { regular = false; }
  if (!regular) return { status: "invalid", path, packages: [], parsed: null, schemaProblem: "settings path is not a regular file" };
  try {
    const parsed = JSON.parse(readFileSync(path, "utf8"));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return { status: "invalid", path, packages: [], parsed, schemaProblem: "settings root is not a JSON object" };
    }
    // Valid JSON with a non-array packages field is a schema-invalid
    // registry, not an empty one: both installers fail closed on it.
    // (packages: null is the one exception — both treat it as empty.)
    if (parsed?.packages !== undefined && parsed?.packages !== null && !Array.isArray(parsed.packages)) {
      return { status: "invalid", path, packages: [], parsed, schemaProblem: "packages is not an array" };
    }
    const packages = Array.isArray(parsed?.packages) ? parsed.packages : [];
    // Entries without a usable source are schema-invalid (the installer's
    // identity helper throws on them), not silently droppable.
    const badEntries = packages.filter((e) => !(typeof e === "string" && e.trim()) && !(e && typeof e === "object" && typeof e.source === "string" && e.source.trim())).length;
    if (badEntries) {
      return { status: "invalid", path, packages, parsed, schemaProblem: `${badEntries} package entr${badEntries === 1 ? "y" : "ies"} without a usable source` };
    }
    return { status: "ok", path, packages, parsed };
  } catch {
    return { status: "invalid", path, packages: [], parsed: null };
  }
}

export function registeredSpecs(settings, identity) {
  const agentDir = settings.path ? dirname(settings.path) : undefined;
  return settings.packages.map(entrySource).filter((s) => s && packageIdentity(s, agentDir) === identity);
}

function probeVersion(executable, args = ["--version"], timeout = 4000, spawnEnv) {
  const run = (shell) => spawnSync(executable, args, { encoding: "utf8", timeout, windowsHide: true, shell, env: spawnEnv });
  try {
    let r = run(false);
    let shelled = false;
    if (r.error && r.error.code !== "ETIMEDOUT" && process.platform === "win32" && !/[\\/]/.test(executable)) {
      // npm command shims (.cmd) cannot spawn shell-less on Windows; retry via
      // the shell with fixed argv — bare command names only, never absolute
      // paths (cmd.exe would metacharacter-interpret env-derived paths).
      shelled = true;
      r = run(true);
    }
    // A timeout proves the command resolved but never answered: effective yet
    // unprobeable, never silently absent (a PATH binary shadows vendor copies).
    if (r.error) return r.error.code === "ETIMEDOUT" ? { output: "", version: null, ok: false } : null;
    const combined = `${r.stdout ?? ""}\n${r.stderr ?? ""}`;
    // cmd.exe reports a missing command on stderr with a non-zero exit and no
    // spawn error: that means the command does NOT resolve.
    if (shelled && /not recognized|not internal command/i.test(combined)) return null;
    const first = combined.split(/\r?\n/).find((l) => l.trim());
    // The process ran: resolution is proven (mirroring command -v), but a
    // non-zero exit means its printed version is not trusted.
    if (!first) return { output: "", version: null, ok: false };
    return { output: redactText(first.trim()), version: parseVersion(first), ok: r.status === 0 };
  } catch {
    return null;
  }
}

function readJsonVersion(pkgDir) {
  try {
    const j = JSON.parse(readFileSync(join(pkgDir, "package.json"), "utf8"));
    return typeof j.version === "string" ? j.version : null;
  } catch {
    return null;
  }
}

// Full mirror of the installer's receipt identity (sh pi_package_node
// `identity`): npm/git compare lowercased without version/ref, local paths
// resolve against the agent dir (leading ~ is the home directory).
function installerIdentity(source, agentDir) {
  if (typeof source !== "string" || !source.trim()) return null;
  let spec = source.trim();
  const dirOf = (v) => {
    const full = resolve(v);
    return process.platform === "win32" ? full.toLowerCase() : full;
  };
  if (spec.startsWith("npm:")) {
    spec = spec.slice(4);
    const at = spec.lastIndexOf("@");
    if (at > 0) spec = spec.slice(0, at);
    return "npm:" + spec.toLowerCase();
  }
  if (spec.startsWith("git:")) {
    spec = spec.slice(4).split("#")[0].replace(/\.git$/, "");
    const at = spec.lastIndexOf("@");
    if (at > 0) spec = spec.slice(0, at);
    return "git:" + spec.toLowerCase();
  }
  if (spec === "~" || spec.startsWith("~/") || spec.startsWith("~\\")) {
    spec = join(process.env.HOME || homedir(), spec.slice(1).replace(/^[\\/]+/, ""));
  }
  return "local:" + dirOf(resolve(agentDir ?? ".", spec));
}

// A receipt vouches ownership only when it passes the installer's own
// validation (sh receipt-source mode) AND its recorded source is the exact
// live registration: schemaVersion 1, identity matches the source's
// identity, agent dir is this agent dir, the filename is the sha256 digest
// of that identity, and the file is not a symlink. Anything else is listed
// as invalid and never treated as owned.
export function readReceipts(stateDir, agentDir) {
  const dir = join(stateDir, "ownership", "pi-packages");
  // Dangling-symlink parents are unsafe receipt paths (installers reject),
  // never silently "no receipts": lstat sees the link itself.
  for (const parent of [stateDir, join(stateDir, "ownership")]) {
    try { if (lstatSync(parent).isSymbolicLink()) throw new Error(`unsafe receipts path: ${parent}`); } catch (e) {
      if (e?.message?.startsWith("unsafe receipts path") || e?.code !== "ENOENT") throw e;
    }
  }
  let dirStat = null;
  try { dirStat = lstatSync(dir); } catch (e) { if (e?.code !== "ENOENT") throw e; }
  if (!dirStat) return []; // absent: no receipts yet
  if (dirStat.isSymbolicLink() || !dirStat.isDirectory()) throw new Error(`unsafe receipts path: ${dir}`);
  // Mirror pi_package_receipt_path_safe: a symlinked state path can make a
  // receipt claim ownership from outside setup-ai's own state directory.
  const unsafePath = [stateDir, join(stateDir, "ownership"), dir].some((p) => {
    try { const s = lstatSync(p); return s.isSymbolicLink() || !s.isDirectory(); } catch { return false; }
  });
  const names = readdirSync(dir); // throws: caller reports unreadable evidence
  const out = [];
  for (const name of names.sort()) {
    if (!name.endsWith(".json")) continue;
    const file = join(dir, name);
    // Reject symlinks/non-regular files BEFORE reading: following one could
    // leave the receipt dir, and a FIFO would block the whole command.
    let st;
    try { st = lstatSync(file); } catch { continue; }
    if (st.isSymbolicLink() || !st.isFile()) {
      out.push({ identity: null, source: null, agentDir: null, file, invalid: true });
      continue;
    }
    try {
      const j = JSON.parse(readFileSync(file, "utf8"));
      const want = installerIdentity(j.source, agentDir);
      const digestOk = want !== null
        && name === createHash("sha256").update(want).digest("hex") + ".json";
      // Mirroring both installers: sh compares the recorded agentDir
      // byte-exactly against its normalized dir; PowerShell stores
      // GetFullPath casing and compares case-insensitively (-ieq).
      const expectedDir = resolve(agentDir);
      const agentDirOk = typeof j.agentDir === "string" && (process.platform === "win32"
        ? resolve(j.agentDir).toLowerCase() === expectedDir.toLowerCase()
        : j.agentDir === expectedDir);
      const valid = j.schemaVersion === 1 && want !== null && j.identity === want
        && agentDirOk && digestOk && !unsafePath && !lstatSync(file).isSymbolicLink();
      out.push({
        identity: j.identity ?? null,
        source: j.source ?? null,
        agentDir: j.agentDir ?? null,
        file,
        ...(valid ? {} : { invalid: true }),
      });
    } catch {
      out.push({ identity: null, source: null, agentDir: null, file, invalid: true });
    }
  }
  return out;
}

export function readLastRun(logDir) {
  if (!existsSync(logDir)) return { lastRun: null, reports: [], moduleOutcomes: {} };
  let names;
  try { names = readdirSync(logDir); } catch { return { lastRun: null, reports: [], moduleOutcomes: {} }; }
  const jsonl = names.filter((n) => n.endsWith(".jsonl")).sort();
  let lastRun = null;
  let moduleOutcomes = {};
  for (const name of [...jsonl].reverse()) {
    let lines;
    // Reject non-regular entries (FIFO/device/symlink) before reading: a
    // FIFO would block every lifecycle command and the interactive menu.
    let regular = false;
    try { regular = lstatSync(join(logDir, name)).isFile(); } catch { regular = false; }
    if (!regular) return { lastRun: { file: join(logDir, name), outcome: "unreadable" }, reports: [], moduleOutcomes: {} };
    try { lines = readFileSync(join(logDir, name), "utf8").split(/\r?\n/); } catch {
      // An unreadable newest log is never silently skipped for an older run.
      return { lastRun: { file: join(logDir, name), outcome: "unreadable" }, reports: [], moduleOutcomes: {} };
    }
    // Per-module outcomes from step_result records (compact JSONL keys:
    // ph=phase, ev=event, meta carries module=<name>;status=<outcome>).
    const outcomes = {};
    for (const line of lines) {
      if (!line.includes("step_result")) continue;
      try {
        const rec = JSON.parse(line);
        if (rec.ev !== "step_result") continue;
        const meta = String(rec.meta ?? "");
        const mod = /module=([^;]+)/.exec(meta)?.[1] ?? rec.ph;
        const status = /status=([a-z]+)/.exec(meta)?.[1];
        if (!mod || !status) continue;
        if (status === "failed") outcomes[mod] = "failed";
        else if ((status === "installed" || status === "verified") && outcomes[mod] !== "failed") outcomes[mod] = "ok";
      } catch { /* foreign line shape: ignore */ }
    }
    for (let i = lines.length - 1; i >= 0; i--) {
      if (!lines[i].includes("run_summary")) continue;
      let outcome = null;
      const m = /outcome=([a-z-]+)/.exec(lines[i]);
      if (m) outcome = m[1];
      if (!outcome) {
        try { outcome = JSON.parse(lines[i]).outcome ?? null; } catch { /* keep null */ }
      }
      lastRun = { file: join(logDir, name), outcome };
      moduleOutcomes = outcomes;
      // The run_summary modules[] outcome is authoritative over individual
      // step results (a module can pass a step, then fail its own checks).
      // A dry run records planned modules as success without installing
      // anything, so its outcomes are never install evidence.
      if (outcome === "dry-run") moduleOutcomes = {};
      else {
        try {
          const rec = JSON.parse(lines[i]);
          for (const m of rec.summary?.modules ?? []) {
            if (m?.name && m?.status) moduleOutcomes[m.name] = m.status === "success" ? "ok" : m.status === "failed" ? "failed" : m.status;
          }
        } catch { /* hand-written/compact lines fall back to step_result */ }
      }
      break;
    }
    if (lastRun) break;
    // The newest readable log has no run_summary. Only a log with real run
    // activity (step/command records) is an interrupted install; --help and
    // --list also leave summary-less logs and must not replace the last run.
    // --help/--list traces carry only the bootstrap start; a selected run
    // (modules_selected or any later event) without a summary is incomplete.
    const hasRunActivity = lines.some((l) => {
      try { const r = JSON.parse(l); return Boolean(r.ev) && r.ev !== "start"; } catch { return false; }
    });
    if (!hasRunActivity) continue;
    lastRun = { file: join(logDir, name), outcome: "incomplete" };
    moduleOutcomes = outcomes;
    break;
  }
  const reports = names
    .filter((n) => n.startsWith("engineering-report_") && n.endsWith(".md"))
    .sort()
    .map((n) => {
      const file = join(logDir, n);
      let size = null;
      try { size = statSync(file).size; } catch { /* unreadable */ }
      return { file, size };
    })
    .reverse();
  return { lastRun, reports, moduleOutcomes };
}

function desiredGentleRef(env, pkgRoot) {
  // The installer resolves GENTLE_AI_REF from the environment first
  // (`${GENTLE_AI_REF:-v5.3.0}`) and recognises only refs beginning
  // v<major>.<minor>.<patch>; anything else leaves the policy unverified.
  const anchored = (v) => {
    const m = /^v(\d+)\.(\d+)\.(\d+)/.exec(String(v ?? "").trim());
    return m ? { text: m[0], major: +m[1], minor: +m[2], patch: +m[3], prerelease: null, tuple: [+m[1], +m[2], +m[3]] } : null;
  };
  if (env.GENTLE_AI_REF) return anchored(env.GENTLE_AI_REF);
  if (!pkgRoot) return null;
  try {
    const sh = readFileSync(join(pkgRoot, "setup-ai.sh"), "utf8");
    const m = /GENTLE_AI_REF="\$\{GENTLE_AI_REF:-([^}]+)\}"/.exec(sh) ?? /GENTLE_AI_REF="?([^"\n]+)"?/.exec(sh);
    return m ? anchored(m[1]) : null;
  } catch {
    return null;
  }
}

function gentleCandidates(env, platform, home, agentDir) {
  const dirs = [];
  if (platform === "win32") {
    if (env.GOBIN) dirs.push(env.GOBIN);
    // GOPATH is a path LIST on Windows (`;`-separated), like the installer splits it.
    const gopaths = env.GOPATH ? env.GOPATH.split(";").filter(Boolean) : [];
    for (const base of [...gopaths, join(home, "go")]) dirs.push(join(base, "bin"));
    if (env.LOCALAPPDATA) dirs.push(join(env.LOCALAPPDATA, "gentle-ai", "bin"));
    return dirs;
  }
  // refresh_installer_path array order (gentle-relevant subset); callers
  // reverse it to get the prepended front-to-back order. ${GOPATH}/bin is
  // the whole env string as ONE dir (never split, GOBIN never prepended).
  dirs.push(join(home, ".bun", "bin"), join(home, ".local", "bin"), join(home, ".gentle-ai", "bin"), join(home, ".pi", "bin"));
  if (agentDir) dirs.push(join(agentDir, "bin"));
  dirs.push(join(home, "go", "bin"), join(home, ".cargo", "bin"), join(home, ".opencode", "bin"), "/opt/nvim-linux-x86_64/bin");
  if (env.GOPATH) dirs.push(join(env.GOPATH, "bin"));
  return [...new Set(dirs)];
}

function resolveGentleAi(env, platform, home, probe = probeVersion, agentDir) {
  // Effective order mirrors the installer: refresh_installer_path prepends
  // vendor dirs that are NOT already on PATH (present ones stay in place),
  // then the caller's PATH follows. The first existing executable in that
  // refreshed order is effective; the caller-PATH probe is still recorded
  // for the stale-shadowing warning.
  const fromPath = probe("gentle-ai");
  const pathProbe = fromPath ? { parsed: fromPath.ok !== false ? fromPath.version : null } : null;
  const vendor = [];
  const seenDirs = new Set();
  const consider = (dir) => {
    if (!dir || seenDirs.has(dir)) return;
    seenDirs.add(dir);
    const exe = join(dir, platform === "win32" ? "gentle-ai.exe" : "gentle-ai");
    if (!existsSync(exe)) return;
    if (platform !== "win32") {
      try { accessSync(exe, constants.X_OK); } catch { return; } // shell would skip it too
    }
    const p = probe(exe);
    vendor.push({ path: exe, version: p?.ok !== false ? (p?.version?.text ?? null) : null, parsed: p?.ok !== false ? (p?.version ?? null) : null });
  };
  if (platform !== "win32") {
    const callerDirs = (env.PATH ?? "").split(":").filter(Boolean);
    const onPath = new Set(callerDirs);
    const refreshDirs = gentleCandidates(env, platform, home, agentDir).filter((d) => !onPath.has(d));
    // refresh prepends sequentially in array order: last prepended ends first.
    for (const dir of [...refreshDirs].reverse()) consider(dir);
    for (const dir of callerDirs) consider(dir);
    consider("/usr/local/bin"); // resolve_gentle_ai_cli's explicit fallback
  } else {
    for (const dir of gentleCandidates(env, platform, home, agentDir)) consider(dir);
  }
  // First existing vendor executable in effective order wins, even when its
  // probe fails: it is the binary the refreshed PATH would execute.
  // Platform precedence mirrors each installer's own resolver: PowerShell
  // checks PATH first (Resolve-GentleAiCli Test-Cmd), while Bash resolves
  // through the refreshed PATH where vendor dirs were prepended.
  if (platform === "win32" && fromPath) {
    const trusted = fromPath.ok !== false;
    return { executable: "gentle-ai (PATH)", version: trusted ? (fromPath.version?.text ?? null) : null, parsed: trusted ? fromPath.version : null, vendor, pathProbe };
  }
  const first = vendor[0];
  if (first) return { executable: first.path, version: first.version, parsed: first.parsed, vendor, pathProbe };
  if (fromPath) {
    const trusted = fromPath.ok !== false;
    return { executable: "gentle-ai (PATH)", version: trusted ? (fromPath.version?.text ?? null) : null, parsed: trusted ? fromPath.version : null, vendor, pathProbe };
  }
  return { executable: null, version: null, parsed: null, vendor, pathProbe };
}

const comp = (fields) => ({
  owner: "setup-ai", desired: null, resolved: null, installed: null,
  registered: null, runtime: null, executable: null, evidence: null,
  conflict: null, state: "NOT_RUN", ...fields,
  installed: redactText(fields.installed ?? null),
  registered: redactText(fields.registered ?? null),
  executable: redactText(fields.executable ?? null),
  evidence: redactText(fields.evidence ?? null),
});

export function collectLifecycle(opts = {}) {
  const rawEnv = opts.env ?? process.env;
  const platform = opts.platform ?? process.platform;
  const home = opts.home ?? homedir();
  const pkgRoot = opts.pkgRoot ?? null;
  // Mirror the installer's WSL guard: Windows interop PATH entries (/mnt/*)
  // are stripped before any tool resolves, so probes must not see them.
  let isWsl = false;
  if (platform !== "win32") {
    if (rawEnv.WSL_DISTRO_NAME) isWsl = true;
    else { try { isWsl = /microsoft/i.test(readFileSync("/proc/version", "utf8")); } catch { isWsl = false; } }
  }
  const env = isWsl && rawEnv.PATH
    ? { ...rawEnv, PATH: rawEnv.PATH.split(":").filter((e) => !e.startsWith("/mnt/")).join(":") }
    : rawEnv;
  const probe = opts.probeVersion ?? ((exe, args = ["--version"]) => probeVersion(exe, args, 4000, env));
  // Selective collection: commands that do not emit probe-backed, receipt,
  // or last-run sections must not pay for spawning version probes up front.
  // Defaults preserve the full snapshot (menu screen, existing callers).
  const wantProbes = opts.probes !== false;
  const wantReceipts = opts.receipts !== false;
  const wantLastRun = opts.lastRun !== false;
  const logDir = defaultLogDir(env, platform, home);
  const stateDir = defaultStateDir(env, platform, home);
  const agentDir = piAgentDir(env, home);
  const settings = readSettings(agentDir);
  let receipts = [];
  let receiptsUnreadable = false;
  if (wantReceipts) { try { receipts = readReceipts(stateDir, agentDir); } catch { receiptsUnreadable = true; } }
  const liveSources = new Set(settings.packages.map(entrySource).filter(Boolean));
  const liveSourceList = settings.packages.map(entrySource).filter(Boolean);
  // Ownership requires exactly one live registration for the identity: with
  // duplicates the installer reports blocked, never owned.
  const liveCountByIdentity = new Map();
  for (const s of liveSourceList) {
    const id = installerIdentity(s, agentDir);
    if (id) liveCountByIdentity.set(id, (liveCountByIdentity.get(id) ?? 0) + 1);
  }
  const enrichedReceipts = receipts.map((r) => ({
    ...r,
    // Ownership readback fails closed on a schema-invalid registry: no
    // receipt is live unless settings parsed to a valid packages array.
    live: settings.status === "ok" && !r.invalid && liveSources.has(r.source) && liveCountByIdentity.get(installerIdentity(r.source, agentDir)) === 1,
  }));
  const ownedIdentities = new Set(
    enrichedReceipts.filter((r) => r.live).map((r) => r.identity.toLowerCase()).filter(Boolean),
  );
  const { lastRun, reports, moduleOutcomes } = wantLastRun ? readLastRun(logDir) : { lastRun: null, reports: [], moduleOutcomes: {} };
  let logsUnreadable = false;
  if (wantLastRun) { try { readdirSync(logDir); } catch (e) { logsUnreadable = e?.code !== "ENOENT"; } } // absent dir = no runs yet, not an error
  const findings = [];
  const components = [];

  const finding = (id, component, severity, message, remediation) =>
    findings.push({ id, component: redactText(component), severity, message: redactText(message), remediation: redactText(remediation) });

  if (receiptsUnreadable) {
    finding("receipts-unreadable", "ownership", "error", `ownership receipts directory could not be read: ${join(stateDir, "ownership", "pi-packages")}`, "fix directory permissions; unreadable evidence is never treated as no receipts");
  }
  if (logsUnreadable) {
    finding("logs-unreadable", "report", "error", `log directory could not be read: ${logDir}`, "fix directory permissions; unreadable evidence is never treated as no runs");
  } else if (lastRun?.outcome === "unreadable") {
    finding("logs-unreadable", "report", "error", `newest log file could not be read: ${lastRun.file}`, "fix file permissions; an unreadable newest log is never silently skipped for an older run");
  }

  let piResolved = false;
  let piVersion = null;
  const pewIdentity = "npm:pi-extensible-workflows";
  if (wantProbes) {
  // --- pi itself -----------------------------------------------------------
  // The Bash installer prepends ~/.pi/bin before resolving pi, so it wins
  // over the caller's PATH whenever it exists and is executable.
  let piProbeRaw = null;
  let piExecutable = null;
  if (platform !== "win32") {
    // refresh_installer_path prepends ~/.pi/bin and ~/.local/bin (in that
    // final order) ahead of the caller's PATH.
    for (const cand of [join(home, ".pi", "bin", "pi"), join(home, ".local", "bin", "pi")]) {
      let usable = false;
      try { accessSync(cand, constants.X_OK); usable = true; } catch { usable = false; }
      if (!usable) continue;
      piProbeRaw = probe(cand);
      piExecutable = cand;
      break;
    }
  }
  if (!piProbeRaw && !piExecutable) { piProbeRaw = probe("pi"); if (piProbeRaw) piExecutable = "pi (PATH)"; }
  const piProbe = piProbeRaw && piProbeRaw.ok !== false ? piProbeRaw : null;
  piResolved = piProbeRaw !== null; // binary resolved, even if its probe failed
  piVersion = piProbe?.version ?? null;
  const piBelowNative = piVersion ? compareVersions(piVersion, parseVersion("0.99.0")) < 0 : false;
  components.push(comp({
    id: "pi", label: "Pi coding agent", owner: "pi",
    desired: ">=0.99.0 (native MCP)",
    installed: piVersion?.text ?? null,
    executable: piExecutable,
    evidence: piProbe ? `pi --version: ${piProbe.version?.text ?? "unparseable"}` : (settings.status === "ok" ? agentDir : null),
    state: piVersion ? (piBelowNative ? "drift" : "ok") : settings.status === "ok" ? "drift" : "missing",
  }));
  if (piBelowNative) {
    finding("pi-below-native-mcp", "pi", "warn",
      `installed pi ${piVersion.text} is below 0.99.0 and does not prove native MCP support`,
      "update pi to >=0.99.0, or keep legacy adapter compatibility knowingly");
  }
  if (piProbe && !piVersion) {
    finding("pi-version-unparseable", "pi", "warn", "`pi --version` exited successfully but printed no parseable version", "check the pi installation on PATH");
  }
  if (!piProbe && settings.status === "ok") {
    finding("pi-not-on-path", "pi", "warn", "settings.json exists but `pi` is not resolvable on PATH", "install pi or fix PATH, then re-run doctor");
  }

  // --- gentle-ai CLI --------------------------------------------------------
  const ref = desiredGentleRef(env, pkgRoot);
  const gentle = resolveGentleAi(env, platform, home, probe, agentDir);
  const gentleStale = ref && gentle.executable && (!gentle.parsed || compareVersions(gentle.parsed, ref) < 0);
  const vendorNewer = gentle.vendor.find((v) => v.parsed && ref && compareVersions(v.parsed, ref) >= 0);
  components.push(comp({
    id: "gentle-ai", label: "gentle-ai CLI", owner: "gentle-ai",
    desired: ref ? `minimum-compatible ${ref.text}` : "unverified (no parseable GENTLE_AI_REF policy)",
    installed: gentle.version,
    executable: gentle.executable,
    evidence: gentle.executable ? `${gentle.executable} --version` : null,
    conflict: gentleStale ? (vendorNewer ? "shadowed-binary" : "stale-cli") : null,
    state: !gentle.executable ? "missing" : gentleStale ? "conflict" : gentle.parsed && ref ? "ok" : "drift",
  }));
  if (!ref && gentle.executable) {
    finding("gentle-policy-unverified", "gentle-ai", "warn",
      "no parseable GENTLE_AI_REF minimum-compatible policy could be resolved; the effective CLI version was not verified against a policy",
      "check GENTLE_AI_REF in the environment and setup-ai.sh");
  }
  if (gentleStale) {
    finding(vendorNewer ? "gentle-ai-shadowed" : "gentle-ai-stale", "gentle-ai", "error",
      `effective gentle-ai is ${gentle.version ?? "unprobeable"}, below the pinned ${ref.text}${vendorNewer ? `; a compliant binary exists at ${vendorNewer.path}` : ""}`,
      "re-run setup-ai (gentle-ai module refreshes below-policy CLIs before the configurator runs)");
  }
  if (ref && !gentleStale && gentle.pathProbe && (!gentle.pathProbe.parsed || compareVersions(gentle.pathProbe.parsed, ref) < 0) && gentle.vendor.length) {
    finding("gentle-ai-caller-path-stale", "gentle-ai", "warn",
      "the gentle-ai on the caller's PATH is below the pinned policy or unprobeable; the installer would use the vendor binary instead, but interactive shells still resolve the stale one",
      "refresh PATH in your shell profile or remove the stale binary");
  }
  if (!gentle.executable && ref) {
    finding("gentle-ai-missing", "gentle-ai", "warn", "gentle-ai CLI not found on PATH or vendor directories", "run setup-ai --only gentle-ai");
  }

  // --- registrations in pi settings ----------------------------------------
  const pewSpecs = registeredSpecs(settings, pewIdentity);
  const pinnedVer = env.PI_WORKFLOW_VERSION?.trim() || null;
  const dotenvDir = env.DOTENV_DIR || join(home, "git", "personale", "pi.dev", "pi-dotenv");
  // Every present root must carry the retry artifact both installers verify
  // (dist/src/io.js with the renameWithRetry marker), not just package.json.
  const pewRoot = (label, dir) => {
    if (!existsSync(join(dir, "package.json"))) return null;
    const version = readJsonVersion(dir);
    // Present but malformed/unreadable: the installers reject this copy, so
    // it must surface as a finding instead of being filtered out of `ok`.
    if (!version) return { label, version: null, invalid: true, artifact: false };
    let artifact = false;
    try { artifact = readFileSync(join(dir, "dist", "src", "io.js"), "utf8").includes("renameWithRetry"); } catch { artifact = false; }
    return { label, version, artifact };
  };
  const pewInstalledRoots = [
    pewRoot("pi npm root", join(agentDir, "npm", "node_modules", "pi-extensible-workflows")),
    pewRoot("pi extensions root", join(agentDir, "extensions", "node_modules", "pi-extensible-workflows")),
    pewRoot("dotenv-local root", join(dotenvDir, "pi", "agent", "extensions", "pi-ext-workflows", "node_modules", "pi-extensible-workflows")),
  ].filter(Boolean);
  const pewInvalidRoots = pewInstalledRoots.filter((r) => r.invalid);
  const pewDrift = new Set(pewInstalledRoots.map((r) => r.version).filter(Boolean)).size > 1 || pewInvalidRoots.length > 0;
  const pewManagedInstalled = pewInstalledRoots.some((r) => r.label === "pi npm root");
  const pewExtensionsInstalled = pewInstalledRoots.some((r) => r.label === "pi extensions root");
  const pewManagedArtifact = pewInstalledRoots.find((r) => r.label === "pi npm root")?.artifact ?? false;
  const dotenvExtDir = join(dotenvDir, "pi", "agent", "extensions", "pi-ext-workflows");
  const pewDotenvMissing = existsSync(dotenvExtDir) && !pewInstalledRoots.some((r) => r.label === "dotenv-local root");
  const pewArtifactMissingRoots = pewInstalledRoots.filter((r) => !r.artifact);
  const pewPinnedSpecs = pewSpecs.filter((s) => s !== pewIdentity);
  const pewPinMismatch = Boolean(pinnedVer) && pewSpecs.length > 0 && !pewSpecs.includes(`${pewIdentity}@${pinnedVer}`);
  const pewInstalledMismatch = Boolean(pinnedVer) && pewInstalledRoots.some((r) => r.version !== pinnedVer);
  // Policy sync converts a pin ONLY when it equals the version resolved at
  // install time. Doctor cannot resolve that version offline, so a pin
  // matching the currently installed version is reported as such — never as
  // a proven migration or an ownership claim.
  const pewInstalledVer = pewInstalledRoots.find((r) => r.label === "pi npm root")?.version ?? null;
  const pewPinAtInstalled = Boolean(pewInstalledVer) && pewSpecs.includes(`${pewIdentity}@${pewInstalledVer}`) && !pewSpecs.includes(pewIdentity);
  const pewOwnedStalePin = Boolean(pewInstalledVer) && !pinnedVer && ownedIdentities.has(pewIdentity)
    && pewPinnedSpecs.length > 0 && !pewSpecs.includes(`${pewIdentity}@${pewInstalledVer}`) && !pewSpecs.includes(pewIdentity);
  const pewUserPinMismatch = !pinnedVer && pewPinnedSpecs.length > 0 && Boolean(pewInstalledVer)
    && !pewSpecs.includes(`${pewIdentity}@${pewInstalledVer}`) && !pewSpecs.includes(pewIdentity)
    && !ownedIdentities.has(pewIdentity);
  const pewConflict = pewSpecs.length > 1 ? "duplicate-registration"
    : pewPinMismatch || pewInstalledMismatch || pewOwnedStalePin ? "stale-pin"
      : pewDrift ? "version-drift" : null;
  components.push(comp({
    id: "pi-extensible-workflows", label: "Pi Extensible Workflows", owner: "pi",
    desired: pinnedVer ? `pinned npm:pi-extensible-workflows@${pinnedVer}` : "floating npm:pi-extensible-workflows",
    installed: pewInstalledRoots.map((r) => `${r.label}=${r.version ?? "INVALID"}`).join(", ") || null,
    registered: pewSpecs.length ? pewSpecs.join(", ") : null,
    evidence: settings.status === "ok" ? settings.path : null,
    conflict: pewConflict,
    state: settings.status !== "ok" ? "NOT_RUN" : !pewSpecs.length ? "missing" : pewConflict ? "conflict" : pewManagedInstalled && pewExtensionsInstalled && pewManagedArtifact && !pewArtifactMissingRoots.length && !pewDotenvMissing && !pewUserPinMismatch && !( !pinnedVer && pewPinAtInstalled) ? "ok" : "drift",
  }));
  if (pewSpecs.length && pewManagedInstalled && !pewExtensionsInstalled) {
    finding("pew-extensions-root-missing", "pi-extensible-workflows", "warn",
      "managed root is installed but the extensions root (also provisioned by both installers) has no package", "re-run the pi-workflows module to provision every root");
  }
  if (pewDotenvMissing) {
    finding("pew-dotenv-root-missing", "pi-extensible-workflows", "warn",
      "the dotenv extension directory exists but the dotenv-local PEW package is missing; both installers provision that root", "re-run the pi-workflows module to provision the dotenv-local root");
  }
  for (const r of pewInvalidRoots) {
    finding("pew-root-invalid", "pi-extensible-workflows", "error",
      `${r.label} has a malformed or unreadable pi-extensible-workflows/package.json; both installers reject this copy`, "re-run the pi-workflows module to reinstall every root");
  }
  for (const r of pewArtifactMissingRoots) {
    finding("pew-artifact-missing", "pi-extensible-workflows", "warn",
      `${r.label} has pi-extensible-workflows/package.json but no dist/src/io.js renameWithRetry artifact; both installers reject this copy`, "re-run the pi-workflows module to reinstall every root");
  }
  if (pewSpecs.length && pewInstalledRoots.length && !pewManagedInstalled) {
    finding("pew-managed-root-missing", "pi-extensible-workflows", "warn",
      "PEW is registered and present in a secondary root, but the managed npm root Pi loads it from has no installed package", "run the pi-workflows module to install into the managed root");
  }
  if (pewSpecs.length && !pewInstalledRoots.length) {
    finding("pew-registered-not-installed", "pi-extensible-workflows", "warn",
      "PEW is registered but no installed package.json exists in any known root", "run the pi-workflows module to install the registered package");
  }
  if (pewSpecs.length > 1) {
    finding("pew-duplicate-registration", "pi-extensible-workflows", "error",
      `${pewSpecs.length} PEW registrations: ${pewSpecs.join(", ")}`, "keep exactly one registration; the others are removed by the registration policy sync");
  }
  if (pewUserPinMismatch) {
    finding("pew-pin-installed-mismatch", "pi-extensible-workflows", "warn",
      `registration is pinned (${pewPinnedSpecs.join(", ")}) but every installed root is at ${pewInstalledVer}; the registration does not describe what is installed`,
      "leave the pin as a user choice, or re-register at the installed version to float");
  }
  if (pewPinnedSpecs.length && !pinnedVer && !pewPinAtInstalled && !pewUserPinMismatch) {
    finding("pew-pin-preserved", "pi-extensible-workflows", "warn",
      `registration is pinned (${pewPinnedSpecs.join(", ")}); the policy sync preserves pins at other versions untouched (only a pin at the just-resolved version migrates)`,
      "leave as-is, or remove the pin yourself to follow the floating channel");
  }
  if (pewInstalledMismatch) {
    finding("pew-installed-version-mismatch", "pi-extensible-workflows", "error",
      `installed roots (${pewInstalledRoots.map((r) => `${r.label}=${r.version}`).join(", ")}) do not match PI_WORKFLOW_VERSION=${pinnedVer}`,
      "re-run the pi-workflows module to install the pinned version into every root");
  }
  if (pewPinMismatch) {
    finding("pew-pin-mismatch", "pi-extensible-workflows", "error",
      `registration (${pewSpecs.join(", ")}) does not match the explicit PI_WORKFLOW_VERSION pin ${pinnedVer}`,
      "re-run the pi-workflows module to register the pinned spec, or unset PI_WORKFLOW_VERSION");
  }
  if (pewOwnedStalePin) {
    finding("pew-owned-stale-pin", "pi-extensible-workflows", "error",
      `installer-owned registration is pinned (${pewPinnedSpecs.join(", ")}) at a version different from the installed ${pewInstalledVer}; the floating policy cannot apply while the pin persists and the sync preserves pins at other versions`,
      "remove the pin yourself to float, or adopt the installed version explicitly");
  }
  if (!pinnedVer && pewPinAtInstalled) {
    const owned = ownedIdentities.has(pewIdentity);
    finding("pew-pin-at-installed", "pi-extensible-workflows", "warn",
      `registration is pinned at the currently installed version (${pewPinnedSpecs.join(", ")})${owned ? " with a valid ownership receipt" : " with no setup-ai ownership receipt"}; the policy sync migrates a pin only if that version is still the just-resolved one at the next run, which doctor does not resolve offline`,
      "leave it, remove the pin yourself to float immediately, or re-run the pi-workflows module");
  }
  if (pewDrift) {
    finding("pew-version-drift", "pi-extensible-workflows", "warn",
      `installed roots disagree: ${pewInstalledRoots.map((r) => `${r.label}=${r.version}`).join(", ")}`,
      "re-run the pi-workflows module so every root resolves the same version");
  }
  } // wantProbes

  const gentlePiSpecs = registeredSpecs(settings, "npm:gentle-pi");
  // Registration alone is not an install: the installers also verify the
  // package in the managed root and its .gentle-ai review binary on disk.
  const gentlePiDir = join(agentDir, "npm", "node_modules", "gentle-pi");
  const gentlePiInstalled = existsSync(join(gentlePiDir, "package.json"));
  let gentlePiBinary = false;
  try {
    for (const sub of readdirSync(join(gentlePiDir, ".gentle-ai"))) {
      for (const n of readdirSync(join(gentlePiDir, ".gentle-ai", sub))) {
        if (n.startsWith("gentle-ai") && statSync(join(gentlePiDir, ".gentle-ai", sub, n)).isFile()) { gentlePiBinary = true; break; }
      }
      if (gentlePiBinary) break;
    }
  } catch { gentlePiBinary = false; }
  components.push(comp({
    id: "gentle-pi", label: "gentle-pi harness", owner: "gentle-ai",
    desired: "npm:gentle-pi registered exactly once, installed, review binary present",
    installed: gentlePiInstalled ? (gentlePiBinary ? "package+binary" : "package only") : null,
    registered: gentlePiSpecs.length ? gentlePiSpecs.join(", ") : null,
    evidence: settings.status === "ok" ? settings.path : null,
    conflict: gentlePiSpecs.length > 1 ? "duplicate-registration" : null,
    state: settings.status !== "ok" ? "NOT_RUN" : gentlePiSpecs.length > 1 ? "conflict" : gentlePiSpecs.length === 1 ? (gentlePiInstalled && gentlePiBinary ? "ok" : "drift") : "missing",
  }));
  if (gentlePiSpecs.length > 1) {
    finding("gentle-pi-duplicate", "gentle-pi", "error", `${gentlePiSpecs.length} gentle-pi registrations`, "keep one registration");
  }
  if (gentlePiSpecs.length === 1 && !gentlePiInstalled) {
    finding("gentle-pi-not-installed", "gentle-pi", "warn", "gentle-pi is registered but no package exists in the managed npm root", "re-run the gentle-ai module to install it");
  }
  if (gentlePiSpecs.length === 1 && gentlePiInstalled && !gentlePiBinary) {
    finding("gentle-pi-binary-missing", "gentle-pi", "warn", "gentle-pi package is present but its .gentle-ai review binary is missing; the installers reject this installation", "re-run the gentle-ai module so its install scripts rebuild the review binary");
  }

  const adapterSpecs = registeredSpecs(settings, "npm:pi-mcp-adapter");
  const nativeMcp = piVersion ? compareVersions(piVersion, parseVersion("0.99.0")) >= 0 : null;
  components.push(comp({
    id: "pi-mcp-adapter", label: "pi-mcp-adapter (retired)", owner: "pi",
    desired: nativeMcp ? "absent (Pi native MCP)" : "unknown (pi version unproven)",
    registered: adapterSpecs.length ? adapterSpecs.join(", ") : null,
    evidence: settings.status === "ok" ? settings.path : null,
    conflict: adapterSpecs.length > 1 ? "duplicate-registration" : adapterSpecs.length && nativeMcp ? "retired-present" : null,
    state: settings.status !== "ok" ? "NOT_RUN" : adapterSpecs.length > 1 ? "conflict" : adapterSpecs.length ? (nativeMcp ? "conflict" : "drift") : "ok",
  }));
  if (adapterSpecs.length > 1) {
    finding("adapter-duplicate", "pi-mcp-adapter", "error",
      `pi-mcp-adapter registered ${adapterSpecs.length} times (${adapterSpecs.join(", ")})`, "keep at most one registration, and remove it entirely under native MCP");
  }
  if (adapterSpecs.length && nativeMcp) {
    finding("retired-adapter-present", "pi-mcp-adapter", "error",
      "retired pi-mcp-adapter is registered while Pi ships native MCP", "remove the registration (the gentle-ai module prunes it)");
  } else if (adapterSpecs.length) {
    finding("retired-adapter-unproven", "pi-mcp-adapter", "warn",
      "pi-mcp-adapter is registered but the installed Pi version could not prove native MCP support", "verify with `pi --version`, then remove the adapter if Pi >= 0.99.0");
  }

  // Mirror Assert-EngramMcpConvergence: gentle-engram registered exactly
  // once in pi settings packages; mcp.json (when present) must stay readable
  // with its servers preserved. Server names only — never secrets.
  const engramSpecs = registeredSpecs(settings, "npm:gentle-engram");
  const mcpPath = join(agentDir, "mcp.json");
  let mcpStatus = "absent";
  let mcpServers = [];
  let mcpRegular = false;
  try { mcpRegular = lstatSync(mcpPath).isFile(); } catch { mcpRegular = false; }
  if (existsSync(mcpPath) && !mcpRegular) mcpStatus = "invalid";
  else if (existsSync(mcpPath)) {
    try {
      const parsedMcp = JSON.parse(readFileSync(mcpPath, "utf8"));
      mcpStatus = "ok";
      if (parsedMcp?.mcpServers && typeof parsedMcp.mcpServers === "object") mcpServers = Object.keys(parsedMcp.mcpServers);
    } catch {
      mcpStatus = "invalid";
    }
  }
  components.push(comp({
    id: "engram-mcp", label: "Engram MCP (gentle-engram)", owner: "engram",
    desired: "npm:gentle-engram registered exactly once; mcp.json preserved",
    registered: engramSpecs.length ? engramSpecs.join(", ") : null,
    evidence: settings.status === "ok" ? `${settings.path}; mcp.json ${mcpStatus}${mcpServers.length ? ` servers=${mcpServers.join(",")}` : ""}` : null,
    conflict: engramSpecs.length > 1 ? "duplicate-registration" : mcpStatus === "invalid" ? "config-drift" : null,
    state: settings.status !== "ok" ? "NOT_RUN" : engramSpecs.length > 1 || mcpStatus === "invalid" ? "conflict" : engramSpecs.length === 1 ? "ok" : "missing",
  }));
  if (engramSpecs.length > 1) {
    finding("engram-duplicate", "engram-mcp", "error", `gentle-engram registered ${engramSpecs.length} times (${engramSpecs.join(", ")})`, "keep exactly one registration; unrelated registrations are preserved");
  }
  if (settings.status === "ok" && engramSpecs.length === 0) {
    finding("engram-not-registered", "engram-mcp", "warn", "gentle-engram is not registered in pi settings", "run the gentle-ai module to register it");
  }
  if (mcpStatus === "invalid") {
    finding("mcp-json-invalid", "engram-mcp", "error", `mcp.json is malformed: ${mcpPath}`, "fix the JSON by hand; setup-ai never rewrites it");
  }
  // Generic duplicate readback for every other registered identity; the
  // contract packages above already report their own duplicates as errors.
  if (settings.status === "ok") {
    const handled = new Set([pewIdentity, "npm:gentle-pi", "npm:gentle-engram", "npm:pi-mcp-adapter"]);
    const byIdentity = new Map();
    for (const s of settings.packages.map(entrySource).filter(Boolean)) {
      // Group by the raw identity: redacted identities would collapse
      // distinct credential-bearing sources into a false duplicate.
      const id = packageIdentity(s, agentDir);
      byIdentity.set(id, [...(byIdentity.get(id) ?? []), s]);
    }
    for (const [identity, specs] of byIdentity) {
      if (specs.length > 1 && !handled.has(identity)) {
        // Display identity derives from the redacted spec: the raw identity
        // truncates a credential URL at its userinfo @ and would leak it.
        const displayId = packageIdentity(redactText(specs[0]), agentDir) ?? identity;
        finding("duplicate-package-registration", displayId, "warn",
          `${displayId} registered ${specs.length} times (${specs.join(", ")})`,
          "keep exactly one registration per package");
      }
    }
  }
  if (settings.status === "invalid") {
    finding("settings-invalid", "pi", "error",
      settings.schemaProblem ? `settings.json has an invalid schema (${settings.schemaProblem}) and was left untouched: ${settings.path}` : `settings.json is malformed and was left untouched: ${settings.path}`,
      "fix settings.json by hand; setup-ai never rewrites an invalid file");
  }

  // Per-module observed state: modules backed by a component above report
  // that component's readback state; the rest have no installer receipt
  // readback and are honestly NOT_RUN rather than guessed.
  const componentByModule = { pi: "pi", "gentle-ai": "gentle-ai", "pi-workflows": "pi-extensible-workflows" };
  // The gentle-ai MODULE is only as healthy as its CLI plus the gentle-pi
  // registration it must leave in valid settings.
  const stateRank = { ok: 0, NOT_RUN: 1, drift: 2, missing: 3, failed: 4, conflict: 5 };
  const worstOf = (...states) => states.reduce((a, b) => ((stateRank[b] ?? 1) > (stateRank[a] ?? 1) ? b : a));
  const modules = (opts.modules ?? []).map((m) => {
    const c = components.find((x) => x.id === (componentByModule[m.name] ?? m.name));
    if (m.name === "gentle-ai" && c) {
      // Without pi the installers permit a CLI-only gentle-ai run: the module
      // state is then solely the CLI readback.
      if (!piResolved) return { id: m.name, core: Boolean(m.core), state: c.state, evidence: "CLI-only (pi absent) component readback" };
      const gp = components.find((x) => x.id === "gentle-pi");
      const engram = components.find((x) => x.id === "engram-mcp");
      const adapter = components.find((x) => x.id === "pi-mcp-adapter");
      const settingsState = settings.status === "ok" ? "ok" : settings.status === "invalid" ? "conflict" : "missing";
      return { id: m.name, core: Boolean(m.core), state: worstOf(c.state, gp?.state ?? "NOT_RUN", engram?.state ?? "NOT_RUN", adapter?.state ?? "NOT_RUN", settingsState), evidence: "gentle-ai CLI + gentle-pi/Engram/MCP convergence + settings readback" };
    }
    if (c) return { id: m.name, core: Boolean(m.core), state: c.state, evidence: `component ${c.id} readback` };
    const outcome = moduleOutcomes[m.name];
    // Historical outcome bytes are NOT current-state evidence: a module
    // removed after that run is still `ok` in its last summary. Label the
    // state after its source so nobody reads it as a live readback.
    return outcome
      ? { id: m.name, core: Boolean(m.core), state: `last-run-${outcome}`, evidence: `historical run outcome, not a live readback (${lastRun.file})` }
      : { id: m.name, core: Boolean(m.core), state: "NOT_RUN", evidence: null };
  });

  return {
    schema: SCHEMA_VERSION,
    generatedAt: new Date().toISOString(),
    logDir, stateDir, piAgentDir: agentDir,
    settings: { status: settings.status, path: settings.path, packages: settings.packages.length },
    components, modules, findings,
    // Receipt identities truncate a credential URL at its userinfo @, so
    // the @-anchored redaction cannot see them. Scrub the recorded
    // identity's authority segment in place when (and only when) its
    // source carried userinfo: scheme/path stay visible so an invalid
    // receipt's mismatch remains exposed, the credential does not.
    receipts: enrichedReceipts.map((r) => {
      const source = redactText(r.source);
      let identity = redactText(r.identity);
      if (source && source !== r.source && typeof identity === "string") {
        identity = identity.replace(/^(.*:\/\/)[^/\s@]+/, "$1***");
      }
      return { ...r, identity, source };
    }),
    lastRun, reports,
  };
}

// Deterministic reconciliation preview: observed module state -> proposed
// operation. Historical (last-run-*) and absent evidence never upgrade to a
// live action; conflict blocks until its Doctor finding is resolved by
// hand. Pure: same snapshot in, same actions out, nothing applied.
export function planActions(snapshotModules = [], components = [], settings = null, receipts = [], pinnedVer = null) {
  const liveReceiptIdentities = new Set(receipts.filter((r) => r.live).map((r) => r.identity));
  const byId = {};
  const compById = new Map(components.map((c) => [c.id, c]));
  // Same module->component readback mapping collectLifecycle uses.
  const componentByModule = { pi: "pi", "gentle-ai": "gentle-ai", "pi-workflows": "pi-extensible-workflows" };
  for (const m of snapshotModules) {
    const observedState = m.state ?? "NOT_RUN";
    const comp = compById.get(componentByModule[m.id] ?? m.id) ?? null;
    // A retired adapter is pruned by the gentle-ai module itself, so it
    // never blocks the refresh remedy; other sibling conflicts do.
    const gentleAiBlockedByOthers = m.id === "gentle-ai" && (settings?.status === "invalid"
      || ["gentle-pi", "engram-mcp"].some((id) => compById.get(id)?.state === "conflict")
      || (compById.get("pi-mcp-adapter")?.state === "conflict" && compById.get("pi-mcp-adapter")?.conflict !== "retired-present"));
    const gentlePiAbsent = compById.get("gentle-pi") && !compById.get("gentle-pi").installed;
    const pewRegistered = typeof comp?.registered === "string" ? comp.registered.split(", ") : [];
    const pewPinnedSpec = pewRegistered.find((s) => s.startsWith("npm:pi-extensible-workflows@")) ?? null;
    const pewOwnedStalePin = m.id === "pi-workflows" && !pinnedVer && pewPinnedSpec && liveReceiptIdentities.has("npm:pi-extensible-workflows");
    let operation, risk, verification, rollback;
    if (observedState === "ok") {
      operation = "KEEP"; risk = "none"; verification = "observed component readback"; rollback = "n/a";
    } else if (observedState === "missing") {
      operation = "INSTALL"; risk = "medium (installs new software)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if (observedState === "drift" && m.id === "gentle-ai" && compById.get("gentle-pi") && !compById.get("gentle-pi").installed) {
      // The CLI is present but the gentle-pi package it must leave behind
      // is absent from the managed root: Doctor's remedy is installing it.
      operation = "INSTALL"; risk = "medium (installs new software)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if (observedState === "drift" && m.id === "gentle-ai" && typeof comp?.desired === "string" && comp.desired.startsWith("unverified")) {
      // No parseable version policy: neither need nor target is established.
      operation = "BLOCKED"; risk = "n/a (blocked)"; verification = "none until a parseable version policy exists"; rollback = "n/a";
    } else if (observedState === "drift" && comp && !comp.executable && (m.id === "pi" || m.id === "gentle-ai")) {
      // Drift because settings exist but no CLI executable resolves (e.g.
      // pi absent): that is an install, not an update. Package components
      // (pi-workflows) carry no executable by construction: still UPDATE.
      operation = "INSTALL"; risk = "medium (installs new software)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if (observedState === "drift" && m.id === "pi-workflows" && !(typeof comp?.installed === "string" && comp.installed.includes("pi npm root="))) {
      // No installed copy, or none in the managed root Pi loads from:
      // drift here needs an install into that root, not an update.
      operation = "INSTALL"; risk = "medium (installs new software)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if (observedState === "drift" && m.id === "pi-workflows" && typeof comp?.registered === "string" && comp.registered.split(", ").some((s) => s.startsWith("npm:pi-extensible-workflows@")) && !liveReceiptIdentities.has("npm:pi-extensible-workflows")) {
      // An unowned pin is a user decision the installer preserves; a rerun
      // will not reconcile it, so the preview must not promise an update.
      operation = "BLOCKED"; risk = "n/a (blocked)"; verification = "none until the pin decision is resolved"; rollback = "n/a";
    } else if (observedState === "drift") {
      operation = "UPDATE"; risk = "medium (changes installed versions)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if ((observedState === "conflict" || observedState === "failed") && (comp?.conflict === "stale-cli" || comp?.conflict === "shadowed-binary") && !gentleAiBlockedByOthers && gentlePiAbsent) {
      // The module rerun refreshes the CLI and installs the absent
      // gentle-pi package: the proposal must name the installation.
      operation = "INSTALL"; risk = "medium (installs new software and refreshes the installed CLI)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if ((observedState === "conflict" || observedState === "failed") && (comp?.conflict === "stale-cli" || comp?.conflict === "shadowed-binary") && !gentleAiBlockedByOthers) {
      // Doctor's own remedy for a stale/shadowed gentle-ai CLI is re-running
      // the module, which refreshes it: a proven installer action, not a
      // block - unless sibling readbacks conflict, which a refresh cannot fix.
      operation = "UPDATE"; risk = "medium (refreshes the installed CLI)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if ((observedState === "conflict" || observedState === "failed") && m.id === "pi-workflows" && pewOwnedStalePin) {
      operation = "BLOCKED"; risk = "n/a (blocked)"; verification = "none until the pin decision is resolved"; rollback = "n/a";
    } else if ((observedState === "conflict" || observedState === "failed") && m.id === "pi-workflows") {
      // Explicit-pin mismatch and root version drift reconcile by rerunning
      // the pi-workflows module (Doctor's stated remedy).
      operation = "UPDATE"; risk = "medium (changes installed versions)"; verification = "re-run doctor after apply"; rollback = "existing installer uninstall/receipt paths";
    } else if (observedState === "conflict" || observedState === "failed") {
      operation = "BLOCKED"; risk = "n/a (blocked)"; verification = "none until the conflict is resolved"; rollback = "n/a";
    } else {
      operation = "NOT_RUN"; risk = "n/a (no live evidence)"; verification = "none until live evidence exists"; rollback = "n/a";
    }
    byId[m.id] = { operation, observedState, evidence: redactText(m.evidence ?? null), risk, verification, rollback };
  }
  return byId;
}

export function lifecycleLines(snapshot) {
  const lines = [];
  lines.push(`logs: ${snapshot.logDir}`);
  lines.push(`settings: ${snapshot.settings.status} (${snapshot.settings.path})`);
  lines.push(`last run: ${snapshot.lastRun ? `${snapshot.lastRun.outcome ?? "unknown"} — ${snapshot.lastRun.file}` : "NOT RUN (no run_summary found)"}`);
  lines.push("");
  lines.push("components:");
  for (const c of snapshot.components) {
    const detail = [c.installed && `installed ${c.installed}`, c.registered && `registered ${c.registered}`, c.executable && c.executable]
      .filter(Boolean).join(" · ");
    lines.push(`  ${c.state.padEnd(8)} ${c.id}${detail ? ` — ${detail}` : ""}${c.conflict ? ` [${c.conflict}]` : ""}`);
  }
  lines.push("");
  lines.push(`findings: ${snapshot.findings.length}`);
  for (const f of snapshot.findings) lines.push(`  ${f.severity.padEnd(5)} ${f.id}: ${f.message}`);
  if (!snapshot.findings.length) lines.push("  none");
  lines.push("");
  const ownedReceipts = snapshot.receipts.filter((r) => !r.invalid && r.live).length;
  lines.push(`receipts: ${ownedReceipts} owned live registration(s) (${snapshot.receipts.length} receipt file(s) total); reports: ${snapshot.reports.length}`);
  return lines;
}
