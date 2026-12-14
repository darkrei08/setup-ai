#!/usr/bin/env bash
# PEW registration policy fixture (sh mirror of powershell-pew-policy.ps1):
# installer-owned pinned@resolved migrates to floating; user pins preserved.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf -- "${TEST_ROOT}"' EXIT

python3 - "${ROOT}/setup-ai.sh" >"${TEST_ROOT}/policy-fn.sh" <<'PY'
import sys
lines = open(sys.argv[1]).read().splitlines()
out, capture = [], False
for line in lines:
    if line.startswith("sync_pi_workflow_policy() {"):
        capture = True
    if capture:
        out.append(line)
        if line == "}":
            break
print("\n".join(out))
PY
# shellcheck disable=SC1091
source "${TEST_ROOT}/policy-fn.sh"

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

run_case() {
    local label="$1" seed="$2" resolved="$3" pinned="$4"
    PI_AGENT_DIR="${TEST_ROOT}/${label}"
    mkdir -p "${PI_AGENT_DIR}"
    export PI_AGENT_DIR
    printf '%s' "${seed}" > "${PI_AGENT_DIR}/settings.json"
    sync_pi_workflow_policy "${resolved}" "${pinned}" >/dev/null
}

pew_sources() {
    python3 - "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(",".join(p if isinstance(p, str) else p.get("source", "") for p in d["packages"] if "pi-extensible-workflows" in (p if isinstance(p, str) else p.get("source", ""))))
PY
}

run_case migrate '{"packages":["npm:pi-extensible-workflows@6.4.0"]}' 6.4.0 0
[ "$(pew_sources "${PI_AGENT_DIR}/settings.json")" = "npm:pi-extensible-workflows" ] \
    || fail "pinned@resolved must migrate to floating"

run_case userpin '{"packages":["npm:pi-extensible-workflows@1.0.0"]}' 6.4.0 0
[ "$(pew_sources "${PI_AGENT_DIR}/settings.json")" = "npm:pi-extensible-workflows@1.0.0" ] \
    || fail "user pin must be preserved"

run_case dedupe '{"packages":["npm:pi-extensible-workflows","npm:pi-extensible-workflows@6.4.0"]}' 6.4.0 0
[ "$(pew_sources "${PI_AGENT_DIR}/settings.json")" = "npm:pi-extensible-workflows" ] \
    || fail "installer-owned duplicate must be dropped"

run_case pinpolicy '{"packages":["npm:pi-extensible-workflows"]}' 6.4.0 1
[ "$(pew_sources "${PI_AGENT_DIR}/settings.json")" = "npm:pi-extensible-workflows@6.4.0" ] \
    || fail "pinned policy must convert floating to pinned@resolved"

printf 'ok: pi workflow registration policy (sh mirror) (#279)\n'
