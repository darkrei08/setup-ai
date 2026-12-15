#!/usr/bin/env bash
# The release gate: every local check that must pass before a tag is published.
# Used by the ci workflow on pull requests and by the publish workflow before
# `npm publish`, so a release cannot bypass a gate that a PR runs.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "${ROOT}"

step() { printf '\n== %s ==\n' "$1"; }
need() { command -v "$1" >/dev/null 2>&1 || { printf 'MISSING: %s is required by the release gate\n' "$1" >&2; exit 1; }; }

for tool in bash node npm shellcheck pwsh; do need "${tool}"; done

step 'Whitespace and conflict markers'
# A clean checkout has no working-tree diff, so compare against the integration base.
base=''
if git rev-parse --verify --quiet origin/dev >/dev/null; then
    base="$(git merge-base HEAD origin/dev)"
elif git rev-parse --verify --quiet HEAD^ >/dev/null; then
    base='HEAD^'
fi
if [[ -n "${base}" ]]; then
    git diff --check "${base}...HEAD"
fi

step 'Bash syntax'
bash -n setup-ai.sh

step 'ShellCheck (the shipped installer)'
# tests/*.sh are development helpers, not shipped; setup-ai.sh is what runs on a user machine.
shellcheck setup-ai.sh

step 'Node syntax'
node --check bin/setup-ai.mjs
node --check bin/menu.mjs

step 'npm test'
npm test

step 'Version parity'
bash tests/version-parity.sh

step 'JSONL schema'
bash tests/jsonl-schema.sh

step 'Dry-run guards'
bash tests/dry-run-guards.sh

step 'Uninstall path safety (physical parent)'
bash tests/uninstall-path-in-home.sh
bash tests/legacy-rotator-uninstall.sh

step 'Pi workflows retry verification (bash)'
bash tests/pi-workflows-retry.sh

step 'Pi package id scope (bash)'
bash tests/pi-package-id.sh

step 'Pi workflow registration policy (bash)'
bash tests/pi-workflow-policy.sh

step 'Engram/MCP convergence gate (bash)'
bash tests/engram-mcp-gate.sh

step 'Graphify command lookup (bash)'
bash tests/graphify-lookup.sh

step 'Agent install parity'
bash tests/agent-install-parity.sh

step 'Gentle AI preset parity'
bash tests/gentle-ai-preset-parity.sh

step 'SEC-01 pins'
bash tests/sec01-pins.sh

step 'SEC-02 vendor pins'
bash tests/sec02-vendor-pins.sh

step 'SEC-05 npm pins'
bash tests/sec05-npm-pins.sh

step 'SEC-03 artifact pins'
bash tests/sec03-artifact-pins.sh

step 'SEC-04 installer pins'
bash tests/sec04-installer-pins.sh

step 'SEC-06 npmrc policy'
bash tests/sec06-npmrc-policy.sh

step 'SEC-09-14 Low/Info tail'
bash tests/sec09-14-tail.sh

step 'Brew pins'
bash tests/brew-pins.sh

step 'SEC-07 token restore'
bash tests/sec07-token-restore.sh

step 'Dotenv workflows link'
bash tests/dotenv-workflows-link.sh

step 'Lifecycle regressions (dotenv boundary, gentle-ai resolution)'
bash tests/dotenv-platform-boundary.sh
bash tests/gentle-ai-cli-resolution.sh
bash tests/gentle-ai-cli-resolution-pwsh.sh

# These suites existed but no runner named them, so a regression in them was
# invisible. They are host-only: extras-* asserts on console output that differs
# inside the matrix containers, so they run here and not in container-matrix.sh.
step 'Ownership, uninstall and venv regressions'
bash tests/pi-ownership.sh
bash tests/extras-dry-run.sh
bash tests/extras-uninstall.sh
bash tests/llmlingua-venv.sh

step 'Gentle AI configurator retry behavior'
bash tests/configurator-retry-check.sh

step 'Skills CLI batching (one invocation per source)'
bash tests/skills-batching.sh

step 'CLIProxyAPI configuration and Compose (bash)'
bash tests/cliproxyapi-compose.sh

step 'PowerShell parse and runtime suites'
pwsh -NoProfile -Command '$null = [ScriptBlock]::Create((Get-Content -Raw setup-ai.ps1))'
pwsh -NoProfile -File tests/powershell-run-summary.ps1
pwsh -NoProfile -File tests/powershell-lifecycle.ps1
pwsh -NoProfile -File tests/powershell-uninstall-reparse.ps1
pwsh -NoProfile -File tests/powershell-pi-workflows-retry.ps1
pwsh -NoProfile -File tests/powershell-pi-package-id.ps1
pwsh -NoProfile -File tests/powershell-graphify-lookup.ps1
pwsh -NoProfile -File tests/powershell-path-after-installer.ps1
pwsh -NoProfile -File tests/powershell-llmlingua-venv.ps1
pwsh -NoProfile -File tests/rotator-task-receipts.ps1
pwsh -NoProfile -File tests/powershell-dotenv-config-sync.ps1
pwsh -NoProfile -File tests/powershell-pew-policy.ps1
pwsh -NoProfile -File tests/powershell-engram-mcp-gate.ps1
pwsh -NoProfile -File tests/cliproxyapi-compose.ps1

step 'Package content'
node - <<'NODE'
const { execSync } = require('node:child_process');
const parsed = JSON.parse(execSync('npm pack --dry-run --json', { encoding: 'utf8' }));
const packed = Array.isArray(parsed) ? parsed[0] : Object.values(parsed)[0]; // npm <= 11 arrays, npm 12 keys by name
const files = packed.files.map((entry) => entry.path);
const required = [
    'bin/setup-ai.mjs',
    'bin/menu.mjs',
    'setup-ai.sh',
    'setup-ai.ps1',
    'docs/modules.md',
    'templates/cliproxyapi/local/docker-compose.yml',
];
const missing = required.filter((entry) => !files.includes(entry));
if (missing.length) {
    console.error(`missing from the package: ${missing.join(', ')}`);
    process.exit(1);
}
console.log(`package content OK: ${files.length} files`);
NODE

step 'Release gate passed'
