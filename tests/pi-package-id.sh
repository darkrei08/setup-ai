#!/usr/bin/env bash
# Regression tests for issues #177 and #188: pi_package_id must keep the npm
# scope, so @other/pi-extensible-workflows is not mistaken for the
# pi-workflows module's pi-extensible-workflows; and git/local sources keep
# their full normalized identity, so an unrelated source that merely shares
# the basename is not skipped as the owned package. Only the npm form of
# pi-extensible-workflows maps to the owned id. Mirror:
# tests/powershell-pi-package-id.ps1.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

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

code="$(extract_function pi_package_id)"
[[ -n "${code}" ]] || fail "could not extract pi_package_id from setup-ai.sh"
eval "${code}"

expect() {
    local spec="$1" want="$2" got
    got="$(pi_package_id "${spec}")"
    [[ "${got}" == "${want}" ]] || fail "pi_package_id '${spec}': expected '${want}', got '${got}'"
    printf 'ok: %s -> %s\n' "${spec}" "${got}"
}

expect_not() {
    local spec="$1" other="$2" got other_got
    got="$(pi_package_id "${spec}")"
    other_got="$(pi_package_id "${other}")"
    [[ "${got}" != "${other_got}" ]] || fail "pi_package_id '${spec}' collides with '${other}' ('${got}')"
    printf 'ok: %s -> %s (distinct from %s)\n' "${spec}" "${got}" "${other}"
}

INTENDED="npm:pi-extensible-workflows"

# Unscoped npm specs keep the pre-fix id.
expect "${INTENDED}" "pi-extensible-workflows"
expect "npm:pi-extensible-workflows@1.2.3" "pi-extensible-workflows"
expect "npm:plain@version" "plain"

# Scoped npm specs keep the scope, with or without a version suffix.
expect "npm:@other/pi-extensible-workflows" "@other/pi-extensible-workflows"
expect "npm:@other/pi-extensible-workflows@1.2.3" "@other/pi-extensible-workflows"
expect "npm:@scope/name@version" "@scope/name"
# A bare @scope/name has no npm: prefix, so it stays a local path,
# exactly as the identity helper in pi_package_node treats it.
expect "@scope/name@version" "local:@scope/name"

# Same basename under different scopes never collides, nor with the unscoped name.
expect_not "npm:@other/pi-extensible-workflows" "${INTENDED}"
expect_not "npm:@a/pkg" "npm:@b/pkg"
expect_not "npm:@a/pkg" "npm:pkg"

# Git and local sources keep their full normalized identity (the same
# normalization the identity helper uses), so they never collide with the
# owned npm id merely by sharing the basename (#188).
expect "git:github.com/owner/repo@feat/branch" "git:github.com/owner/repo"
expect "git:github.com/owner/pi-extensible-workflows@main" "git:github.com/owner/pi-extensible-workflows"
expect "git:https://github.com/owner/repo.git#v1" "git:https://github.com/owner/repo"
expect "github:owner/repo" "git:owner/repo"
expect "/home/u/git/pi-extensible-workflows" "local:/home/u/git/pi-extensible-workflows"
expect "/home/u/git/pi-extensible-workflows/" "local:/home/u/git/pi-extensible-workflows"
expect "~/git/personale/pi-cockpit-tools-sync" "local:${HOME}/git/personale/pi-cockpit-tools-sync"
expect_not "/home/dev/work/pi-extensible-workflows" "${INTENDED}"
expect_not "git:github.com/someone-else/pi-extensible-workflows" "${INTENDED}"
expect_not "git:github.com/darkrei08/pi-extensible-workflows" "${INTENDED}"

printf 'PASS: pi-package-id passed all checks\n'
