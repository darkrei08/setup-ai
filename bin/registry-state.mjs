#!/usr/bin/env node
// Classifies the registry state of a release from observed facts (stdin JSON),
// so a staged publication is never reported as a published one.
'use strict';

export function classify(input) {
  const expectedVersion = String(input.expectedVersion ?? '');
  const expectedCommit = String(input.expectedCommit ?? '');
  const observed = input.observed ?? {};
  const warnings = [];

  if (input.failed === true && input.stagedConflict !== true) {
    return { state: 'failed', ok: false, reason: 'the publication command failed', warnings };
  }
  if (expectedVersion === '' || expectedCommit === '') {
    return { state: 'failed', ok: false, reason: 'expectedVersion and expectedCommit are required', warnings };
  }

  if (observed.version === null || observed.version === undefined) {
    // A successful publish with nothing visible is npm staged publishing: the
    // version exists for the owner but is not readable by the public registry.
    if (input.failed === true || input.published === true || input.stagedConflict === true) {
      return {
        state: 'awaiting-approval',
        ok: false,
        reason: 'the version is not publicly readable; npm staged it and the package owner must approve or reject it',
        warnings
      };
    }
    return { state: 'candidate', ok: false, reason: 'the version is not on the registry', warnings };
  }
  if (observed.version !== expectedVersion) {
    return { state: 'failed', ok: false, reason: `the registry reports ${observed.version}, expected ${expectedVersion}`, warnings };
  }
  if (!observed.integrity || !observed.tarballIntegrity || observed.integrity !== observed.tarballIntegrity) {
    return {
      state: 'failed',
      ok: false,
      reason: 'the public tarball does not match the published dist.integrity',
      warnings
    };
  }
  if (observed.gitHead == null || observed.gitHead === '') {
    // Missing provenance is not proof of identity.
    return { state: 'failed', ok: false, reason: 'the registry reports no gitHead, so the artifact cannot be tied to this commit', warnings };
  }
  if (observed.gitHead !== expectedCommit) {
    return { state: 'failed', ok: false, reason: `the artifact was published from ${observed.gitHead}, not ${expectedCommit}`, warnings };
  }
  if (observed.distTagLatest !== expectedVersion) {
    warnings.push(`the "latest" dist-tag still points to ${observed.distTagLatest}`);
  }
  return { state: 'registry-verified', ok: true, reason: 'the public artifact matches this commit', warnings };
}

if (process.argv[1] && import.meta.url === new URL(`file://${process.argv[1]}`).href) {
  const chunks = [];
  for await (const chunk of process.stdin) chunks.push(chunk);
  let input;
  try {
    input = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    process.stderr.write('registry-state: stdin must be a JSON object\n');
    process.exit(2);
  }
  const result = classify(input);
  process.stdout.write(`${JSON.stringify(result)}\n`);
  process.exit(result.ok ? 0 : 1);
}
