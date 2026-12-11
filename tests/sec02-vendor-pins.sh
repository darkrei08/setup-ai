#!/usr/bin/env bash
# SEC-02 (#209): every vendor installer download is version- or content-pinned
# and SHA-256-verified before execution. Static pin/parity + ordering checks,
# plus extracted-helper fixture cases (good / bad / missing hasher, per phase).
# Offline: no network, ps1 side is static-only (same scope as sec01).
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"

# Pins recorded 2026-12-11 (see exploration notes for sources/digests).
UV_VERSION_PIN="0.13.14"
UV_SH_SHA256="ff643032562f2ad4a85b0553e8c00193521b244b8dfbabaa8b10d4a02b8969b7"
UV_PS1_SHA256="95087dd5e6bf9cc63fb5b603424cd19024a8761fecd6ff3fbc7121e49ebcdc23"
BUN_VERSION_PIN="bun-v1.4.5"
BUN_SH_SHA256="04882bf41679d49d9af108657a1e5515bf04fdf2940d12c0d0b1e5d79dc53be8"
BUN_PS1_SHA256="11195a540a5e7ce6c6992e044b8c0dde17dbb254448098a24d21dd878c796daa"
PI_SH_SHA256="002b54681059b7e0b0d6581d96bfe6502128ba84835d7fc3bfa2a8b63088a137"
PI_PS1_SHA256="3ba23d3451e17649495bdee14414ec1f3616ad7ae7246b4edd2e7166e7b3af51"
HERDR_REF_PIN="v0.9.5"
HERDR_SH_SHA256="bf83668c944cff30b3365eee5a4fe15ff61a4b749ab0c73b98e7a203f70893dd"
HERDR_PS1_SHA256="369e0d2b5a5f976e11b512f3c4b610a2eba6119732b292a2f587ca8f80fe0baf"
CLAUDE_SH_SHA256="2c5506d110560bf618bbe88f678f2c2a0047c86a9c6585fc84976120b1de0b44"
CODEX_VERSION_PIN="0.177.1"
CODEX_SH_SHA256="a1b306ce2341477eb7d1394055936020e2e1e2889ef02381b2265b57b37b991d"
CODEX_PS1_SHA256="3b64bb89a409ba3f8f19cc4caf6a44acba1701033e31b70bf0506474c580e980"
ANTIGRAVITY_SH_SHA256="62966c07365423bd4dc209355060744058fb30d60f5323e2d360e39de64e5042"
ANTIGRAVITY_PS1_SHA256="51c2cb4fada22ce0228da71b9506370383d6544bfebcec85fe7616a52b805344"
OPENCODE_VERSION_PIN="1.19.6"
OPENCODE_SH_SHA256="a2dd59522b9a091b6cdb2e4870c0f2135f7da09807cd5a7e04222d4316925b72"
WRONG_SHA="0000000000000000000000000000000000000000"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

must_contain() {
    local file="$1" needle="$2" label="$3"
    grep -Fq -- "${needle}" "${file}" || fail "${label} (missing: ${needle})"
}

must_not_contain_match() {
    local file="$1" pattern="$2" label="$3"
    if grep -Eq -- "${pattern}" "${file}"; then
        fail "${label} (found /${pattern}/)"
    fi
}

first_line() {
    # $1 = fixed needle, $2 = file; prints line number or empty.
    grep -nF -- "$1" "$2" | head -1 | cut -d: -f1 || true
}

assert_before() {
    # $1 = must-come-first needle, $2 = must-come-after needle, $3 = label, $4 = file
    local before_line after_line
    before_line="$(grep -nF -- "$1" "$4" | head -1 | cut -d: -f1 || true)"
    after_line="$(grep -nF -- "$2" "$4" | head -1 | cut -d: -f1 || true)"
    if [[ -z "${before_line}" || -z "${after_line}" || "${before_line}" -ge "${after_line}" ]]; then
        fail "$3 (before-line '${1}'=${before_line:-none} must precede '${2}'=${after_line:-none})"
    fi
}

# ---------------------------------------------------------------- sh pins

must_contain "${SH_FILE}" "UV_VERSION=\"\${UV_VERSION:-${UV_VERSION_PIN}}\"" "sh uv version default"
must_contain "${SH_FILE}" "UV_INSTALL_SHA256=\"\${UV_INSTALL_SHA256:-${UV_SH_SHA256}}\"" "sh uv sha256 default"
must_contain "${SH_FILE}" "github.com/astral-sh/uv/releases/download/\${UV_VERSION}/uv-installer.sh" "sh uv pinned URL"

must_contain "${SH_FILE}" "BUN_VERSION=\"\${BUN_VERSION:-${BUN_VERSION_PIN}}\"" "sh bun version default"
must_contain "${SH_FILE}" "BUN_INSTALL_SHA256=\"\${BUN_INSTALL_SHA256:-${BUN_SH_SHA256}}\"" "sh bun sha256 default"

must_contain "${SH_FILE}" "PI_INSTALL_SHA256=\"\${PI_INSTALL_SHA256:-${PI_SH_SHA256}}\"" "sh pi sha256 default (content pin)"

must_contain "${SH_FILE}" "HERDR_REF=\"\${HERDR_REF:-${HERDR_REF_PIN}}\"" "sh herdr ref default"
must_contain "${SH_FILE}" "HERDR_INSTALL_SHA256=\"\${HERDR_INSTALL_SHA256:-${HERDR_SH_SHA256}}\"" "sh herdr sha256 default"
must_contain "${SH_FILE}" "raw.githubusercontent.com/herdrdev/herdr/\${HERDR_REF}/distribution/install.sh" "sh herdr pinned URL"

must_contain "${SH_FILE}" "CLAUDE_CODE_INSTALL_SHA256=\"\${CLAUDE_CODE_INSTALL_SHA256:-${CLAUDE_SH_SHA256}}\"" "sh claude-code sha256 default (content pin)"

must_contain "${SH_FILE}" "CODEX_VERSION=\"\${CODEX_VERSION:-${CODEX_VERSION_PIN}}\"" "sh codex version default"
must_contain "${SH_FILE}" "CODEX_INSTALL_SHA256=\"\${CODEX_INSTALL_SHA256:-${CODEX_SH_SHA256}}\"" "sh codex sha256 default"
must_contain "${SH_FILE}" "github.com/openai/codex/releases/download/rust-v\${CODEX_VERSION}/install.sh" "sh codex pinned URL"
must_contain "${SH_FILE}" "CODEX_RELEASE=\"\${CODEX_VERSION}\"" "sh codex exports CODEX_RELEASE"

must_contain "${SH_FILE}" "ANTIGRAVITY_INSTALL_SHA256=\"\${ANTIGRAVITY_INSTALL_SHA256:-${ANTIGRAVITY_SH_SHA256}}\"" "sh antigravity sha256 default (content pin)"

must_contain "${SH_FILE}" "OPENCODE_VERSION=\"\${OPENCODE_VERSION:-${OPENCODE_VERSION_PIN}}\"" "sh opencode version default"
must_contain "${SH_FILE}" "OPENCODE_INSTALL_SHA256=\"\${OPENCODE_INSTALL_SHA256:-${OPENCODE_SH_SHA256}}\"" "sh opencode sha256 default"
must_contain "${SH_FILE}" "raw.githubusercontent.com/anomalyco/opencode/v\${OPENCODE_VERSION}/install" "sh opencode pinned URL"

must_contain "${SH_FILE}" "verify_installer_sha256()" "sh factors generic verify_installer_sha256"
must_contain "${SH_FILE}" "verify_gentle_ai_installer()" "sh keeps verify_gentle_ai_installer (sec01 extraction)"

# Moving URLs are gone from SEC-02 sites. Cockpit's releases/latest (SEC-03) and
# nvim's (SEC-03) are still present by design and are not matched here.
must_not_contain_match "${SH_FILE}" "astral\\.sh/uv/install" "sh has no moving uv URL"
must_not_contain_match "${SH_FILE}" "chatgpt\\.com/codex/install" "sh has no moving codex URL"
must_not_contain_match "${SH_FILE}" "herdr\\.dev/install" "sh has no moving herdr URL"
must_not_contain_match "${SH_FILE}" "opencode\\.ai/install" "sh has no moving opencode URL"
must_not_contain_match "${SH_FILE}" "anomalyco/opencode/releases/latest" "sh drops opencode releases/latest resolution"

# Version arguments reach the vendor installers.
must_contain "${SH_FILE}" 'bash "${installer}" "${BUN_VERSION}"' "sh bun runs installer with pinned version arg"
must_contain "${SH_FILE}" '"version_mismatch" "Installed Bun version does not match the pin"' "sh bun installed-version readback fails closed"
must_contain "${SH_FILE}" '"version_mismatch" "Installed Codex version does not match the pin"' "sh codex installed-version readback fails closed"
must_contain "${SH_FILE}" 'brew_version_mismatch' "sh codex brew macOS readback warns on pin drift (#210)"
must_contain "${SH_FILE}" 'brew_install_pinned "codex"' "sh codex brew path installs the pinned cask file (#210)"
must_not_contain_match "${SH_FILE}" "deferred to #21[0-2]" "sh brew deferral comments are gone (#210/#211/#212)"
must_contain "${SH_FILE}" 'npm install -g "opencode-ai@${OPENCODE_VERSION}"' "sh opencode npm fallback installs the pinned version"
must_contain "${SH_FILE}" '"version_mismatch" "Installed opencode version does not match the pin"' "sh opencode npm fallback readback fails closed"
must_contain "${PS1_FILE}" '"Installed Bun version does not match the pin"' "ps1 bun pre-existing readback fails closed (already_present branch, 4 occurrences incl. fresh path)"
must_contain "${PS1_FILE}" '"Installed Bun version does not match the pin"' "ps1 bun installed-version readback fails closed"
must_contain "${PS1_FILE}" '"Installed Codex version does not match the pin"' "ps1 codex installed-version readback fails closed"
must_contain "${SH_FILE}" '"--version" "${OPENCODE_VERSION}"' "sh opencode runs installer with pinned --version"

# ---------------------------------------------------------------- ps1 pins

must_contain "${PS1_FILE}" "\$UvVersion = if (\$env:UV_VERSION) { \$env:UV_VERSION } else { \"${UV_VERSION_PIN}\" }" "ps1 uv version default"
must_contain "${PS1_FILE}" "\$UvInstallSha256 = if (\$env:UV_INSTALL_SHA256) { \$env:UV_INSTALL_SHA256 } else { \"${UV_PS1_SHA256}\" }" "ps1 uv sha256 default"
must_contain "${PS1_FILE}" "github.com/astral-sh/uv/releases/download/\$UvVersion/uv-installer.ps1" "ps1 uv pinned URL"

must_contain "${PS1_FILE}" "\$BunVersion = if (\$env:BUN_VERSION) { \$env:BUN_VERSION } else { \"${BUN_VERSION_PIN}\" }" "ps1 bun version default"
must_contain "${PS1_FILE}" "\$BunInstallSha256 = if (\$env:BUN_INSTALL_SHA256) { \$env:BUN_INSTALL_SHA256 } else { \"${BUN_PS1_SHA256}\" }" "ps1 bun sha256 default"

must_contain "${PS1_FILE}" "\$PiInstallSha256 = if (\$env:PI_INSTALL_SHA256) { \$env:PI_INSTALL_SHA256 } else { \"${PI_PS1_SHA256}\" }" "ps1 pi sha256 default (content pin)"

must_contain "${PS1_FILE}" "\$HerdrRef = if (\$env:HERDR_REF) { \$env:HERDR_REF } else { \"${HERDR_REF_PIN}\" }" "ps1 herdr ref default"
must_contain "${PS1_FILE}" "\$HerdrInstallSha256 = if (\$env:HERDR_INSTALL_SHA256) { \$env:HERDR_INSTALL_SHA256 } else { \"${HERDR_PS1_SHA256}\" }" "ps1 herdr sha256 default"
must_contain "${PS1_FILE}" "raw.githubusercontent.com/herdrdev/herdr/\$HerdrRef/distribution/install.ps1" "ps1 herdr pinned URL"
must_contain "${PS1_FILE}" "latest.json manifest remains moving" "ps1 herdr comment flags the moving manifest (follow-up)"

must_contain "${PS1_FILE}" "\$CodexVersion = if (\$env:CODEX_VERSION) { \$env:CODEX_VERSION } else { \"${CODEX_VERSION_PIN}\" }" "ps1 codex version default"
must_contain "${PS1_FILE}" "\$CodexInstallSha256 = if (\$env:CODEX_INSTALL_SHA256) { \$env:CODEX_INSTALL_SHA256 } else { \"${CODEX_PS1_SHA256}\" }" "ps1 codex sha256 default"
must_contain "${PS1_FILE}" "github.com/openai/codex/releases/download/rust-v\$CodexVersion/install.ps1" "ps1 codex pinned URL"
must_contain "${PS1_FILE}" "\$env:CODEX_RELEASE = \$CodexVersion" "ps1 codex sets CODEX_RELEASE"

must_contain "${PS1_FILE}" "\$AntigravityInstallSha256 = if (\$env:ANTIGRAVITY_INSTALL_SHA256) { \$env:ANTIGRAVITY_INSTALL_SHA256 } else { \"${ANTIGRAVITY_PS1_SHA256}\" }" "ps1 antigravity sha256 default (content pin)"

must_contain "${PS1_FILE}" "function Install-PinnedRemoteScript" "ps1 factors Install-PinnedRemoteScript"
must_contain "${PS1_FILE}" "Install-GentleAiPinned" "ps1 keeps Install-GentleAiPinned (sec01)"
must_contain "${PS1_FILE}" "Get-FileHash" "ps1 hashes downloaded installers"

must_not_contain_match "${PS1_FILE}" "astral\\.sh/uv/install" "ps1 has no moving uv URL"
must_not_contain_match "${PS1_FILE}" "chatgpt\\.com/codex/install" "ps1 has no moving codex URL"
must_not_contain_match "${PS1_FILE}" "herdr\\.dev/install" "ps1 has no moving herdr URL"

# sh-only vendors stay absent in ps1 (a future ps1 site without a pin must fail).
must_not_contain_match "${PS1_FILE}" "ClaudeCodeInstallSha256|CLAUDE_CODE_INSTALL_SHA256" "no sh-only claude pin var in ps1"
must_not_contain_match "${PS1_FILE}" "OpencodeInstallSha256|OPENCODE_INSTALL_SHA256" "no sh-only opencode script pin in ps1 (npm-only there)"
must_contain "${PS1_FILE}" '$OpencodeVersion = if ($env:OPENCODE_VERSION) { $env:OPENCODE_VERSION } else { "1.19.6" }' "ps1 opencode version pin matches sh OPENCODE_VERSION"
must_contain "${PS1_FILE}" '"opencode-ai@$OpencodeVersion"' "ps1 opencode npm install is pinned"
must_contain "${PS1_FILE}" '"Installed opencode version does not match the pin"' "ps1 opencode installed-version readback fails closed"
must_not_contain_match "${PS1_FILE}" "claude\\.ai/install|opencode\\.ai/install" "no moving claude/opencode URL in ps1"

# ------------------------------------------------------- version port parity
sh_extract() { sed -n "s/^${1}=\"\\\${${1}:-\\([^\"]*\\)}\"/\\1/p" "${SH_FILE}" | head -1; }
ps1_extract() { sed -n "s/^\\\$${2} = if (\\\$env:${1}) { \\\$env:${1} } else { \"\\([^\"]*\\)\" }/\\1/p" "${PS1_FILE}" | head -1; }

check_version_parity() {
    local env_name="$1" ps1_var="$2" expected="$3" label="$4"
    local sh_value ps1_value
    sh_value="$(sh_extract "${env_name}")"
    ps1_value="$(ps1_extract "${env_name}" "${ps1_var}")"
    [[ "${sh_value}" == "${expected}" && "${ps1_value}" == "${sh_value}" ]] \
        || fail "${label} parity: sh='${sh_value}' ps1='${ps1_value}' expected='${expected}'"
}

check_version_parity "UV_VERSION" "UvVersion" "${UV_VERSION_PIN}" "uv version"
check_version_parity "BUN_VERSION" "BunVersion" "${BUN_VERSION_PIN}" "bun version"
check_version_parity "HERDR_REF" "HerdrRef" "${HERDR_REF_PIN}" "herdr ref"
check_version_parity "CODEX_VERSION" "CodexVersion" "${CODEX_VERSION_PIN}" "codex version"

# ------------------------------------------------------------ sh ordering
# The verify call must precede the exec line at every sh site. Dry-run notes
# sit before verify at the curl-then-note sites (verify is after the dry-run
# return), so per-site needles are the phase verify line and the run line.
assert_before 'verify_installer_sha256 "uv"' 'env UV_INSTALL_DIR=' "sh uv verify precedes exec" "${SH_FILE}"
assert_before 'verify_installer_sha256 "bun"' 'bash "${installer}" "${BUN_VERSION}"' "sh bun verify precedes exec" "${SH_FILE}"
assert_before 'verify_installer_sha256 "pi"' 'run_vendor_installer "pi"' "sh pi verify precedes exec" "${SH_FILE}"
assert_before 'verify_installer_sha256 "herdr"' 'run_cmd "herdr" sh "${installer}"' "sh herdr verify precedes exec" "${SH_FILE}"
assert_before 'verify_installer_sha256 "claude-code"' 'run_vendor_installer "claude-code"' "sh claude-code verify precedes exec/fallback" "${SH_FILE}"
assert_before 'verify_installer_sha256 "codex"' 'env CODEX_NON_INTERACTIVE=1' "sh codex verify precedes exec" "${SH_FILE}"
assert_before 'verify_installer_sha256 "antigravity"' 'run_cmd "antigravity" bash "${installer}"' "sh antigravity verify precedes exec" "${SH_FILE}"
assert_before 'verify_installer_sha256 "opencode"' '"--version" "${OPENCODE_VERSION}"' "sh opencode verify precedes exec" "${SH_FILE}"

# ------------------------------------------------------------ ps1 ordering
# Hash gate inside the helper precedes execution; pins reach the call sites.
must_contain "${PS1_FILE}" "Get-FileHash -LiteralPath \$tmp -Algorithm SHA256" "ps1 helper hashes the OutFile"
must_contain "${PS1_FILE}" "-Mode File" "ps1 helper has File mode (uv/pi child pwsh -File)"
must_contain "${PS1_FILE}" "-Mode Iex" "ps1 helper has Iex mode"
assert_before 'function Ensure-Uv' 'Install-PinnedRemoteScript -Phase "uv"' "ps1 uv pin call lives inside Ensure-Uv" "${PS1_FILE}"
# Each ps1 SEC-02 call site goes through the pinned helper (no leftover
# Invoke-RemoteScript / Invoke-RemoteScriptNoPrompt calls for SEC-02 phases).
for phase in uv bun pi herdr codex antigravity; do
    must_contain "${PS1_FILE}" "Install-PinnedRemoteScript -Phase \"${phase}\"" "ps1 ${phase} uses Install-PinnedRemoteScript"
done
must_not_contain_match "${PS1_FILE}" 'Invoke-RemoteScript(NoPrompt)? +-Url' "ps1 SEC-02 sites no longer use the unpinned helpers"

# ------------------------------------------------------- extracted fixture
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
    ' "${SH_FILE}"
}

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-sec02.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

log_file="${TEST_DIR}/events"
: >"${log_file}"
log_event() { printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >>"${log_file}"; }

eval "$(extract_function verify_installer_sha256)"
eval "$(extract_function verify_gentle_ai_installer)"

echo -n "sec02 fixture installer" > "${TEST_DIR}/installer.sh"
fixture_hash="$(sha256sum "${TEST_DIR}/installer.sh" | cut -d' ' -f1)"

# Good hash proceeds, per phase.
for phase in uv bun pi herdr claude-code codex antigravity opencode gentle-ai; do
    : >"${log_file}"
    verify_installer_sha256 "${phase}" "${TEST_DIR}/installer.sh" "${fixture_hash}" \
        || fail "generic helper '${phase}' rejects a matching checksum"
    if grep -Fq "installer_checksum_mismatch" "${log_file}"; then
        fail "generic helper '${phase}' logs a mismatch on a matching checksum"
    fi
done

# Bad hash fails closed, per phase, with the phase in the event details.
for phase in bun claude-code opencode; do
    : >"${log_file}"
    if verify_installer_sha256 "${phase}" "${TEST_DIR}/installer.sh" "${WRONG_SHA}"; then
        fail "generic helper '${phase}' accepts a mismatching checksum"
    fi
    grep -Fq "installer_checksum_mismatch" "${log_file}" \
        || fail "generic helper '${phase}' does not log installer_checksum_mismatch"
    if [[ "${phase}" != "gentle-ai" ]]; then
        # The phase is the log_event phase argument (field 2 in the stub).
        grep -Fq "|${phase}|installer_checksum_mismatch" "${log_file}" \
            || fail "generic helper '${phase}' mismatch not logged under its own phase"
    fi
done

# gentle-ai wrapper still verifies against GENTLE_AI_INSTALL_SHA256.
: >"${log_file}"
GENTLE_AI_INSTALL_SHA256="${fixture_hash}"
verify_gentle_ai_installer "${TEST_DIR}/installer.sh" \
    || fail "gentle-ai wrapper rejects a matching checksum"
: >"${log_file}"
GENTLE_AI_INSTALL_SHA256="${WRONG_SHA}"
if verify_gentle_ai_installer "${TEST_DIR}/installer.sh"; then
    fail "gentle-ai wrapper accepts a mismatching checksum"
fi
grep -Fq "|gentle-ai|installer_checksum_mismatch" "${log_file}" \
    || fail "gentle-ai wrapper mismatch not logged under gentle-ai phase"

# Missing hasher fails closed (PATH without sha256sum/shasum).
mkdir -p "${TEST_DIR}/empty-bin"
ln -s "$(command -v python3)" "${TEST_DIR}/empty-bin/python3"
: >"${log_file}"
if (
    PATH="${TEST_DIR}/empty-bin"
    verify_installer_sha256 "uv" "${TEST_DIR}/installer.sh" "${fixture_hash}"
) 2>/dev/null; then
    fail "generic helper accepts a matching checksum when no hasher exists (fail-open)"
fi

printf 'sec02 vendor pins OK\n'
