#!/usr/bin/env bash
# SEC-09..SEC-14 (#226) Low/Info tail: SEC-09 re-validates HOME containment
# immediately before rm -rf; SEC-13 builds the Cockpit local path from the
# expected literal, never the wire asset name; SEC-10/11/12/14 are documented
# accepted risks at their sites. Static parity checks, offline.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"
MJS_FILE="${ROOT}/bin/setup-ai.mjs"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

must_contain() {
    local file="$1" needle="$2" label="$3"
    grep -Fq -- "${needle}" "${file}" || fail "${label} (missing: ${needle})"
}

# shellcheck disable=SC2016 # literal needles matched against installer sources
must_not_match() {
    local file="$1" pattern="$2" label="$3"
    if grep -Eq -- "${pattern}" "${file}"; then
        fail "${label} (found /${pattern}/ in ${file})"
    fi
}

line_of() {
    grep -nF -- "$1" "$2" | head -1 | cut -d: -f1 || true
}

# SEC-09: second containment check, immediately before the rm -rf.
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'containment changed before removal' "SEC-09: revalidation guard"
# shellcheck disable=SC2016 # literal needle
reval_line="$(line_of 'containment changed before removal' "${SH_FILE}")"
# shellcheck disable=SC2016 # literal needle
rm_line="$(line_of 'rm -rf -- "${target}"' "${SH_FILE}")"
[[ -n "${reval_line}" && -n "${rm_line}" && "${reval_line}" -lt "${rm_line}" ]] \
    || fail "SEC-09: revalidation (line ${reval_line:-none}) must precede rm -rf (line ${rm_line:-none})"

# SEC-13: local MSI path from the expected literal; wire name never joins a path.
# shellcheck disable=SC2016 # literal needle
must_not_match "${PS1_FILE}" 'Join-Path \$env:TEMP \$asset\.name' "SEC-13: wire asset name used as path"
# shellcheck disable=SC2016 # literal needle
must_contain "${PS1_FILE}" 'Join-Path $env:TEMP $expectedMsiName' "SEC-13: literal local filename"

# Accepted-risk notes at their sites (SEC-10 ps1+mjs, SEC-11 sh, SEC-14 sh).
# shellcheck disable=SC2016 # literal needle
must_contain "${PS1_FILE}" 'SEC-10 (accepted risk)' "SEC-10: ps1 accepted-risk note"
# shellcheck disable=SC2016 # literal needle
must_contain "${MJS_FILE}" 'SEC-10 (accepted risk)' "SEC-10: launcher accepted-risk note"
# shellcheck disable=SC2016 # literal needle
must_contain "${MJS_FILE}" 'SEC-12 (accepted risk)' "SEC-12: launcher env-override note"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'SEC-11 (accepted risk)' "SEC-11: sudo ln accepted-risk note"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'SEC-14 (accepted risk)' "SEC-14: pacman accepted-risk note"

printf 'sec09-14 tail OK\n'
