// Lifecycle CLI regression suite: read-only commands over synthetic fixtures.
// Proves the result model, doctor findings/exit codes, JSON purity on stdout,
// disabled mutations, and that no fixture file is ever written.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { collectLifecycle, packageIdentity, parseVersion, planActions } from "../bin/lifecycle.mjs";
import { initState, reduce, view } from "../bin/menu.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const LAUNCHER = join(ROOT, "bin", "setup-ai.mjs");

function fixture({ settings, receipts = [], gentleVersion = "v5.2.0", roots = {}, mcpJson = null, piFakeVersion = null }) {
  const base = mkdtempSync(join(tmpdir(), "setup-ai-lifecycle-"));
  const home = join(base, "home");
  const bin = join(home, ".local", "bin");
  const state = join(base, "state");
  // defaultStateDir is platform-dependent (LOCALAPPDATA on win32, XDG elsewhere):
  // receipts must land where the reader for this platform actually looks.
  const stateRoot = process.platform === "win32" ? join(base, "localappdata", "setup-ai") : join(state, "setup-ai");
  const agent = join(base, "agent");
  const logs = join(base, "logs");
  for (const d of [bin, join(stateRoot, "ownership", "pi-packages"), join(agent, "npm", "node_modules", "pi-extensible-workflows"), join(agent, "extensions", "node_modules", "pi-extensible-workflows"), logs]) {
    mkdirSync(d, { recursive: true });
  }
  writeFileSync(join(bin, "gentle-ai"), `#!/bin/sh\nprintf "gentle-ai ${gentleVersion}\\n"\n`, { mode: 0o755 });
  chmodSync(join(bin, "gentle-ai"), 0o755);
  if (piFakeVersion) {
    writeFileSync(join(bin, "pi"), `#!/bin/sh\nprintf "pi ${piFakeVersion}\\n"\n`, { mode: 0o755 });
    chmodSync(join(bin, "pi"), 0o755);
  }
  for (const [root, v] of Object.entries(roots)) {
    writeFileSync(join(agent, root, "node_modules", "pi-extensible-workflows", "package.json"), JSON.stringify({ version: v }));
  }
  if (settings !== null) writeFileSync(join(agent, "settings.json"), typeof settings === "string" ? settings : JSON.stringify(settings, null, 2));
  if (mcpJson !== null) writeFileSync(join(agent, "mcp.json"), typeof mcpJson === "string" ? mcpJson : JSON.stringify(mcpJson, null, 2));
  for (const r of receipts) {
    // Installer receipts are named by sha256(identity); mirror that unless overridden.
    const digest = createHash("sha256").update(r.json.identity).digest("hex");
    writeFileSync(join(stateRoot, "ownership", "pi-packages", `${r.name ?? digest}.json`), JSON.stringify({ agentDir: process.platform === "win32" ? agent.toLowerCase() : agent, ...r.json }));
  }
  writeFileSync(join(logs, "setup_20261215T000000Z.jsonl"), [
    '{"ph":"base","ev":"step_result","meta":"module=base;status=installed"}',
    '{"ph":"node","ev":"step_result","meta":"module=node;status=failed"}',
    '{"ev":"run_summary","msg":"Run summary: outcome=failed;duration_seconds=9","summary":{"outcome":"failed","modules":[{"name":"node","status":"success"},{"name":"bun","status":"skipped"}]}}',
    "",
  ].join("\n"));
  writeFileSync(join(logs, "engineering-report_20261215T000000Z.md"), "# report\n");
  const env = {
    HOME: home, USERPROFILE: home, XDG_STATE_HOME: join(state), LOCALAPPDATA: join(base, "localappdata"), PI_CODING_AGENT_DIR: agent, SETUP_AI_LOG_DIR: logs, GOBIN: "", GOPATH: "",
    PATH: [bin, "/usr/bin", "/bin"].join(process.platform === "win32" ? ";" : ":"), PI_WORKFLOW_VERSION: "",
  };
  const files = [];
  const walk = (d) => { for (const n of readdirSync(d, { withFileTypes: true })) { const p = join(d, n.name); n.isDirectory() ? walk(p) : files.push(p); } };
  walk(base);
  return { base, env, files: files.sort(), settingsFile: join(agent, "settings.json") };
}

const run = (fx, args) => spawnSync(process.execPath, [LAUNCHER, ...args], { encoding: "utf8", env: { ...process.env, ...fx.env }, timeout: 60000 });
const json = (fx, args) => { const r = run(fx, args); return { r, body: JSON.parse(r.stdout) }; };
const findingIds = (body) => body.findings.map((f) => f.id);
const comp = (body, id) => body.components.find((c) => c.id === id);

// identity mirrors the installer helper
assert.equal(packageIdentity("npm:pi-extensible-workflows@6.4.0"), "npm:pi-extensible-workflows");
assert.equal(packageIdentity("npm:@scope/pkg@1.0.0"), "npm:@scope/pkg");
assert.equal(packageIdentity("git:github.com/x/y"), "git:github.com/x/y");

// --- conflicted fixture: every finding fires, nothing is written -----------
{
  const fx = fixture({
    settings: {
      packages: ["npm:pi-extensible-workflows@6.4.0", "npm:pi-extensible-workflows@6.4.0", "npm:gentle-pi", "npm:gentle-pi", "npm:pi-mcp-adapter", "npm:gentle-engram", "npm:gentle-engram"],
    },
    mcpJson: { mcpServers: { unrelated: {} } },
    receipts: [{ json: { schemaVersion: 1, identity: "npm:pi-extensible-workflows", source: "npm:pi-extensible-workflows@6.4.0" } }],
    roots: { npm: "6.4.0", extensions: "6.2.2" },
  });
  const before = readFileSync(fx.settingsFile, "utf8");

  const doctor = json(fx, ["doctor", "--json"]);
  assert.equal(doctor.r.status, 1, "doctor exits 1 on error findings");
  assert.equal(doctor.body.command, "doctor");
  assert.equal(doctor.body.schema, 1);
  for (const id of ["pew-duplicate-registration", "pew-version-drift", "gentle-pi-duplicate", "engram-duplicate"]) {
    assert.ok(findingIds(doctor.body).includes(id), `missing finding ${id}: ${findingIds(doctor.body)}`);
  }
  assert.ok(findingIds(doctor.body).includes("retired-adapter-unproven") || findingIds(doctor.body).includes("retired-adapter-present"));
  assert.equal(comp(doctor.body, "pi-extensible-workflows").runtime, null, "runtime is never guessed");
  if (process.platform !== "win32") {
    // POSIX: the fake gentle-ai on PATH is probed for real. On Windows the
    // shell-script fake cannot execute; the injected-probe unit below covers it.
    assert.equal(comp(doctor.body, "gentle-ai").installed, "5.2.0");
    assert.ok(findingIds(doctor.body).includes("gentle-ai-stale"), findingIds(doctor.body).join(","));
  }

  const status = json(fx, ["status", "--json"]);
  assert.equal(status.r.status, 0);
  assert.ok(Array.isArray(status.body.modules) && status.body.modules.length > 20, "status carries the installer module registry");
  const piModule = status.body.modules.find((m) => m.id === "pi");
  assert.equal(piModule.state, comp(status.body, "pi").state, "component-backed modules mirror their component readback");
  assert.equal(status.body.modules.find((m) => m.id === "base").state, "last-run-ok", "historical outcomes are labelled, not live readback");
  assert.equal(status.body.modules.find((m) => m.id === "node").state, "last-run-ok", "run_summary modules[] overrides a failed step_result");
  assert.equal(status.body.modules.find((m) => m.id === "bun").state, "last-run-skipped");
  const statusText = run(fx, ["status"]);
  assert.match(statusText.stdout, /modules:/);
  assert.match(statusText.stdout, /last-run-ok\s+base/);
  assert.equal(status.body.modules.find((m) => m.id === "toon").state, "NOT_RUN");
  assert.equal(status.body.lastRun.outcome, "failed");
  assert.equal(comp(status.body, "engram-mcp").conflict, "duplicate-registration");

  const report = json(fx, ["report", "--json"]);
  assert.equal(report.r.status, 0);
  assert.equal(report.body.reports.length, 1);
  assert.equal(report.body.lastRun.outcome, "failed");

  const versions = json(fx, ["versions", "--json"]);
  assert.equal(versions.r.status, 0);
  assert.match(comp(versions.body, "gentle-ai").desired, /minimum-compatible v5\.3\.0/);

  const ownership = json(fx, ["ownership", "--json"]);
  assert.equal(ownership.r.status, 0);
  assert.equal(ownership.body.receipts[0].identity, "npm:pi-extensible-workflows");

  const plan = json(fx, ["plan", "--json", "--only", "pi,gentle-ai"]);
  assert.equal(plan.r.status, 0);
  assert.deepEqual(plan.body.modules.map((m) => m.name), ["pi", "gentle-ai"]);
  const barePlan = json(fx, ["plan", "--json"]);
  assert.ok(barePlan.body.modules.length > 0 && barePlan.body.modules.every((m) => m.core), "bare plan targets the core set like a bare install");

  const sync = json(fx, ["sync", "--json"]);
  assert.equal(sync.r.status, 2, "mutating commands are disabled with exit 2");
  assert.equal(sync.body.state, "disabled");

  // read-only: settings bytes and the whole fixture tree are untouched
  assert.equal(readFileSync(fx.settingsFile, "utf8"), before);
  const after = [];
  const walk = (d) => { for (const n of readdirSync(d, { withFileTypes: true })) { const p = join(d, n.name); n.isDirectory() ? walk(p) : after.push(p); } };
  walk(fx.base);
  assert.deepEqual(after.sort(), fx.files, "lifecycle commands created no files");
}

// --- pin at the resolved version migrates; other pins are preserved ----
{
  const owned = fixture({
    settings: { packages: ["npm:pi-extensible-workflows@6.4.0", "npm:gentle-engram"] },
    receipts: [{ json: { schemaVersion: 1, identity: "npm:pi-extensible-workflows", source: "npm:pi-extensible-workflows@6.4.0" } }],
    roots: { npm: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const d1 = json(owned, ["doctor", "--json"]);
  assert.ok(findingIds(d1.body).includes("pew-pin-at-installed"), findingIds(d1.body).join(","));
  assert.ok(!findingIds(d1.body).includes("pew-stale-pin"), "installed version is not proof of the just-resolved version");
  assert.equal(d1.r.status, 0, "pin-at-installed is advisory, not an error");

  const userPin = fixture({
    settings: { packages: ["npm:pi-extensible-workflows@6.4.0", "npm:gentle-engram"] },
    gentleVersion: "v5.3.0",
  });
  const d2 = json(userPin, ["doctor", "--json"]);
  assert.ok(findingIds(d2.body).includes("pew-pin-preserved"), findingIds(d2.body).join(","));
  assert.ok(!findingIds(d2.body).includes("pew-stale-pin"), "pins away from the resolved version are preserved, not stale");
  assert.equal(d2.r.status, 0, "warn-only doctor exits 0");
}

// --- malformed settings: reported, byte-identical afterwards ----------------
{
  const fx = fixture({ settings: "{not json", gentleVersion: "v5.3.0" });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("settings-invalid"));
  assert.equal(comp(d.body, "pi-extensible-workflows").state, "NOT_RUN");
  assert.equal(readFileSync(fx.settingsFile, "utf8"), "{not json");
}

// --- valid JSON, non-array packages: schema-invalid, not an empty registry --
{
  const fx = fixture({ settings: { packages: "npm:pi-extensible-workflows" }, gentleVersion: "v5.3.0" });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("settings-invalid"), findingIds(d.body).join(","));
  assert.equal(comp(d.body, "pi-extensible-workflows").state, "NOT_RUN");

  const sourceless = fixture({ settings: { packages: [{}] }, gentleVersion: "v5.3.0" });
  const d2 = json(sourceless, ["doctor", "--json"]);
  assert.ok(findingIds(d2.body).includes("settings-invalid"), "entries without a source are schema-invalid");
}

// --- unknown command / stray --json -----------------------------------------
{
  const fx = fixture({ settings: { packages: [] } });
  const unknown = run(fx, ["frobnicate"]);
  assert.equal(unknown.status, 2);
  assert.match(unknown.stderr, /Unknown command 'frobnicate'/);
  const stray = run(fx, ["--json"]);
  assert.equal(stray.status, 2);
  const badArg = run(fx, ["status", "--bogus"]);
  assert.equal(badArg.status, 2);
  const emptyOnly = run(fx, ["plan", "--only="]);
  assert.equal(emptyOnly.status, 2, "plan --only= must not become an unrestricted plan");
  const unknownModule = run(fx, ["plan", "--json", "--only", "nope-module"]);
  assert.equal(unknownModule.status, 2, "plan must reject unknown module names");
  const emptyCsv = run(fx, ["plan", "--json", "--only", ","]);
  assert.equal(emptyCsv.status, 2, "plan --only ',' is an empty selection, not a valid plan");
  const repeatedOnly = run(fx, ["plan", "--json", "--only", "pi", "--only=gentle-ai"]);
  assert.equal(repeatedOnly.status, 2, "repeated --only is rejected, not silently first-wins");
  const onlyOnStatus = run(fx, ["status", "--json", "--only", "pi"]);
  assert.equal(onlyOnStatus.status, 2, "--only is rejected outside plan");
}

// --- a receipt that fails installer validation confers no ownership --------
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows@6.4.0", "npm:gentle-engram"] },
    receipts: [{ name: "forged", json: { schemaVersion: 1, identity: "npm:pi-extensible-workflows", source: "npm:pi-extensible-workflows@6.4.0", agentDir: "/someone/elses/agent" } }],
    gentleVersion: "v5.3.0",
  });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(!findingIds(d.body).includes("pew-stale-pin"), "invalid receipt must not label a user pin installer-owned");
  assert.ok(findingIds(d.body).includes("pew-pin-preserved"), findingIds(d.body).join(","));
  const ownership = json(fx, ["ownership", "--json"]);
  assert.equal(ownership.body.receipts[0].invalid, true);

  const orphan = fixture({
    settings: { packages: ["npm:gentle-engram"] },
    receipts: [{ json: { schemaVersion: 1, identity: "npm:pi-extensible-workflows", source: "npm:pi-extensible-workflows@6.4.0" } }],
    gentleVersion: "v5.3.0",
  });
  const orphanOwnership = json(orphan, ["ownership", "--json"]);
  assert.equal(orphanOwnership.body.receipts[0].invalid, undefined, "orphan receipt is well-formed");
  assert.equal(orphanOwnership.body.receipts[0].live, false, "orphan receipt confers no ownership");
}

// --- collectLifecycle resolves the pinned ref from the shipped script -------
{
  const snap = collectLifecycle({ pkgRoot: ROOT, env: { ...process.env } });
  assert.ok(snap.components.find((c) => c.id === "gentle-ai").desired.includes("5.3.0"));
  assert.ok(snap.logDir.endsWith(join("setup-ai", "logs")));
}

// --- injected probe: gentle-ai policy on every platform ---------------------
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.2.0" });
  const probeVersion = (exe) => exe.includes("gentle-ai")
    ? { output: "gentle-ai v5.2.0", version: parseVersion("gentle-ai v5.2.0") } : null;
  const snap = collectLifecycle({ pkgRoot: ROOT, env: { ...process.env, ...fx.env }, home: fx.env.HOME, probeVersion });
  assert.equal(snap.components.find((c) => c.id === "gentle-ai").installed, "5.2.0");
  assert.ok(snap.findings.some((f) => f.id === "gentle-ai-stale"));
  // GENTLE_AI_REF override moves the policy, like the installer.
  const overridden = collectLifecycle({ pkgRoot: ROOT, env: { ...process.env, ...fx.env, GENTLE_AI_REF: "v5.2.0" }, home: fx.env.HOME, probeVersion });
  assert.ok(!overridden.findings.some((f) => f.id === "gentle-ai-stale"));
  assert.match(overridden.components.find((c) => c.id === "gentle-ai").desired, /5\.2\.0/);
}

// --- menu lifecycle screen ----------------------------------------------------
{
  const modules = [{ name: "pi", core: true, category: "Agents", desc: "pi" }];
  const cfg = { lifecycleLines: ["components:", "  ok pi", "findings: 1"] };
  let s = initState(modules);
  s = reduce(s, "l", modules, cfg);
  assert.equal(s.screen, "lifecycle");
  const text = view(s, modules, 80, cfg).join("\n").replace(/\x1b\[[0-9;]*m/g, "");
  assert.match(text, /Lifecycle \(read-only\)/);
  assert.match(text, /ok pi/);
  s = reduce(s, "\x1b", modules, cfg);
  assert.equal(s.screen, "preset");
}

// --- dry-run outcomes are not install evidence ------------------------------
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  writeFileSync(join(fx.env.SETUP_AI_LOG_DIR, "setup_20261215T000000Z.jsonl"), [
    '{"ph":"base","ev":"step_result","meta":"module=base;status=installed"}',
    '{"ev":"run_summary","msg":"Run summary: outcome=dry-run","summary":{"outcome":"dry-run","modules":[{"name":"base","status":"success"}]}}',
    "",
  ].join("\n"));
  const s = json(fx, ["status", "--json"]);
  assert.equal(s.body.modules.find((m) => m.id === "base").state, "NOT_RUN", "dry-run success must not read as installed");
}

// --- explicit pin mismatch is an error ---------------------------------------
{
  const fx = fixture({ settings: { packages: ["npm:pi-extensible-workflows@6.3.0", "npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  fx.env.PI_WORKFLOW_VERSION = "6.4.0";
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-pin-mismatch"), findingIds(d.body).join(","));
  assert.equal(d.r.status, 1);
}

// --- same git repo at two refs is one duplicated identity --------------------
{
  const fx = fixture({
    settings: { packages: ["git:github.com/x/y@v1", "git:github.com/x/y@v2", "npm:gentle-engram"] },
    gentleVersion: "v5.3.0",
  });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("duplicate-package-registration"), findingIds(d.body).join(","));
}

// --- secondary root present but managed root missing: drift, not ok ----------
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows", "npm:gentle-engram"] },
    roots: { extensions: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const s = json(fx, ["status", "--json"]);
  assert.equal(comp(s.body, "pi-extensible-workflows").state, "drift");
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-managed-root-missing"), findingIds(d.body).join(","));
}

// --- relative and absolute local specs of one package are duplicates --------
{
  const fx = fixture({ settings: { packages: ["./local-pkg", "npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  const settings = JSON.parse(readFileSync(fx.settingsFile, "utf8"));
  settings.packages = ["./local-pkg", join(fx.env.PI_CODING_AGENT_DIR, "local-pkg"), "npm:gentle-engram"];
  writeFileSync(fx.settingsFile, JSON.stringify(settings));
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("duplicate-package-registration"), findingIds(d.body).join(","));
}

// --- managed package.json without the io.js artifact is drift, not ok -------
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows", "npm:gentle-engram"] },
    roots: { npm: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const s = json(fx, ["status", "--json"]);
  assert.equal(comp(s.body, "pi-extensible-workflows").state, "drift");
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-artifact-missing"), findingIds(d.body).join(","));
}

// --- io.js without the renameWithRetry marker is still drift -----------------
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows", "npm:gentle-engram"] },
    roots: { npm: "6.4.0", extensions: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const ioDirs = ["npm", "extensions"].map((r) => join(fx.env.PI_CODING_AGENT_DIR, r, "node_modules", "pi-extensible-workflows", "dist", "src"));
  for (const ioDir of ioDirs) { mkdirSync(ioDir, { recursive: true }); writeFileSync(join(ioDir, "io.js"), "// no marker here\n"); }
  let s = json(fx, ["status", "--json"]);
  assert.equal(comp(s.body, "pi-extensible-workflows").state, "drift", "markerless io.js must not read ok");
  for (const ioDir of ioDirs) writeFileSync(join(ioDir, "io.js"), "export function renameWithRetry() {}\n");
  s = json(fx, ["status", "--json"]);
  assert.equal(comp(s.body, "pi-extensible-workflows").state, "ok");
}

// --- pi below the native-MCP floor is drift, with a finding -------------------
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.3.0", piFakeVersion: "0.98.0" });
  if (process.platform !== "win32") {
    const s = json(fx, ["status", "--json"]);
    assert.equal(comp(s.body, "pi").state, "drift");
    const d = json(fx, ["doctor", "--json"]);
    assert.ok(findingIds(d.body).includes("pi-below-native-mcp"), findingIds(d.body).join(","));
  }
}

// --- malformed secondary-root package.json is a finding, not filtered out ---
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows", "npm:gentle-engram"] },
    roots: { npm: "6.4.0", extensions: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const dotDir = join(fx.env.HOME, "git", "personale", "pi.dev", "pi-dotenv", "pi", "agent", "extensions", "pi-ext-workflows", "node_modules", "pi-extensible-workflows");
  mkdirSync(dotDir, { recursive: true });
  writeFileSync(join(dotDir, "package.json"), "{broken");
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-root-invalid"), findingIds(d.body).join(","));
}

// --- newest log without run_summary reads incomplete, not the older success --
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  writeFileSync(join(fx.env.SETUP_AI_LOG_DIR, "setup_20261216T000000Z.jsonl"), '{"ph":"base","ev":"command_start"}\n');
  const r = json(fx, ["report", "--json"]);
  assert.equal(r.body.lastRun.outcome, "incomplete");
}

// --- unparseable GENTLE_AI_REF leaves the policy unverified -------------------
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v9.9.9" });
  const probeVersion = (exe) => exe.includes("gentle-ai") ? { output: "gentle-ai v9.9.9", version: parseVersion("v9.9.9"), ok: true } : null;
  const snap = collectLifecycle({ env: { ...process.env, ...fx.env, GENTLE_AI_REF: "banana" }, home: fx.env.HOME, probeVersion });
  assert.match(snap.components.find((c) => c.id === "gentle-ai").desired, /unverified/);
  assert.equal(snap.components.find((c) => c.id === "gentle-ai").state, "drift");
  assert.ok(snap.findings.some((f) => f.id === "gentle-policy-unverified"));
}

// --- unowned pin at the resolved version: will migrate (warn), not stale ----
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows@6.4.0", "npm:gentle-engram"] },
    roots: { npm: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-pin-at-installed"), findingIds(d.body).join(","));
  assert.ok(!findingIds(d.body).includes("pew-stale-pin"), "no receipt, no installer-owned claim");
}

// --- a summary-less --help/--list log does not replace the last completed run -
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  writeFileSync(join(fx.env.SETUP_AI_LOG_DIR, "setup_20261217T000000Z.jsonl"), '{"ph":"bootstrap","ev":"start"}\n');
  const r = json(fx, ["report", "--json"]);
  assert.equal(r.body.lastRun.outcome, "failed", "older completed run stays last when the newest log is a --help/--list trace");
}

// --- dotenv extension dir without its PEW package is drift -------------------
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows", "npm:gentle-engram"] },
    roots: { npm: "6.4.0", extensions: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  mkdirSync(join(fx.env.HOME, "git", "personale", "pi.dev", "pi-dotenv", "pi", "agent", "extensions", "pi-ext-workflows"), { recursive: true });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-dotenv-root-missing"), findingIds(d.body).join(","));
}

// --- owned pin at a version other than the installed one blocks floating ----
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows@6.3.0", "npm:gentle-engram"] },
    receipts: [{ json: { schemaVersion: 1, identity: "npm:pi-extensible-workflows", source: "npm:pi-extensible-workflows@6.3.0" } }],
    roots: { npm: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-owned-stale-pin"), findingIds(d.body).join(","));
  assert.equal(d.r.status, 1);
}

// --- packages:null is an empty registry in both installers, not invalid ----
{
  const fx = fixture({ settings: { packages: null }, gentleVersion: "v5.3.0" });
  const s = json(fx, ["ownership", "--json"]);
  assert.equal(s.body.settings.status, "ok");
}

// --- unowned pin at a different version than installed: mismatch warning ----
{
  const fx = fixture({
    settings: { packages: ["npm:pi-extensible-workflows@6.3.0", "npm:gentle-engram"] },
    roots: { npm: "6.4.0", extensions: "6.4.0" },
    gentleVersion: "v5.3.0",
  });
  const d = json(fx, ["doctor", "--json"]);
  assert.ok(findingIds(d.body).includes("pew-pin-installed-mismatch"), findingIds(d.body).join(","));
  assert.ok(!findingIds(d.body).includes("pew-owned-stale-pin"));
}

// --- secret-bearing sources and hostile probe output never reach output ----
{
  const TOKEN = "SENTINELTOKEN123";
  const source = `git:https://${TOKEN}@github.com/owner/repo.git`;
  const identity = `git:https://${TOKEN}`.toLowerCase();
  // Dotted userinfo truncates to an identity that still carries the
  // credential; a dotless legitimate host must survive redaction intact.
  const dottedSource = "git:https://alice.name:correcthorsebattery@github.com/owner/two.git";
  const dottedIdentity = "git:https://alice.name:correcthorsebattery";
  const localSource = "git:https://localhost/repo.git";
  const fx = fixture({
    settings: { packages: [source, dottedSource, localSource, "npm:gentle-engram"] },
    receipts: [
      { json: { schemaVersion: 1, identity, source } },
      { json: { schemaVersion: 1, identity: dottedIdentity, source: dottedSource } },
      { json: { schemaVersion: 1, identity: "git:https://localhost/repo", source: localSource } },
    ],
    gentleVersion: "v5.3.0",
    piFakeVersion: `\u001b[31m${TOKEN} v9.9.9`,
  });
  for (const args of [["ownership", "--json"], ["ownership"], ["status", "--json"], ["doctor", "--json"]]) {
    const r = run(fx, args);
    const all = `${r.stdout}\n${r.stderr}`.toLowerCase();
    assert.ok(!all.includes(TOKEN.toLowerCase()), `${args.join(" ")} leaked a credential sentinel`);
    assert.ok(!all.includes("correcthorsebattery"), `${args.join(" ")} leaked a dotted-userinfo credential`);
    assert.ok(!all.includes("alice.name"), `${args.join(" ")} leaked a dotted userinfo`);
    assert.ok(!`${r.stdout}`.includes("\u001b"), `${args.join(" ")} leaked a terminal escape`);
  }
  assert.ok(run(fx, ["ownership", "--json"]).stdout.includes("localhost"), "legitimate dotless host stays readable");
  // Distinct credential-bearing sources must not collapse into one
  // redacted identity and false-report as duplicates.
  const sentinelDoctor = json(fx, ["doctor", "--json"]);
  assert.ok(!findingIds(sentinelDoctor.body).includes("duplicate-package-registration"), "distinct credential sources are not grouped by their redacted identity");
}

// --- selective collection: commands skip evidence they do not emit ---------
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  let calls = 0;
  const probeVersion = (exe) => { calls++; return exe.includes("gentle-ai") ? { output: "gentle-ai v9.9.9", version: parseVersion("v9.9.9"), ok: true } : null; };
  const lean = collectLifecycle({ env: { ...process.env, ...fx.env }, home: fx.env.HOME, probeVersion, probes: false, receipts: false, lastRun: false });
  assert.equal(calls, 0, "selective collect must not spawn version probes");
  assert.equal(lean.receipts.length, 0, "receipts section skipped");
  assert.equal(lean.lastRun, null, "last-run section skipped");
  assert.deepEqual(lean.reports, [], "reports section skipped");
  assert.ok(!lean.components.some((c) => c.id === "pi"), "probe-backed pi component skipped");
  assert.ok(!lean.components.some((c) => c.id === "gentle-ai"), "probe-backed gentle-ai component skipped");
  const full = collectLifecycle({ env: { ...process.env, ...fx.env }, home: fx.env.HOME, probeVersion });
  assert.ok(calls > 0, "default collect still probes");
  assert.ok(full.components.some((c) => c.id === "gentle-ai"), "default collect keeps probe-backed components");
}

// --- plan actions: observed state drives the proposed operation -----------
{
  const byId = planActions([
    { id: "ok-mod", core: true, state: "ok", evidence: "component readback" },
    { id: "gone-mod", core: true, state: "missing", evidence: null },
    { id: "drift-mod", core: false, state: "drift", evidence: "component readback" },
    { id: "blocked-mod", core: false, state: "conflict", evidence: "component readback" },
    { id: "hist-mod", core: true, state: "last-run-ok", evidence: "historical run outcome, not a live readback (x.jsonl)" },
    { id: "never-mod", core: false, state: "NOT_RUN", evidence: null },
  ]);
  assert.equal(byId["ok-mod"].operation, "KEEP");
  assert.equal(byId["ok-mod"].observedState, "ok");
  assert.equal(byId["gone-mod"].operation, "INSTALL");
  assert.equal(byId["drift-mod"].operation, "UPDATE");
  assert.equal(byId["blocked-mod"].operation, "BLOCKED");
  assert.equal(byId["hist-mod"].operation, "NOT_RUN", "historical outcomes are never a live-evidence action");
  assert.equal(byId["hist-mod"].verification, "none until live evidence exists");
  assert.equal(byId["never-mod"].operation, "NOT_RUN");
  assert.equal(byId["never-mod"].evidence, null);
  assert.ok(byId["gone-mod"].risk.includes("medium"), "install risk is stated");
  assert.ok(byId["ok-mod"].rollback.includes("n/a"), "keep needs no rollback");
  // Component-aware mapping: drift with no executable is an install;
  // a stale gentle-ai CLI conflict has a proven installer remedy.
  const withComps = planActions(
    [
      { id: "pi", core: true, state: "drift", evidence: "component readback" },
      { id: "gentle-ai", core: true, state: "conflict", evidence: "component readback" },
    ],
    [
      { id: "pi", executable: null, conflict: null },
      { id: "gentle-ai", executable: "/x/gentle-ai", conflict: "stale-cli" },
    ],
  );
  assert.equal(withComps.pi.operation, "INSTALL", "drift without an executable installs, never updates");
  assert.equal(withComps["gentle-ai"].operation, "UPDATE", "stale CLI refresh is a proven installer action, not a block");
  // Package components carry no executable by construction: drift updates.
  const pewDriftOnly = planActions(
    [{ id: "pi-workflows", core: true, state: "drift", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: "version-drift", installed: "pi npm root=6.2.2, pi extensions root=6.4.0", registered: "npm:pi-extensible-workflows" }],
  );
  assert.equal(pewDriftOnly["pi-workflows"].operation, "UPDATE", "package drift updates even though the component has no executable");
  const pewNoCopy = planActions(
    [{ id: "pi-workflows", core: true, state: "drift", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: null, installed: null, registered: "npm:pi-extensible-workflows" }],
  );
  assert.equal(pewNoCopy["pi-workflows"].operation, "INSTALL", "no installed copy installs");
  const pewManagedMissing = planActions(
    [{ id: "pi-workflows", core: true, state: "drift", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: null, installed: "pi extensions root=6.4.0", registered: "npm:pi-extensible-workflows" }],
  );
  assert.equal(pewManagedMissing["pi-workflows"].operation, "INSTALL", "managed root missing installs into that root");
  const pewUnownedPin = planActions(
    [{ id: "pi-workflows", core: true, state: "drift", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: null, installed: "pi npm root=6.4.0", registered: "npm:pi-extensible-workflows@6.3.0" }],
    { status: "ok" },
    [],
  );
  assert.equal(pewUnownedPin["pi-workflows"].operation, "BLOCKED", "unowned pin is a user decision, not an update");
  const pewOwnedPin = planActions(
    [{ id: "pi-workflows", core: true, state: "drift", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: null, installed: "pi npm root=6.4.0", registered: "npm:pi-extensible-workflows@6.3.0" }],
    { status: "ok" },
    [{ identity: "npm:pi-extensible-workflows", live: true }],
  );
  assert.equal(pewOwnedPin["pi-workflows"].operation, "UPDATE", "owned stale pin reconciles by rerun");
  // A stale CLI beside another conflicting readback blocks: the module
  // refresh cannot fix settings/registration conflicts.
  const gentleBlocked = planActions(
    [{ id: "gentle-ai", core: true, state: "conflict", evidence: "component readback" }],
    [
      { id: "gentle-ai", executable: "/x/gentle-ai", conflict: "stale-cli" },
      { id: "engram-mcp", executable: null, conflict: "config-drift", state: "conflict" },
    ],
    { status: "ok" },
  );
  assert.equal(gentleBlocked["gentle-ai"].operation, "BLOCKED", "stale CLI plus a sibling conflict blocks");
  const gentleInvalidSettings = planActions(
    [{ id: "gentle-ai", core: true, state: "conflict", evidence: "component readback" }],
    [{ id: "gentle-ai", executable: "/x/gentle-ai", conflict: "shadowed-binary" }],
    { status: "invalid" },
  );
  assert.equal(gentleInvalidSettings["gentle-ai"].operation, "BLOCKED", "stale CLI beside invalid settings blocks");
  // gentle-ai drift from an absent gentle-pi package installs; drift from
  // an unverified version policy blocks (no target version established).
  const gentlePkgAbsent = planActions(
    [{ id: "gentle-ai", core: true, state: "drift", evidence: "component readback" }],
    [
      { id: "gentle-ai", executable: "/x/gentle-ai", conflict: null, desired: "minimum-compatible v5.3.0" },
      { id: "gentle-pi", executable: null, conflict: null, installed: null },
    ],
    { status: "ok" },
  );
  assert.equal(gentlePkgAbsent["gentle-ai"].operation, "INSTALL", "absent gentle-pi package installs");
  const gentleUnverified = planActions(
    [{ id: "gentle-ai", core: true, state: "drift", evidence: "component readback" }],
    [
      { id: "gentle-ai", executable: "/x/gentle-ai", conflict: null, desired: "unverified (no parseable GENTLE_AI_REF policy)" },
      { id: "gentle-pi", executable: null, conflict: null, installed: "package+binary" },
    ],
    { status: "ok" },
  );
  assert.equal(gentleUnverified["gentle-ai"].operation, "BLOCKED", "unverified policy blocks the update proposal");
  // Stale CLI beside an absent gentle-pi package installs (the rerun must
  // do both); a retired adapter sibling does not block the refresh.
  const gentleStaleAbsentPkg = planActions(
    [{ id: "gentle-ai", core: true, state: "conflict", evidence: "component readback" }],
    [
      { id: "gentle-ai", executable: "/x/gentle-ai", conflict: "stale-cli" },
      { id: "gentle-pi", executable: null, conflict: null, installed: null, state: "drift" },
    ],
    { status: "ok" },
  );
  assert.equal(gentleStaleAbsentPkg["gentle-ai"].operation, "INSTALL", "refresh plus absent package installs");
  const gentleRetiredAdapter = planActions(
    [{ id: "gentle-ai", core: true, state: "conflict", evidence: "component readback" }],
    [
      { id: "gentle-ai", executable: "/x/gentle-ai", conflict: "stale-cli" },
      { id: "gentle-pi", executable: null, conflict: null, installed: "package+binary", state: "ok" },
      { id: "pi-mcp-adapter", executable: null, conflict: "retired-present", state: "conflict" },
    ],
    { status: "ok" },
  );
  assert.equal(gentleRetiredAdapter["gentle-ai"].operation, "UPDATE", "prunable retired adapter does not block the refresh");
  // pi-workflows conflict: explicit env-pin mismatch reconciles by rerun;
  // an owned stale pin without an env pin is a user decision.
  const pewPinMismatch = planActions(
    [{ id: "pi-workflows", core: true, state: "conflict", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: "stale-pin", installed: "pi npm root=6.4.0", registered: "npm:pi-extensible-workflows@6.3.0" }],
    { status: "ok" },
    [],
    "6.4.0",
  );
  assert.equal(pewPinMismatch["pi-workflows"].operation, "UPDATE", "explicit pin mismatch reconciles by rerun");
  const pewOwnedStale = planActions(
    [{ id: "pi-workflows", core: true, state: "conflict", evidence: "component readback" }],
    [{ id: "pi-extensible-workflows", executable: null, conflict: "stale-pin", installed: "pi npm root=6.4.0", registered: "npm:pi-extensible-workflows@6.3.0" }],
    { status: "ok" },
    [{ identity: "npm:pi-extensible-workflows", live: true }],
    null,
  );
  assert.equal(pewOwnedStale["pi-workflows"].operation, "BLOCKED", "owned stale pin without env pin blocks");
}

// --- launcher plan rows carry the reconciliation preview, unverified ------
{
  const fx = fixture({ settings: { packages: ["npm:gentle-engram"] }, gentleVersion: "v5.3.0" });
  const p = json(fx, ["plan", "--json", "--only", "pi,base"]);
  assert.equal(p.r.status, 0);
  assert.equal(p.body.verified, false, "plan never claims verified actions");
  const pi = p.body.modules.find((m) => m.name === "pi");
  assert.ok("operation" in pi && "observedState" in pi && "evidence" in pi && "risk" in pi, "plan row carries the reconciliation fields");
  assert.equal(pi.action, "selected", "selection marker kept for existing consumers");
  const base = p.body.modules.find((m) => m.name === "base");
  assert.equal(base.operation, "NOT_RUN", "historical-only module state plans as NOT_RUN");
}

console.log("ok: lifecycle read-only commands (status/doctor/versions/ownership/report/plan), disabled mutations, menu screen (#282)");
