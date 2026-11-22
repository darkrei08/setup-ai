#!/usr/bin/env node
// Read-only guard around the host-provided fast-anything CLI. Only doctor, scan
// and list-candidates are allowed: port/verify/enable/disable/bench rewrite or
// build tracked source, so an agent must not reach them through this wrapper.
import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { join, resolve } from "node:path";

const MAX_CANDIDATES = 10;
const MAX_FIELD = 120;
const ALLOWED = new Set(["doctor", "scan", "list-candidates"]);
const USAGE = `Usage:
  fast-anything.mjs doctor [-C <dir>]
  fast-anything.mjs scan [-C <dir>] -- <command...>
  fast-anything.mjs list-candidates [-C <dir>]

Read-only wrapper: doctor and scan forward to the host-provided fast-anything
CLI; list-candidates prints a bounded view of <dir>/.fast/state.json.
Mutating commands (port, verify, enable, disable, bench) are refused.
`;

function fail(message, status) {
  console.error(`fast-anything: ${message}`);
  process.exit(status);
}

// Options come from the subcommand's own help: -C/--dir before the command.
function parseOptions(tokens) {
  const options = { dir: undefined };
  for (let i = 0; i < tokens.length; i += 1) {
    const token = tokens[i];
    if (token === "-C" || token === "--dir") {
      if (i + 1 >= tokens.length) fail(`${token} needs a directory`, 2);
      options.dir = tokens[i + 1];
      i += 1;
    } else if (token.startsWith("--dir=")) {
      options.dir = token.slice("--dir=".length);
    } else {
      fail(`unknown option ${token}\n${USAGE}`, 2);
    }
  }
  return options;
}

function forward(argv) {
  const bin = process.env.FAST_ANYTHING_BIN || "fast-anything";
  const child = spawnSync(bin, argv, { stdio: "inherit" });
  if (child.error) fail(`cannot run ${bin}: ${child.error.message}`, 127);
  process.exit(child.status ?? 1);
}

function clip(value) {
  const text = String(value).replace(/\s+/g, " ").trim();
  return text.length > MAX_FIELD ? `${text.slice(0, MAX_FIELD - 3)}...` : text;
}

function number(value, digits) {
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed.toFixed(digits) : "n/a";
}

function listCandidates(dir) {
  const file = join(resolve(dir), ".fast", "state.json");
  let state;
  try {
    state = JSON.parse(readFileSync(file, "utf8"));
  } catch (error) {
    const reason = error.code === "ENOENT" ? `no scan state at ${file}; run scan first` : `cannot read ${file}: ${error.message}`;
    fail(reason, 1);
  }
  if (!state || typeof state !== "object" || !Array.isArray(state.hotspots)) {
    fail(`${file} has no hotspots array; rerun scan`, 1);
  }

  const ranked = state.hotspots
    .filter((hotspot) => hotspot && typeof hotspot === "object" && typeof hotspot.id === "string" && hotspot.id !== "")
    .sort((left, right) => Number(right.score || 0) - Number(left.score || 0) || Number(right.share || 0) - Number(left.share || 0));
  const shown = ranked.slice(0, MAX_CANDIDATES);

  const command = Array.isArray(state.command) ? state.command.join(" ") : "unknown";
  console.log(`fast-anything candidates · ${file}`);
  console.log(`last scan: ${command} (${state.lang || "unknown"}, ${number(state.wall, 3)}s)`);
  shown.forEach((hotspot, index) => {
    console.log(
      `${index + 1}. ${clip(hotspot.id)}  share=${number(Number(hotspot.share) * 100, 1)}% portability=${number(hotspot.portability, 2)}`,
    );
    const blocker = Array.isArray(hotspot.blockers) ? hotspot.blockers[0] : undefined;
    if (typeof blocker === "string" && blocker !== "") console.log(`   blocked: ${clip(blocker)}`);
  });
  console.log(`showing ${shown.length} of ${state.hotspots.length} hotspots; source is not printed`);
}

const [command, ...rest] = process.argv.slice(2);
if (command === undefined) fail(USAGE, 2);
if (command === "-h" || command === "--help" || command === "help") {
  process.stdout.write(USAGE);
  process.exit(0);
}
if (!ALLOWED.has(command)) {
  fail(`${command} is not allowed; this wrapper is read-only`, 2);
}

if (command === "doctor") {
  const { dir } = parseOptions(rest);
  forward(dir === undefined ? ["doctor"] : ["doctor", "-C", dir]);
}

if (command === "list-candidates") {
  const { dir } = parseOptions(rest);
  listCandidates(dir === undefined ? "." : dir);
} else {
  const separator = rest.indexOf("--");
  if (separator < 0) fail("scan needs a command: scan [-C <dir>] -- <command...>", 2);
  const { dir } = parseOptions(rest.slice(0, separator));
  const scanCommand = rest.slice(separator + 1);
  if (scanCommand.length === 0) fail("scan needs a command after --", 2);
  forward(dir === undefined ? ["scan", "--", ...scanCommand] : ["scan", "-C", dir, "--", ...scanCommand]);
}
