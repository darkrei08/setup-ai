#!/usr/bin/env bash
# Regression test for issue #190: a partial LLMLingua venv (directory and
# pyvenv.cfg present, bin/python missing) must be recreated with
# `uv venv --clear` instead of failing forever with 'A virtual environment
# already exists'. --clear is used ONLY in that guard; a healthy venv keeps
# the verified-runtime early return, and a fresh prefix creates without it.
# Mirror: tests/powershell-llmlingua-venv.ps1.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-llmlingua-venv.XXXXXXXX")"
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

code="$(extract_function mod_llmlingua)"
[[ -n "${code}" ]] || fail "could not extract mod_llmlingua from setup-ai.sh"

LOG_FILE="${TEST_DIR}/events.log"
section() { :; }
ensure_uv() { :; }
dry_run_note() { :; }
log_event() { printf '%s\n' "$*" >> "${LOG_FILE}"; }
run_cmd() {
    local _phase="$1"; shift
    "$@"
}
capture_cmd() {
    local var="$1"; shift 2
    [[ "${1:-}" == "--optional" ]] && shift
    local out
    out="$("$@")" || return $?
    printf -v "${var}" '%s' "${out}"
}
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
DRY_RUN=0
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
LLMLINGUA_PREFIX="${TEST_DIR}/unset"
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
LLMLINGUA_VERSION="0.2.2"
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
LLMLINGUA_TORCH_VERSION="2.6.0+cpu"
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
LLMLINGUA_PYTHON_VERSION="3.12"
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
LLMLINGUA_CPU_INDEX_URL="https://download.pytorch.org/whl/cpu"
# shellcheck disable=SC2034 # read by the eval'd mod_llmlingua
LLMLINGUA_PYPI_INDEX_URL="https://pypi.org/simple"
eval "${code}"

# Fake python: verification (-c) passes only when the .installed marker sits
# in the venv (parent of bin/) or beside the executable.
FAKE_PYTHON="${TEST_DIR}/fake-python"
cat > "${FAKE_PYTHON}" <<'EOF'
#!/bin/sh
here="$(dirname -- "$0")"
if [ -f "${here}/../.installed" ] || [ -f "${here}/.installed" ]; then
    printf '2.6.0+cpu\n'
    exit 0
fi
exit 1
EOF
chmod +x "${FAKE_PYTHON}"

# make_case <name> <partial|healthy|fresh|nonvenv>
make_case() {
    local name="$1" kind="$2"
    local dir="${TEST_DIR}/${name}"
    mkdir -p "${dir}/bin" "${dir}/prefix"
    cat > "${dir}/bin/uv" <<'EOF'
#!/bin/sh
printf 'uv %s\n' "$*" >> "${UV_LOG:?}"
if [ "$1" = "venv" ]; then
    clear=0
    for a in "$@"; do
        [ "$a" = "--clear" ] && clear=1
    done
    target=""
    for target; do :; done
    if [ -d "$target" ] && [ "$clear" != "1" ]; then
        printf 'error: A virtual environment already exists at: %s\n' "$target" >&2
        exit 2
    fi
    mkdir -p "${target}/bin"
    printf 'home = /fake\nuv = 0.12.19\n' > "${target}/pyvenv.cfg"
    cp "${FAKE_PY_TEMPLATE:?}" "${target}/bin/python"
    chmod +x "${target}/bin/python"
    exit 0
fi
if [ "$1" = "pip" ] && [ "$2" = "install" ]; then
    dry=0
    py=""
    prev=""
    for a in "$@"; do
        if [ "$prev" = "--python" ]; then py="$a"; fi
        [ "$a" = "--dry-run" ] && dry=1
        prev="$a"
    done
    if [ ! -x "$py" ]; then
        printf 'error: python interpreter missing at: %s\n' "$py" >&2
        exit 2
    fi
    if [ "$dry" = "1" ]; then
        printf ' + torch==%s\n' "${FAKE_TORCH_VERSION:?}"
        exit 0
    fi
    touch "$(dirname -- "$(dirname -- "$py")")/.installed"
    exit 0
fi
exit 0
EOF
    chmod +x "${dir}/bin/uv"
    case "${kind}" in
        partial)
            mkdir -p "${dir}/prefix/venv"
            printf 'home = /fake\nuv = 0.12.19\n' > "${dir}/prefix/venv/pyvenv.cfg"
            ;;
        healthy)
            mkdir -p "${dir}/prefix/venv/bin"
            printf 'home = /fake\nuv = 0.12.19\n' > "${dir}/prefix/venv/pyvenv.cfg"
            cp "${FAKE_PYTHON}" "${dir}/prefix/venv/bin/python"
            chmod +x "${dir}/prefix/venv/bin/python"
            : > "${dir}/prefix/venv/.installed"
            ;;
        fresh)
            ;;
        nonvenv)
            mkdir -p "${dir}/prefix/venv"
            printf 'keep me\n' > "${dir}/prefix/venv/keepme.txt"
            ;;
        *) fail "unknown case kind ${kind}" ;;
    esac
    printf '%s' "${dir}"
}

# run_case <dir>: echoes the module exit code; uv calls land in <dir>/uv.log.
run_case() {
    local dir="$1" rc=0
    : > "${LOG_FILE}"
    : > "${dir}/uv.log"
    (
        export PATH="${dir}/bin:/usr/bin:/bin"
        export UV_LOG="${dir}/uv.log"
        export FAKE_PY_TEMPLATE="${FAKE_PYTHON}"
        export FAKE_TORCH_VERSION="${LLMLINGUA_TORCH_VERSION}"
        export LLMLINGUA_PREFIX="${dir}/prefix"
        mod_llmlingua
    ) >>"${LOG_FILE}" 2>&1 || rc=$?
    printf '%s' "${rc}"
}

expect_in() {
    local label="$1" needle="$2" file="$3"
    grep -qF -- "${needle}" "${file}" || fail "${label}: expected '${needle}' in ${file}, got: $(cat "${file}")"
    printf 'ok: %s\n' "${label}"
}

expect_not_in() {
    local label="$1" needle="$2" file="$3"
    if grep -qF -- "${needle}" "${file}"; then
        fail "${label}: unexpected '${needle}' in ${file}, got: $(cat "${file}")"
    fi
    printf 'ok: %s\n' "${label}"
}

# Partial venv: recreated with --clear, then install proceeds and verifies.
PARTIAL="$(make_case partial partial)"
rc="$(run_case "${PARTIAL}")"
[[ "${rc}" == "0" ]] || fail "partial: expected exit 0, got ${rc}: $(cat "${LOG_FILE}")"
expect_in "partial: uv venv --clear used" "uv venv --clear" "${PARTIAL}/uv.log"
expect_in "partial: install proceeded after recreate" "uv pip install --python" "${PARTIAL}/uv.log"
expect_in "partial: installed and verified" "Installed and verified CPU-only LLMLingua" "${LOG_FILE}"
[[ -x "${PARTIAL}/prefix/venv/bin/python" ]] || fail "partial: bin/python still missing after recreate"
printf 'ok: partial: bin/python recreated\n'

# Healthy venv: verified-runtime early return, no venv recreation, no install.
HEALTHY="$(make_case healthy healthy)"
rc="$(run_case "${HEALTHY}")"
[[ "${rc}" == "0" ]] || fail "healthy: expected exit 0, got ${rc}: $(cat "${LOG_FILE}")"
expect_in "healthy: verified-runtime early return" "runtime_verified Existing CPU-only LLMLingua environment verified" "${LOG_FILE}"
expect_not_in "healthy: no uv venv recreation (no --clear wipe)" "uv venv" "${HEALTHY}/uv.log"
expect_not_in "healthy: no pip install" "uv pip install" "${HEALTHY}/uv.log"

# Fresh prefix: plain uv venv without --clear, then proceeds.
FRESH="$(make_case fresh fresh)"
rc="$(run_case "${FRESH}")"
[[ "${rc}" == "0" ]] || fail "fresh: expected exit 0, got ${rc}: $(cat "${LOG_FILE}")"
expect_in "fresh: plain uv venv created" "uv venv --python" "${FRESH}/uv.log"
expect_not_in "fresh: --clear not used without existing dir" "uv venv --clear" "${FRESH}/uv.log"
expect_in "fresh: installed and verified" "Installed and verified CPU-only LLMLingua" "${LOG_FILE}"

# Non-venv directory at the venv path: --clear must never run (it would
# delete unrelated user files); plain uv venv fails as before instead.
NONVENV="$(make_case nonvenv nonvenv)"
rc="$(run_case "${NONVENV}")"
[[ "${rc}" != "0" ]] || fail "nonvenv: expected failure, got exit 0"
expect_not_in "nonvenv: --clear never used on a non-venv directory" "uv venv --clear" "${NONVENV}/uv.log"
expect_in "nonvenv: plain uv venv attempted" "uv venv --python" "${NONVENV}/uv.log"
[[ -f "${NONVENV}/prefix/venv/keepme.txt" ]] || fail "nonvenv: unrelated file was deleted"
printf 'ok: nonvenv: unrelated files untouched\n'

printf 'PASS: llmlingua-venv passed all checks\n'
