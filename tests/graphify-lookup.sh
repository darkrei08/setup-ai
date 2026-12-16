#!/usr/bin/env bash
# Regression test for issue #178: mod_graphify must probe graphify and
# graphify-mcp without `|| true` masking. Absence follows the explicit
# error path (mcp_missing / version_empty, exit 1); presence proceeds to
# cli_verified. Mirror: tests/powershell-graphify-lookup.ps1 (Test-Cmd probe).
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-graphify.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

extract_function() {
    local name="$1"
    awk -v name="${name}" '
        $0 ~ "^" name "\\(\\) \\{" { capture = 1 }
        capture {
            line = $0
            opens = gsub(/\{/, "", line)
            closes = gsub(/\}/, "", line)
            depth += opens - closes
            print
            if (depth == 0) exit
        }
    ' "${ROOT}/setup-ai.sh"
}

code="$(extract_function mod_graphify)"
[[ -n "${code}" ]] || fail "could not extract mod_graphify from setup-ai.sh"
if [[ "${code}" == *"|| true"* ]]; then
    fail "mod_graphify still masks command lookup failures with '|| true'"
fi

LOG_FILE="${TEST_DIR}/events.log"
section() { :; }
ensure_uv() { :; }
dry_run_note() { :; }
run_cmd() { shift; return 0; }
log_event() { printf '%s\n' "$*" >> "${LOG_FILE}"; }
capture_cmd() {
    local var="$1"; shift 2
    local out
    out="$("$@")" || return $?
    printf -v "${var}" '%s' "${out}"
}
# shellcheck disable=SC2034 # read by the eval'd mod_graphify
DRY_RUN=0
eval "${code}"

# make_case <name> <version-output|__EMPTY__> <with-graphify-mcp:0|1>
make_case() {
    local name="$1" version_out="$2" with_mcp="$3"
    local dir="${TEST_DIR}/${name}"
    mkdir -p "${dir}/bin" "${dir}/tool/graphifyy/bin"
    cat > "${dir}/bin/uv" <<EOF
#!/bin/sh
if [ "\$1" = tool ] && [ "\$2" = dir ]; then printf '%s\n' "${dir}/tool"; exit 0; fi
exit 0
EOF
    if [[ "${version_out}" == "__EMPTY__" ]]; then
        printf '#!/bin/sh\nexit 0\n' > "${dir}/bin/graphify"
    else
        printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "${version_out}" > "${dir}/bin/graphify"
    fi
    printf '#!/bin/sh\nexit 0\n' > "${dir}/tool/graphifyy/bin/python"
    if [[ "${with_mcp}" == "1" ]]; then
        printf '#!/bin/sh\nexit 0\n' > "${dir}/bin/graphify-mcp"
    fi
    chmod +x "${dir}/bin/uv" "${dir}/bin/graphify" "${dir}/tool/graphifyy/bin/python"
    [[ "${with_mcp}" == "1" ]] && chmod +x "${dir}/bin/graphify-mcp"
    printf '%s' "${dir}"
}

# run_case <dir>: echoes the module exit code; events accumulate in LOG_FILE.
run_case() {
    local dir="$1" rc=0
    : > "${LOG_FILE}"
    ( export PATH="${dir}/bin:/usr/bin:/bin"; mod_graphify ) 2>>"${LOG_FILE}" || rc=$?
    printf '%s' "${rc}"
}

expect_event() {
    local label="$1" needle="$2"
    grep -qF -- "${needle}" "${LOG_FILE}" || fail "${label}: expected event containing '${needle}', got: $(cat "${LOG_FILE}")"
    printf 'ok: %s\n' "${label}"
}

expect_no_event() {
    local label="$1" needle="$2"
    if grep -qF -- "${needle}" "${LOG_FILE}"; then
        fail "${label}: unexpected event containing '${needle}'"
    fi
    printf 'ok: %s\n' "${label}"
}

# Present graphify + graphify-mcp: proceeds normally.
PRESENT="$(make_case present 1.2.3 1)"
rc="$(run_case "${PRESENT}")"
[[ "${rc}" == "0" ]] || fail "present: expected exit 0, got ${rc}"
expect_event "present: cli_verified logged" "cli_verified"
expect_event "present: version and resolved mcp path logged" "version=1.2.3;mcp=${PRESENT}/bin/graphify-mcp"

# Absent graphify-mcp: explicit mcp_missing error, exit 1 (no masking, no skip).
ABSENT_MCP="$(make_case absent-mcp 1.2.3 0)"
rc="$(run_case "${ABSENT_MCP}")"
[[ "${rc}" == "1" ]] || fail "absent graphify-mcp: expected exit 1, got ${rc}"
expect_event "absent graphify-mcp: mcp_missing logged" "ERROR graphify mcp_missing"
expect_no_event "absent graphify-mcp: no cli_verified" "cli_verified"

# graphify prints nothing: version_empty error naming the resolved binary.
EMPTY="$(make_case version-empty __EMPTY__ 1)"
rc="$(run_case "${EMPTY}")"
[[ "${rc}" == "1" ]] || fail "empty version: expected exit 1, got ${rc}"
expect_event "empty version: version_empty logged with resolved path" "version_empty"
expect_event "empty version: path is the fake graphify binary" "path=${EMPTY}/bin/graphify"

# graphify absent entirely: capture of --version fails and the module
# maps it to its explicit exit 1 (`capture_cmd ... || return 1`).
ABSENT_ALL="$(make_case absent-all 1.2.3 1)"
rm -f "${ABSENT_ALL}/bin/graphify" "${ABSENT_ALL}/bin/graphify-mcp"
rc="$(run_case "${ABSENT_ALL}")"
[[ "${rc}" == "1" ]] || fail "absent graphify: expected exit 1, got ${rc}"
expect_no_event "absent graphify: no cli_verified" "cli_verified"
printf 'ok: absent graphify: exit 1\n'

printf 'PASS: graphify-lookup passed all checks\n'
