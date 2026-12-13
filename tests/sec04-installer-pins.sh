#!/usr/bin/env bash
# SEC-04 (#222): ai-memory-kit and nvm installers are SHA-256-verified before
# execution. Static pin/parity + ordering checks, plus a runtime fixture on
# the extracted verify_installer_sha256 helper (recomputed digest, mismatch
# fails closed). Offline: no network.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"

AIMEM_SH_SHA256="79516123c73cf4347cd9022408481ef2e9884b893206fa2dc77ade760cbdcfb4"
AIMEM_PS1_SHA256="9bfc75eb5d64d2c5844bd685f4fa73c64cff1d3edd46b0d604d00efa385992c7"
NVM_SH_SHA256="2d8359a64a3cb07c02389ad88ceecd43f2fa469c06104f92f98df5b6f315275f"
WRONG_SHA="0000000000000000000000000000000000000000"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

must_contain() {
    local file="$1" needle="$2" label="$3"
    grep -Fq -- "${needle}" "${file}" || fail "${label} (missing: ${needle})"
}

line_of() {
    grep -nF -- "$1" "$2" | head -1 | cut -d: -f1 || true
}

assert_before() {
    # $1 = first needle, $2 = later needle, $3 = label, $4 = file
    local before_line after_line
    before_line="$(line_of "$1" "$4")"
    after_line="$(line_of "$2" "$4")"
    [[ -n "${before_line}" && -n "${after_line}" && "${before_line}" -lt "${after_line}" ]] \
        || fail "${3} (lines: ${before_line} !< ${after_line})"
}

# --- sh pins ---
must_contain "${SH_FILE}" "AIMEM_INSTALL_SHA256=\"\${AIMEM_INSTALL_SHA256:-${AIMEM_SH_SHA256}}\"" "sh AIMEM pin"
must_contain "${SH_FILE}" "NVM_INSTALL_SHA256=\"\${NVM_INSTALL_SHA256:-${NVM_SH_SHA256}}\"" "sh NVM pin"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'verify_installer_sha256 "ai-memory" "${installer}" "${AIMEM_INSTALL_SHA256}"' "sh ai-memory verify"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'verify_installer_sha256 "node" "${installer}" "${NVM_INSTALL_SHA256}"' "sh nvm verify"

# Ordering: ai-memory verify after download and before the sed patch + execution;
# nvm verify after download and before bash.
# shellcheck disable=SC2016 # literal needle
assert_before 'ai-memory-kit/${AIMEM_REF}/install.sh' 'verify_installer_sha256 "ai-memory"' "sh: verify after ai-memory download" "${SH_FILE}"
# shellcheck disable=SC2016 # literal needle
assert_before 'verify_installer_sha256 "ai-memory"' 'bash "${installer}" --no-skill' "sh: verify before ai-memory exec" "${SH_FILE}"
# shellcheck disable=SC2016 # literal needle
assert_before 'nvm-sh/nvm/${NVM_VERSION}/install.sh' 'verify_installer_sha256 "node"' "sh: verify after nvm download" "${SH_FILE}"
# shellcheck disable=SC2016 # literal needle
assert_before 'verify_installer_sha256 "node"' 'run_cmd "node" bash "${installer}"' "sh: verify before nvm exec" "${SH_FILE}"

# --- ps1 pin + ordering ---
# shellcheck disable=SC2016 # literal needle
must_contain "${PS1_FILE}" '"'"${AIMEM_PS1_SHA256}"'"' "ps1 AIMEM pin"
# shellcheck disable=SC2016 # literal needle
must_contain "${PS1_FILE}" 'Get-FileHash -LiteralPath $installer -Algorithm SHA256' "ps1 hash computed"
# shellcheck disable=SC2016 # literal needle
must_contain "${PS1_FILE}" 'ai-memory installer checksum mismatch' "ps1 mismatch throws"
# shellcheck disable=SC2016 # literal needle
assert_before 'ai-memory-kit/$aimemRef/install.ps1' 'Get-FileHash -LiteralPath $installer' "ps1: hash after download" "${PS1_FILE}"
# shellcheck disable=SC2016 # literal needle
assert_before 'Get-FileHash -LiteralPath $installer' "Replace('/tar.gz/refs/heads/" "ps1: hash before installer patch" "${PS1_FILE}"
# shellcheck disable=SC2016 # literal needle
assert_before 'Get-FileHash -LiteralPath $installer' '-ExecutionPolicy Bypass -File $installer' "ps1: hash before installer exec" "${PS1_FILE}"

# --- runtime fixture: extracted helper recomputes and fails closed ---
fixture_dir="$(mktemp -d)"
trap 'rm -rf "${fixture_dir}"' EXIT
printf 'fixture installer payload\n' > "${fixture_dir}/installer.sh"
if command -v sha256sum >/dev/null 2>&1; then
    good_sha="$(sha256sum "${fixture_dir}/installer.sh" | cut -d' ' -f1)"
else
    good_sha="$(shasum -a 256 "${fixture_dir}/installer.sh" | cut -d' ' -f1)"
fi

sed -n '/^verify_installer_sha256()/,/^}/p' "${SH_FILE}" > "${fixture_dir}/helper.sh"
grep -q '^verify_installer_sha256()' "${fixture_dir}/helper.sh" || fail "helper extraction failed"

# Minimal stubs for the helper's log_event contract.
cat >> "${fixture_dir}/helper.sh" <<'STUB'
log_event() { printf '%s %s %s\n' "$1" "$2" "$3"; }
STUB

# shellcheck disable=SC1091
source "${fixture_dir}/helper.sh"
verify_installer_sha256 "fixture" "${fixture_dir}/installer.sh" "${good_sha}" \
    || fail "fixture: correct digest rejected"
if verify_installer_sha256 "fixture" "${fixture_dir}/installer.sh" "${WRONG_SHA}" 2>/dev/null; then
    fail "fixture: wrong digest accepted"
fi

printf 'sec04 installer pins OK\n'
