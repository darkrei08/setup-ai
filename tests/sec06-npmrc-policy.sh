#!/usr/bin/env bash
# SEC-06 (#224): persisted .npmrc policy in Pi roots must stay scoped.
# allow-remote/allow-git are `root` (only URL/git specs in the root's own
# package.json), never `all`; ignore-scripts=false is passed per-command by
# the installer installs and never persisted. allow-scripts stays a closed
# name list. Static parity checks, offline.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"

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

for f in "${SH_FILE}" "${PS1_FILE}"; do
    must_not_match "${f}" 'allow-remote=all' "SEC-06: unscoped allow-remote"
    must_not_match "${f}" 'allow-git=all' "SEC-06: unscoped allow-git"
    must_contain "${f}" 'allow-remote=root' "SEC-06: root-scoped allow-remote"
    must_contain "${f}" 'allow-git=root' "SEC-06: root-scoped allow-git"
done

# Persisted ignore-scripts=false writes must be gone; per-command flags remain (x2 each).
# shellcheck disable=SC2016 # literal needle
must_not_match "${SH_FILE}" "printf '%s\\\\n' 'ignore-scripts=false'" "SEC-06: sh persists ignore-scripts=false"
must_not_match "${PS1_FILE}" '-Line "ignore-scripts=false"' "SEC-06: ps1 persists ignore-scripts=false"

for f in "${SH_FILE}" "${PS1_FILE}"; do
    count="$(grep -c -- '--ignore-scripts=false' "${f}" || true)"
    [[ "${count}" -ge 2 ]] || fail "SEC-06: expected >=2 per-command --ignore-scripts=false flags in ${f}, got ${count}"
done

# allow-scripts stays the closed package list in both implementations.
must_contain "${SH_FILE}" 'NPM12_INSTALL_SCRIPT_PACKAGES=(gentle-pi node-pty pi-tool-display)' "SEC-06: sh allow-scripts list unchanged"
must_contain "${PS1_FILE}" "@('gentle-pi','node-pty','pi-tool-display')" "SEC-06: ps1 allow-scripts list unchanged"

printf 'sec06 npmrc policy OK\n'
