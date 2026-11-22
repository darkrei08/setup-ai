import assert from "node:assert/strict";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { tmpdir } from "node:os";
import { join } from "node:path";

const wrapper = fileURLToPath(new URL("../bin/fast-anything.mjs", import.meta.url));
const scratch = mkdtempSync(join(tmpdir(), "setup-ai-fast-anything-"));
const isWindows = process.platform === "win32";
const fake = join(scratch, isWindows ? "fast-anything-fake.cmd" : "fast-anything-fake");
writeFileSync(
  fake,
  isWindows
    ? "@echo off\r\nfor %%A in (%*) do @echo %%~A\r\n"
    : "#!/bin/sh\nprintf '%s\\n' \"$@\"\n",
);
if (!isWindows) chmodSync(fake, 0o755);

function run(args) {
  return spawnSync(process.execPath, [wrapper, ...args], {
    encoding: "utf8",
    env: { ...process.env, FAST_ANYTHING_BIN: fake },
  });
}

function project(name, state) {
  const dir = join(scratch, name);
  mkdirSync(join(dir, ".fast"), { recursive: true });
  if (state !== undefined) writeFileSync(join(dir, ".fast", "state.json"), state);
  return dir;
}

try {
  const usage = run([]);
  assert.equal(usage.status, 2, usage.stderr);
  assert.match(usage.stderr, /usage/i);

  const doctor = run(["doctor"]);
  assert.equal(doctor.status, 0, doctor.stderr);
  assert.deepEqual(doctor.stdout.trim().split("\n"), ["doctor"]);

  const doctorDir = run(["doctor", "-C", scratch]);
  assert.equal(doctorDir.status, 0, doctorDir.stderr);
  assert.deepEqual(doctorDir.stdout.trim().split("\n"), ["doctor", "-C", scratch]);

  const noCommand = run(["scan"]);
  assert.equal(noCommand.status, 2, noCommand.stderr);
  assert.match(noCommand.stderr, /-- <command/);

  const scan = run(["scan", "--", "node", "app.mjs"]);
  assert.equal(scan.status, 0, scan.stderr);
  assert.deepEqual(scan.stdout.trim().split("\n"), ["scan", "--", "node", "app.mjs"]);

  // A mutating fast-anything command must never reach the binary.
  for (const command of ["port", "verify", "enable", "disable", "bench", "go", "mcp"]) {
    const blocked = run([command]);
    assert.equal(blocked.status, 2, `${command}: ${blocked.stderr}`);
    assert.equal(blocked.stdout.trim(), "", `${command} reached the binary`);
    assert.match(blocked.stderr, /read-only/);
  }

  const empty = project("empty");
  const missing = run(["list-candidates", "-C", empty]);
  assert.equal(missing.status, 1, missing.stderr);
  assert.match(missing.stderr, /scan/);

  const malformed = project("malformed", "{not json");
  const broken = run(["list-candidates", "-C", malformed]);
  assert.equal(broken.status, 1, broken.stderr);
  assert.match(broken.stderr, /state\.json/);

  const hotspots = Array.from({ length: 12 }, (_, i) => ({
    id: `app.mjs:hot${i}`,
    share: (i + 1) / 20,
    score: (i + 1) / 20,
    portability: 0.5,
    blockers: i === 11 ? ["x".repeat(300)] : [],
  })).reverse();
  const state = JSON.stringify({ command: ["node", "app.mjs"], lang: "node", wall: 0.5, hotspots });
  const projected = project("bounded", state);
  const candidates = run(["list-candidates", "-C", projected]);
  assert.equal(candidates.status, 0, candidates.stderr);
  const lines = candidates.stdout.split("\n");
  assert.match(candidates.stdout, /showing 10 of 12/);
  assert.ok(candidates.stdout.includes("app.mjs:hot11"), "highest score is missing");
  assert.ok(!candidates.stdout.includes("app.mjs:hot0"), "lowest score was not bounded out");
  assert.ok(candidates.stdout.includes("..."), "long blocker was not clipped");
  assert.ok(Math.max(...lines.map((line) => line.length)) <= 220, "report is not bounded");
} finally {
  rmSync(scratch, { recursive: true, force: true });
}

console.log("fast-anything wrapper allowlist, bounds, and candidate listing passed");
