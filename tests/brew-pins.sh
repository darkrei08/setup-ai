#!/usr/bin/env bash
# Brew deferrals (#207/#210/#211/#212): every macOS brew install in setup-ai.sh
# is pinned. Evidence basis (recorded 2026-12-11):
# - herdr: homebrew/core formula stable 0.9.5, bottled; no versioned herdr@x.
# - codex: homebrew/cask codex version 0.177.1; no codex@<ver> cask.
# - opencode: anomalyco tap opencode.rb version 1.19.6 (GoReleaser).
# - gentle-ai: gentleman-programming/tap Formula/gentle-ai.rb v5.3.0 tracks
#   tap HEAD; no versioned formula -> macOS uses the pinned script path (#207).
# Static checks, offline. The formula-file SHA-256 pins below are the in-repo
# record of those files at pin time; overriding a URL requires the hash.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"

HERDR_FORMULA_SHA256="2eb7ead3ca300a5b09f2a686ee2ccc02cdfc196379cd302b04188b822913a20c"
CODEX_CASK_SHA256="036aac9110f72b1792e3364823099030e3e91b2b9e8995117b232da1ef228708"
OPENCODE_FORMULA_SHA256="de083c64cb07e3719f53c3d4b72379b5badd59f744438d3e0a118c294fd92659"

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

# Pinned brew formula pins present.
must_contain "${SH_FILE}" "HERDR_BREW_FORMULA_SHA256=\"\${HERDR_BREW_FORMULA_SHA256:-${HERDR_FORMULA_SHA256}}\"" "herdr brew formula pin"
must_contain "${SH_FILE}" "CODEX_BREW_CASK_SHA256=\"\${CODEX_BREW_CASK_SHA256:-${CODEX_CASK_SHA256}}\"" "codex brew cask pin"
must_contain "${SH_FILE}" "OPENCODE_BREW_FORMULA_SHA256=\"\${OPENCODE_BREW_FORMULA_SHA256:-${OPENCODE_FORMULA_SHA256}}\"" "opencode brew formula pin"

# Helper: download -> verify -> brew install <file>, in that order.
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'brew_install_pinned() {' "pinned brew helper exists"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'verify_installer_sha256 "${phase}" "${formula}" "${expected_sha256}"' "helper verifies before install"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'run_cmd "${phase}" brew install "${formula}"' "helper installs the verified file"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'run_cmd "${phase}" brew install --cask "${formula}"' "helper installs casks with --cask (#210)"

# Every pinned macOS branch uses the helper and fails closed on mismatch.
for tool in herdr codex opencode; do
    must_contain "${SH_FILE}" "brew_install_pinned \"${tool}\"" "${tool} macOS branch uses pinned helper"
done
# shellcheck disable=SC2016 # literal needle
must_not_match "${SH_FILE}" 'run_cmd "(herdr|codex|opencode)" brew install (herdr|--cask codex|anomalyco)' "no bare brew install by name for herdr/codex/opencode"
# shellcheck disable=SC2016 # literal needle
must_not_match "${SH_FILE}" '"WARN" "(herdr|codex|opencode)" "brew_version_mismatch"' "brew mismatch is fail-closed (ERROR), not WARN"

# gentle-ai: no brew path remains on macOS; script path with hash verify.
# shellcheck disable=SC2016 # literal needle
must_not_match "${SH_FILE}" 'brew (tap gentleman-programming/tap|install gentle-ai)' "gentle-ai macOS brew path removed (#207)"
# shellcheck disable=SC2016 # literal needle
must_contain "${SH_FILE}" 'verify_gentle_ai_installer "${installer}"' "gentle-ai script verify present (macOS included)"

printf 'brew pins OK\n'
