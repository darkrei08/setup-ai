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
    provenancePredicate: "https://slsa.dev/provenance/v1",
    distTagLatest: "4.1.1"
  }
};

// Public and matching: the only state that counts as verified.
assert.equal(classify(base).state, "registry-verified");
assert.deepEqual(classify(base).warnings, []);
assert.equal(classify({ ...base, observed: { ...base.observed, distTagLatest: "4.1.0" } }).warnings.length, 1);

// Staged: only an explicit staged conflict proves npm staged the version.
for (const staged of [
  { ...base, failed: true, stagedConflict: true, observed: { version: null } },
  { ...base, stagedConflict: true, observed: { version: null } }
]) {
  const result = classify(staged);
  assert.equal(result.state, "awaiting-approval", JSON.stringify(staged));
  assert.equal(result.ok, false);
}

// A successful publish that is not yet visible is NOT proof of staging:
// registry propagation delay looks identical from outside.
{
  const result = classify({ ...base, published: true, observed: { version: null } });
  assert.equal(result.state, "visibility-unverified", JSON.stringify(result));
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
// Integrity agreement without a provenance attestation is not identity.
assert.equal(classify({ ...base, observed: { ...base.observed, provenancePredicate: null } }).state, "failed");
assert.equal(classify({ ...base, observed: { ...base.observed, provenancePredicate: "" } }).state, "failed");
assert.equal(classify({ ...base, observed: { ...base.observed, version: "4.1.0" } }).state, "failed");
assert.equal(classify({ ...base, expectedVersion: "" }).state, "failed");

// Nothing attempted yet is a candidate, not a publication.
assert.equal(classify({ ...base, observed: {} }).state, "candidate");

console.log("registry state classifier checks passed");
