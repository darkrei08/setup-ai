#!/usr/bin/env bash
# Regression tests for issues #175 and #191: every INSTALLED
# pi-extensible-workflows copy must prove the transient-rename retry AND
# carry the selected version. An installed copy (anchored by its exact
# <root>/node_modules/pi-extensible-workflows/package.json) that lacks
# dist/src/io.js, the retry marker, or the expected version must fail
# verification even when another root passes. Roots with no installed copy
# (stale artifacts) never count.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-pi-retry.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

LOG_CAPTURE=""
log_event() { LOG_CAPTURE+="$*"$'\n'; }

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

eval "$(grep -E '^PI_WORKFLOWS_RETRY_MARKER=' "${ROOT}/setup-ai.sh")"
for fn in assert_transient_rename_retry verify_pi_workflows_retry; do
    code="$(extract_function "${fn}")"
    [[ -n "${code}" ]] || fail "could not extract ${fn} from setup-ai.sh"
    eval "${code}"
done

# make_root <name> <complete|missing-io|no-marker|stale|wrong-version>
make_root() {
    local name="$1" kind="$2"
    local dir="${TEST_DIR}/${name}"
    local pkg="${dir}/node_modules/pi-extensible-workflows"
    mkdir -p "${pkg}/dist/src"
    case "${kind}" in
        complete|missing-io|no-marker)
            printf '{"name":"pi-extensible-workflows","version":"1.0.0"}\n' > "${pkg}/package.json"
            ;;
        wrong-version)
            printf '{"name":"pi-extensible-workflows","version":"0.0.1"}\n' > "${pkg}/package.json"
            ;;
        stale)
            : # no package.json: not an installed copy, must not count
            ;;
        *) fail "unknown root kind ${kind}" ;;
    esac
    case "${kind}" in
        complete|wrong-version) printf 'renameWithRetry();\n' > "${pkg}/dist/src/io.js" ;;
        no-marker) printf 'bare rename();\n' > "${pkg}/dist/src/io.js" ;;
        stale) printf 'bare rename();\n' > "${pkg}/dist/src/io.js" ;;
        missing-io) : ;;
    esac
    printf '%s' "${dir}"
}

expect() {
    local label="$1" want="$2"; shift 2
    if verify_pi_workflows_retry "$@"; then got=pass; else got=fail; fi
    [[ "${got}" == "${want}" ]] || fail "${label}: expected ${want}, got ${got}"
    printf 'ok: %s -> %s\n' "${label}" "${got}"
}

GOOD="$(make_root good complete)"
BAD_IO="$(make_root bad-io missing-io)"
BAD_MARKER="$(make_root bad-marker no-marker)"
WRONG_VERSION="$(make_root wrong-version wrong-version)"
STALE="$(make_root stale stale)"
EMPTY="${TEST_DIR}/empty-root"
mkdir -p "${EMPTY}"

expect "mixed roots (complete + installed, io.js missing)" fail "1.0.0" "${GOOD}" "${BAD_IO}"
expect "all complete" pass "1.0.0" "${GOOD}" "$(make_root good2 complete)"
expect "single installed, io.js missing" fail "1.0.0" "${BAD_IO}"
expect "single installed, marker missing" fail "1.0.0" "${BAD_MARKER}"
expect "no installed copies (empty + stale only)" pass "1.0.0" "${EMPTY}" "${STALE}"
expect "complete beside stale markerless artifact" pass "1.0.0" "${GOOD}" "${STALE}"

# #191: a managed-root copy with the retry marker but the wrong version is a
# silent version shadow: it must fail, naming root, expected and actual.
LOG_CAPTURE=""
expect "managed root with marker but wrong version" fail "1.0.0" "${WRONG_VERSION}"
[[ "${LOG_CAPTURE}" == *"version_mismatch"*"root=${WRONG_VERSION}"*"expected=1.0.0"*"actual=0.0.1"* ]] \
    || fail "version mismatch error does not name root, expected and actual: ${LOG_CAPTURE}"
printf 'ok: version mismatch error names root, expected and actual\n'

printf 'PASS: pi-workflows-retry passed all checks\n'
