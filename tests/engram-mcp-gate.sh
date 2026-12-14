#!/usr/bin/env bash
# Engram/MCP convergence fixture (sh mirror of powershell-engram-mcp-gate.ps1).
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf -- "${TEST_ROOT}"' EXIT

python3 - "${ROOT}/setup-ai.sh" >"${TEST_ROOT}/fn.sh" <<'PY'
import sys
lines = open(sys.argv[1]).read().splitlines()
out, capture = [], False
for line in lines:
    if line.startswith("assert_engram_mcp_convergence() {"):
        capture = True
    if capture:
        out.append(line)
        if line == "}":
            break
print("\n".join(out))
PY
# shellcheck disable=SC1091
source "${TEST_ROOT}/fn.sh"
CONV_META=""

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

export PI_AGENT_DIR="${TEST_ROOT}/agent"
mkdir -p "${PI_AGENT_DIR}" "${TEST_ROOT}/bin"
printf '#!/bin/sh\necho 1.2.3\n' > "${TEST_ROOT}/bin/pi"
chmod +x "${TEST_ROOT}/bin/pi"
export PATH="${TEST_ROOT}/bin:${PATH}"
capture_cmd() { local var="$1"; shift 2; [ "${1:-}" = "--optional" ] && shift; local out; out=$("$@" 2>/dev/null) || return 1; printf -v "${var}" '%s' "${out}"; }

set_settings() { printf '%s' "$1" > "${PI_AGENT_DIR}/settings.json"; }

set_settings '{"packages":["npm:gentle-pi","npm:gentle-engram"]}'
printf '{"mcpServers":{"keepme":{}}}' > "${PI_AGENT_DIR}/mcp.json"
assert_engram_mcp_convergence CONV_META >/dev/null || fail "clean convergence must pass"

set_settings '{"packages":["npm:gentle-pi","npm:gentle-engram","npm:pi-mcp-adapter"]}'
if assert_engram_mcp_convergence CONV_META >/dev/null 2>&1; then
    fail "adapter under native MCP must fail"
fi

set_settings '{"packages":["npm:gentle-engram","npm:gentle-engram"]}'
if assert_engram_mcp_convergence CONV_META >/dev/null 2>&1; then
    fail "duplicate engram must fail"
fi

printf '#!/bin/sh\necho 0.50.0\n' > "${TEST_ROOT}/bin/pi"
chmod +x "${TEST_ROOT}/bin/pi"
set_settings '{"packages":["npm:gentle-engram","npm:pi-mcp-adapter"]}'
assert_engram_mcp_convergence CONV_META >/dev/null || fail "legacy pi with adapter must be tolerated"

printf '{broken' > "${PI_AGENT_DIR}/mcp.json"
printf '#!/bin/sh\necho 1.2.3\n' > "${TEST_ROOT}/bin/pi"
chmod +x "${TEST_ROOT}/bin/pi"
set_settings '{"packages":["npm:gentle-engram"]}'
if assert_engram_mcp_convergence CONV_META >/dev/null 2>&1; then
    fail "malformed mcp.json must fail"
fi

printf 'ok: Engram/MCP convergence gate (sh mirror) (#283)\n'
