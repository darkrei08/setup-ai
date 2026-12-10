import assert from "node:assert/strict";
import { classify } from "../bin/registry-state.mjs";

const commit = "a".repeat(40);
const integrity = "sha512-AAA";
const base = {
  expectedVersion: "4.1.1",
  expectedCommit: commit,
  observed: {
    version: "4.1.1",
    integrity,
    tarballIntegrity: integrity,
    gitHead: commit,
    distTagLatest: "4.1.1"
  }
};

// Public and matching: the only state that counts as verified.
assert.equal(classify(base).state, "registry-verified");
assert.deepEqual(classify(base).warnings, []);
assert.equal(classify({ ...base, observed: { ...base.observed, distTagLatest: "4.1.0" } }).warnings.length, 1);

// Staged: the publish reported success (or an E409) but nothing is public.
for (const staged of [
  { ...base, published: true, observed: { version: null } },
  { ...base, failed: true, stagedConflict: true, observed: { version: null } },
  { ...base, stagedConflict: true, observed: { version: null } }
]) {
  const result = classify(staged);
  assert.equal(result.state, "awaiting-approval", JSON.stringify(staged));
  assert.equal(result.ok, false);
}

// A real failure is a failure, never a staged release.
assert.equal(classify({ ...base, failed: true, observed: { version: null } }).state, "failed");

// Mismatched, unverifiable or wrong version: no PASS.
assert.equal(classify({ ...base, observed: { ...base.observed, tarballIntegrity: "sha512-BBB" } }).state, "failed");
// Two empty integrity values are not a match.
assert.equal(classify({ ...base, observed: { ...base.observed, integrity: "", tarballIntegrity: "" } }).state, "failed");
assert.equal(classify({ ...base, observed: { ...base.observed, integrity: null, tarballIntegrity: null } }).state, "failed");
assert.equal(classify({ ...base, observed: { ...base.observed, gitHead: null } }).state, "failed");
assert.equal(classify({ ...base, observed: { ...base.observed, gitHead: "b".repeat(40) } }).state, "failed");
assert.equal(classify({ ...base, observed: { ...base.observed, version: "4.1.0" } }).state, "failed");
assert.equal(classify({ ...base, expectedVersion: "" }).state, "failed");

// Nothing attempted yet is a candidate, not a publication.
assert.equal(classify({ ...base, observed: {} }).state, "candidate");

console.log("registry state classifier checks passed");
