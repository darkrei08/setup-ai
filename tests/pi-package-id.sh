#!/usr/bin/env bash
# Regression test for issue #177: pi_package_id must keep the npm scope, so
# @other/pi-extensible-workflows is not mistaken for the pi-workflows module's
# pi-extensible-workflows. Unscoped, git and local sources keep the basename
# id callers already expect. Mirror: tests/powershell-pi-package-id.ps1.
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
# A bare @scope/name has no npm: prefix, so it stays a local path (basename),
# exactly as the identity helper in pi_package_node treats it.
expect "@scope/name@version" "name"

# Same basename under different scopes never collides, nor with the unscoped name.
expect_not "npm:@other/pi-extensible-workflows" "${INTENDED}"
expect_not "npm:@a/pkg" "npm:@b/pkg"
expect_not "npm:@a/pkg" "npm:pkg"

# Remote and local sources keep the basename id existing callers expect:
# no id is invented for them, and any source form of the owned package (a git
# repo or local checkout named pi-extensible-workflows) is still recognised.
expect "git:github.com/owner/repo@feat/branch" "repo"
expect "git:github.com/owner/pi-extensible-workflows@main" "pi-extensible-workflows"
expect "git:https://github.com/owner/repo.git#v1" "repo"
expect "github:owner/repo" "repo"
expect "/home/u/git/pi-extensible-workflows" "pi-extensible-workflows"
expect "~/git/personale/pi-cockpit-tools-sync" "pi-cockpit-tools-sync"

printf 'PASS: pi-package-id passed all checks\n'
