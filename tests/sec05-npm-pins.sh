#!/usr/bin/env bash
# SEC-05 (#214): every npm/npx install the installer executes runs at an exact
# pinned version, byte-identical sh/ps1, never @latest and never bare. Static
# pin/parity + no-unpinned checks and extracted-helper fixture cases for the
# extras version verify (good / wrong version / wrong name). Offline: no network.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"

NPM_PIN="12.2.3"
SKILLS_PIN="1.10.1"
CLAUDE_NPM_PIN="2.1.341"
IMPECCABLE_PIN="4.13.8"
HYPERFRAMES_PIN="0.10.35"
TES_PIN="11.2.0"
OCR_PIN="1.14.11"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

must_contain() {
    local file="$1" needle="$2" label="$3"
    grep -Fq -- "${needle}" "${file}" || fail "${label} (missing: ${needle})"
}

must_not_contain() {
    local file="$1" needle="$2" label="$3"
    if grep -Fq -- "${needle}" "${file}"; then
        fail "${label} (found: ${needle})"
    fi
}

# ---------------------------------------------------------------- sh pins

must_contain "${SH_FILE}" "NPM_VERSION=\"${NPM_PIN}\"" "sh npm pin fixed"
must_contain "${SH_FILE}" "SKILLS_CLI_VERSION=\"${SKILLS_PIN}\"" "sh skills pin fixed"
must_contain "${SH_FILE}" "SKILLS_CLI_SPEC=\"skills@\${SKILLS_CLI_VERSION}\"" "sh skills spec"
must_contain "${SH_FILE}" "CLAUDE_CODE_NPM_VERSION=\"${CLAUDE_NPM_PIN}\"" "sh claude-code npm pin fixed"
must_contain "${SH_FILE}" "IMPECCABLE_VERSION=\"${IMPECCABLE_PIN}\"" "sh impeccable pin fixed"
must_contain "${SH_FILE}" "HYPERFRAMES_VERSION=\"${HYPERFRAMES_PIN}\"" "sh hyperframes pin fixed"
must_contain "${SH_FILE}" "TYPESCRIPT_EXPRESS_STARTER_VERSION=\"${TES_PIN}\"" "sh typescript-express-starter pin fixed"
must_contain "${SH_FILE}" "OPEN_CODE_REVIEW_VERSION=\"${OCR_PIN}\"" "sh open-code-review pin fixed"

must_contain "${SH_FILE}" "npm install -g \"npm@\${NPM_VERSION}\"" "sh npm install pinned"
must_contain "${SH_FILE}" "@anthropic-ai/claude-code@\${CLAUDE_CODE_NPM_VERSION}" "sh claude-code fallback pinned"
must_contain "${SH_FILE}" "npx --yes \"\${SKILLS_CLI_SPEC}\"" "sh skills installs use pinned spec"
must_contain "${SH_FILE}" "\"impeccable@\${IMPECCABLE_VERSION}\"" "sh impeccable pinned"
must_contain "${SH_FILE}" "\"hyperframes@\${HYPERFRAMES_VERSION}\"" "sh hyperframes pinned"
must_contain "${SH_FILE}" "\"impeccable@\${IMPECCABLE_VERSION}\" --version" "sh impeccable readback"
must_contain "${SH_FILE}" "\"hyperframes@\${HYPERFRAMES_VERSION}\" --version" "sh hyperframes readback"
must_contain "${SH_FILE}" "install_extras_global_package typescript-express-starter \"\${TYPESCRIPT_EXPRESS_STARTER_VERSION}\"" "sh extras typescript-express-starter pinned"
must_contain "${SH_FILE}" "install_extras_global_package @alibaba-group/open-code-review \"\${OPEN_CODE_REVIEW_VERSION}\"" "sh extras open-code-review pinned"
must_contain "${SH_FILE}" "npm install -g \"\${package}@\${expected_version}\"" "sh extras install uses pin"

must_not_contain "${SH_FILE}" "npm@latest" "sh no npm@latest"
must_not_contain "${SH_FILE}" "skills@latest" "sh no skills@latest"
must_not_contain "${SH_FILE}" "npm install -g @anthropic-ai/claude-code " "sh no bare claude-code global"
must_not_contain "${SH_FILE}" "npm install -g @anthropic-ai/claude-code\"" "sh no bare claude-code global quoted"
must_not_contain "${SH_FILE}" "npx --yes impeccable " "sh no bare impeccable npx"
must_not_contain "${SH_FILE}" "npx --yes hyperframes " "sh no bare hyperframes npx"
must_not_contain "${SH_FILE}" "npm install -g typescript-express-starter\"" "sh no bare typescript-express-starter global"
must_not_contain "${SH_FILE}" "npm install -g @alibaba-group/open-code-review\"" "sh no bare open-code-review global"

# ---------------------------------------------------------------- ps1 pins

must_contain "${PS1_FILE}" "\$NpmVersion = \"${NPM_PIN}\"" "ps1 npm pin fixed"
must_contain "${PS1_FILE}" "\$SkillsCliVersion = \"${SKILLS_PIN}\"" "ps1 skills pin fixed"
must_contain "${PS1_FILE}" "\$SkillsCliSpec = \"skills@\$SkillsCliVersion\"" "ps1 skills spec"
must_contain "${PS1_FILE}" "\$ClaudeCodeNpmVersion = \"${CLAUDE_NPM_PIN}\"" "ps1 claude-code npm pin fixed"
must_contain "${PS1_FILE}" "\$ImpeccableVersion = \"${IMPECCABLE_PIN}\"" "ps1 impeccable pin fixed"
must_contain "${PS1_FILE}" "\$HyperframesVersion = \"${HYPERFRAMES_PIN}\"" "ps1 hyperframes pin fixed"
must_contain "${PS1_FILE}" "\$TypescriptExpressStarterVersion = \"${TES_PIN}\"" "ps1 typescript-express-starter pin fixed"
must_contain "${PS1_FILE}" "\$OpenCodeReviewVersion = \"${OCR_PIN}\"" "ps1 open-code-review pin fixed"

must_contain "${PS1_FILE}" "npm install -g \"npm@\$NpmVersion\"" "ps1 npm install pinned"
must_contain "${PS1_FILE}" "@anthropic-ai/claude-code@\$ClaudeCodeNpmVersion" "ps1 claude-code fallback pinned"
must_contain "${PS1_FILE}" "npx --yes \$SkillsCliSpec" "ps1 skills installs use pinned spec"
must_contain "${PS1_FILE}" "\"impeccable@\$ImpeccableVersion\"" "ps1 impeccable pinned"
must_contain "${PS1_FILE}" "\"hyperframes@\$HyperframesVersion\"" "ps1 hyperframes pinned"
must_contain "${PS1_FILE}" "\"impeccable@\$ImpeccableVersion\" --version" "ps1 impeccable readback"
must_contain "${PS1_FILE}" "\"hyperframes@\$HyperframesVersion\" --version" "ps1 hyperframes readback"
must_contain "${PS1_FILE}" "Install-ExtrasGlobalPackage -Package 'typescript-express-starter' -ExpectedVersion \$TypescriptExpressStarterVersion" "ps1 extras typescript-express-starter pinned"
must_contain "${PS1_FILE}" "Install-ExtrasGlobalPackage -Package '@alibaba-group/open-code-review' -ExpectedVersion \$OpenCodeReviewVersion" "ps1 extras open-code-review pinned"
must_contain "${PS1_FILE}" "npm install -g \"\$Package@\$ExpectedVersion\"" "ps1 extras install uses pin"

must_not_contain "${PS1_FILE}" "npm@latest" "ps1 no npm@latest"
must_not_contain "${PS1_FILE}" "skills@latest" "ps1 no skills@latest"

# ------------------------------------------------------- sh helper fixtures

TMP="$(mktemp -d)"
trap 'rm -rf -- "${TMP}"' EXIT

# Extract extras_npm_package_verified verbatim (SEC-01/sec02 pattern).
helper="$(sed -n '/^extras_npm_package_verified() {/,/^}/p' "${SH_FILE}")"
[[ -n "${helper}" ]] || fail "could not extract extras_npm_package_verified"
eval "${helper}"

mkdir -p "${TMP}/pkg"
printf '{"name":"typescript-express-starter","version":"%s"}\n' "${TES_PIN}" > "${TMP}/pkg/package.json"
extras_npm_package_verified "typescript-express-starter" "${TMP}/pkg" "${TES_PIN}" \
    || fail "good name+version must verify"
extras_npm_package_verified "typescript-express-starter" "${TMP}/pkg" \
    || fail "name-only verify (uninstall path) must still pass"
if extras_npm_package_verified "typescript-express-starter" "${TMP}/pkg" "0.0.0-wrong"; then
    fail "wrong version must fail closed"
fi
if extras_npm_package_verified "some-other-package" "${TMP}/pkg" "${TES_PIN}"; then
    fail "wrong name must fail closed"
fi
if extras_npm_package_verified "typescript-express-starter" "${TMP}/missing" "${TES_PIN}"; then
    fail "missing package dir must fail closed"
fi

printf '%s\n' 'PASS: SEC-05 npm pins static parity + extras version verify fixtures'
