#!/usr/bin/env bash
# uninstall_path_in_home must judge the physical parent, never the logical
# spelling: a symlinked segment inside HOME pointing outside must be refused
# before any recursive delete. Synthetic temp dirs only.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf -- "${WORK}"' EXIT

sed -n '/^uninstall_resolve_link() {/,/^}/p; /^uninstall_path_in_home() {/,/^}/p; /^uninstall_protected() {/,/^}/p; /^uninstall_remove_path() {/,/^}/p' \
    "${ROOT}/setup-ai.sh" > "${WORK}/functions.sh"
source "${WORK}/functions.sh"
log_event() { :; }

HOME="${WORK}/home"
PI_AGENT_DIR="${HOME}/.pi/agent"
UNINSTALL_PURGE=1
DRY_RUN=0
mkdir -p "${HOME}/real-inside" "${HOME}/.bun" "${WORK}/outside/victim-dir" "${WORK}/outside/sub" "${WORK}/rel" "${HOME}/rel"
printf 'keep\n' > "${WORK}/outside/victim-dir/keep.txt"
printf 'keep\n' > "${HOME}/real-inside/existing.txt"
ln -s "${WORK}/outside" "${HOME}/link-out"
ln -s "${HOME}/real-inside" "${HOME}/link-in"
ln -s "${WORK}/outside/sub" "${HOME}/link-deep"

allowed() { uninstall_path_in_home "$1"; }
refused() { ! uninstall_path_in_home "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

allowed "${HOME}/.bun" || fail "plain path inside HOME refused"
allowed "${HOME}/link-in/tool" || fail "symlink inside HOME resolving inside refused"
refused "${HOME}/link-out/victim-dir" || fail "symlinked parent escaping HOME allowed"
refused "${HOME}/link-out/victim-dir/keep.txt" || fail "file under escaping symlink allowed"
# Missing parents resolve from the nearest existing ancestor (an earlier
# catalog entry may already have removed the parent, e.g. ~/.nvm before the
# legacy unit check); the normalized tail must still stay inside HOME.
allowed "${HOME}/missing/tool" || fail "missing parent inside HOME refused"
refused "${HOME}/missing/../../outside/tool" || fail "missing parent with .. escaping HOME allowed"
refused "${HOME}/link-out/missing/tool" || fail "missing parent under escaping symlink allowed"
refused "${HOME}/real-inside/../../outside/victim-dir" || fail ".. traversal escaping HOME allowed"
# symlink followed by .. must resolve through the link target (cd -P), not
# collapse lexically back into HOME the way logical cd does.
refused "${HOME}/link-deep/../keep.txt" || fail "symlink-plus-.. traversal escaping HOME allowed"
allowed "${HOME}/link-in/../.bun" || fail "symlink-plus-.. traversal staying inside HOME refused"
allowed "${HOME}/real-inside/../.bun" || fail ".. traversal staying inside HOME refused"
refused "${HOME}" || fail "HOME itself allowed"
refused "${HOME}/" || fail "HOME with trailing slash allowed"
refused "${HOME}/." || fail "HOME/. allowed"
refused "${HOME}/.." || fail "HOME/.. allowed"
refused "" || fail "empty path allowed"
refused "/etc/passwd" || fail "absolute path outside HOME allowed"

# Relative paths resolve against the physical cwd.
( cd -- "${HOME}" && allowed "rel/tool" ) || fail "relative path inside HOME refused"
( cd -- "${WORK}/outside" && refused "rel/tool" ) || fail "relative path outside HOME allowed"

# End to end through the recursive-delete caller: the outside victim survives,
# a path that physically stays inside HOME is removed.
out="$(uninstall_remove_path "${HOME}/link-out/victim-dir" d)"
[[ -f "${WORK}/outside/victim-dir/keep.txt" ]] || fail "recursive delete escaped HOME through a symlink: ${out}"
mkdir -p "${HOME}/real-inside/tool-dir"
out="$(uninstall_remove_path "${HOME}/link-in/tool-dir" d)"
[[ ! -e "${HOME}/real-inside/tool-dir" ]] || fail "path resolving inside HOME was not removed: ${out}"

printf '%s\n' 'PASS: uninstall_path_in_home resolves the physical parent and refuses escapes'
