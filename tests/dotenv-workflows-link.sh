#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-dotenv-wf.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

# Fake minimal logging and run_cmd to isolate link_dotenv_workflow_extensions
DRY_RUN=0
dry_run_note() { :; }
run_cmd() { shift; "$@"; }
log_event() { :; }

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

eval "$(extract_function link_dotenv_workflow_extensions)"

# 1. Setup mock source
SRC_EXT="${TEST_DIR}/source/pi-ext-workflows"
SRC_BARREL="${TEST_DIR}/source/piextworkflows.ts"
mkdir -p "${SRC_EXT}"
touch "${SRC_EXT}/develop-issues.ts"
touch "${SRC_BARREL}"

TARGET_DIR="${TEST_DIR}/live/extensions/pi-ext-workflows"
TARGET_BARREL="${TEST_DIR}/live/extensions/piextworkflows.ts"

# 2. Test initial link creation
link_dotenv_workflow_extensions "${SRC_EXT}" "${TARGET_DIR}" "${SRC_BARREL}" "${TARGET_BARREL}" || fail "Initial link failed"
[[ -L "${TARGET_DIR}" ]] || fail "Target extension dir is not a symlink"
[[ -f "${TARGET_DIR}/develop-issues.ts" ]] || fail "develop-issues.ts not visible via symlink"
[[ -L "${TARGET_BARREL}" ]] || fail "Target barrel is not a symlink"

# 3. Test idempotency (re-running does not fail or nest)
link_dotenv_workflow_extensions "${SRC_EXT}" "${TARGET_DIR}" "${SRC_BARREL}" "${TARGET_BARREL}" || fail "Idempotent re-run failed"
[[ -L "${TARGET_DIR}" ]] || fail "Target extension dir is still a symlink"
[[ ! -e "${TARGET_DIR}/pi-ext-workflows" ]] || fail "Symlink was incorrectly nested on re-run"

# 4. Test protection of existing real directory (must not be deleted)
REAL_TARGET_DIR="${TEST_DIR}/live-real/extensions/pi-ext-workflows"
REAL_BARREL="${TEST_DIR}/live-real/extensions/piextworkflows.ts"
mkdir -p "${REAL_TARGET_DIR}"
touch "${REAL_TARGET_DIR}/develop-issues.ts"
touch "${REAL_TARGET_DIR}/user-custom-file.txt"

link_dotenv_workflow_extensions "${SRC_EXT}" "${REAL_TARGET_DIR}" "${SRC_BARREL}" "${REAL_BARREL}" || fail "Real dir link call failed"
[[ ! -L "${REAL_TARGET_DIR}" ]] || fail "Real directory was converted to symlink"
[[ -f "${REAL_TARGET_DIR}/user-custom-file.txt" ]] || fail "User file in real directory was deleted"

# 5. Dangling target-dir symlink (target missing: ! -e but -L) must be repointed
DANGLE_DIR="${TEST_DIR}/live-dangle/extensions/pi-ext-workflows"
DANGLE_BARREL="${TEST_DIR}/live-dangle/extensions/piextworkflows.ts"
mkdir -p "$(dirname -- "${DANGLE_DIR}")"
ln -s "${TEST_DIR}/no-such-target" "${DANGLE_DIR}"
[[ ! -e "${DANGLE_DIR}" && -L "${DANGLE_DIR}" ]] || fail "Dangling fixture was not created"

link_dotenv_workflow_extensions "${SRC_EXT}" "${DANGLE_DIR}" "${SRC_BARREL}" "${DANGLE_BARREL}" || fail "Dangling-dir link call failed"
[[ -L "${DANGLE_DIR}" ]] || fail "Dangling target dir is not a symlink after fix"
[[ "$(readlink "${DANGLE_DIR}")" == "${SRC_EXT}" ]] || fail "Dangling target dir was not repointed to source"
[[ -f "${DANGLE_DIR}/develop-issues.ts" ]] || fail "develop-issues.ts not visible via repointed dangling symlink"
[[ ! -e "${SRC_EXT}/pi-ext-workflows" ]] || fail "Symlink was incorrectly nested inside source on dangling repoint"

# 6. Barrel symlink-to-directory must replace the link itself, not nest inside it
BARREL_DIR="${TEST_DIR}/live-barrel/extensions/pi-ext-workflows"
BARREL_LINK="${TEST_DIR}/live-barrel/extensions/piextworkflows.ts"
BARREL_TARGET_DIR="${TEST_DIR}/barrel-target-dir"
mkdir -p "$(dirname -- "${BARREL_DIR}")" "${BARREL_TARGET_DIR}"
touch "${BARREL_TARGET_DIR}/marker.txt"
ln -s "${BARREL_TARGET_DIR}" "${BARREL_LINK}"
[[ -L "${BARREL_LINK}" && -d "${BARREL_LINK}" ]] || fail "Barrel-to-dir fixture was not created"

link_dotenv_workflow_extensions "${SRC_EXT}" "${BARREL_DIR}" "${SRC_BARREL}" "${BARREL_LINK}" || fail "Barrel-to-dir link call failed"
[[ -L "${BARREL_LINK}" ]] || fail "Barrel target is not a symlink after fix"
[[ "$(readlink "${BARREL_LINK}")" == "${SRC_BARREL}" ]] || fail "Barrel symlink-to-dir was not repointed to source barrel"
[[ -f "${BARREL_LINK}" ]] || fail "Barrel file not visible via repointed link"
[[ ! -e "${BARREL_TARGET_DIR}/piextworkflows.ts" ]] || fail "Barrel link was incorrectly nested inside its target directory"
[[ -f "${BARREL_TARGET_DIR}/marker.txt" ]] || fail "Barrel target directory contents were deleted"

printf 'PASS: dotenv-workflows-link passed all checks\n'
