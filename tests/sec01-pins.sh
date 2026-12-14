#!/usr/bin/env bash
# SEC-01 (#206): every remote fetch/exec site is pinned and fails closed on mismatch.
# Static pin/parity checks plus extracted-function tests with fake git/hashers.
# No network: git and the SkillOpt python are stubs on a private PATH.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"

GENTLE_AI_REF_PIN="v5.3.0"
GENTLE_AI_SH_SHA256="1a9c34b0c2db536ee203186332ed0ef1b6c275411b53feee4818db0d9c054bf8"
GENTLE_AI_PS1_SHA256="06e71c130006feb2ec0e783b73d85f42837351f660828c5fb87833861520e289"
DOTENV_REF_PIN="v0.4.61"
DOTENV_COMMIT_PIN="5e2ad8dbe830887a15dbde7a95a5a44666cc3de5"
SKILLOPT_REF_PIN="b91a5f02c6206299747f93476f80461092aa5abc"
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

# ---------------------------------------------------------------- static pins

must_contain "${SH_FILE}" "GENTLE_AI_REF=\"\${GENTLE_AI_REF:-${GENTLE_AI_REF_PIN}}\"" "sh gentle-ai ref default"
must_contain "${SH_FILE}" "GENTLE_AI_INSTALL_SHA256=\"\${GENTLE_AI_INSTALL_SHA256:-${GENTLE_AI_SH_SHA256}}\"" "sh gentle-ai sha256 default"
must_contain "${SH_FILE}" "gentle-ai/\${GENTLE_AI_REF}/scripts/install.sh" "sh gentle-ai URL uses the ref"
must_not_contain_match "${SH_FILE}" "gentle-ai/main/scripts" "sh has no unpinned gentle-ai main URL"
must_contain "${SH_FILE}" "verify_gentle_ai_installer()" "sh factors verify_gentle_ai_installer"
must_contain "${SH_FILE}" "installer_checksum_mismatch" "sh gentle-ai checksum mismatch event"

must_contain "${SH_FILE}" "DOTENV_REF=\"\${DOTENV_REF:-${DOTENV_REF_PIN}}\"" "sh dotenv ref default"
must_contain "${SH_FILE}" "DOTENV_COMMIT=\"\${DOTENV_COMMIT:-${DOTENV_COMMIT_PIN}}\"" "sh dotenv commit default"
must_contain "${SH_FILE}" "git clone --no-checkout" "sh dotenv clones without checkout"
must_contain "${SH_FILE}" "repository_revision_mismatch" "sh pin mismatch event (dotenv/skillopt)"

must_contain "${SH_FILE}" "SKILLOPT_REF=\"\${SKILLOPT_REF:-${SKILLOPT_REF_PIN}}\"" "sh SkillOpt ref default is the full SHA"
must_contain "${PS1_FILE}" "\$SkillOptRef = if (\$env:SKILLOPT_REF) { \$env:SKILLOPT_REF } else { \"${SKILLOPT_REF_PIN}\" }" "ps1 SkillOpt ref default is the full SHA"
must_contain "${PS1_FILE}" "\$GentleAiRef = if (\$env:GENTLE_AI_REF) { \$env:GENTLE_AI_REF } else { \"${GENTLE_AI_REF_PIN}\" }" "ps1 gentle-ai ref default"
must_contain "${PS1_FILE}" "\$GentleAiInstallSha256 = if (\$env:GENTLE_AI_INSTALL_SHA256) { \$env:GENTLE_AI_INSTALL_SHA256 } else { \"${GENTLE_AI_PS1_SHA256}\" }" "ps1 gentle-ai sha256 default"
must_not_contain_match "${PS1_FILE}" "gentle-ai/main/scripts" "ps1 has no unpinned gentle-ai main URL"
must_contain "${PS1_FILE}" "Install-GentleAiPinned" "ps1 factors Install-GentleAiPinned"
must_contain "${PS1_FILE}" "Get-FileHash" "ps1 hashes the downloaded installer file"
must_contain "${PS1_FILE}" "SkillOpt checkout does not match the pin" "ps1 SkillOpt pin verification"

# Cross-file parity for the shared values (version-parity.sh style extraction).
sh_skillopt_ref="$(sed -n 's/^SKILLOPT_REF="\${SKILLOPT_REF:-\([^"]*\)}"/\1/p' "${SH_FILE}")"
ps1_skillopt_ref="$(sed -n 's/^\$SkillOptRef = if (\$env:SKILLOPT_REF) { \$env:SKILLOPT_REF } else { "\([^"]*\)" }/\1/p' "${PS1_FILE}")"
[[ "${sh_skillopt_ref}" == "${SKILLOPT_REF_PIN}" && "${ps1_skillopt_ref}" == "${sh_skillopt_ref}" ]] \
    || fail "SkillOpt ref parity: sh='${sh_skillopt_ref}' ps1='${ps1_skillopt_ref}' expected='${SKILLOPT_REF_PIN}'"

sh_gentle_ref="$(sed -n 's/^GENTLE_AI_REF="\${GENTLE_AI_REF:-\([^"]*\)}"/\1/p' "${SH_FILE}")"
ps1_gentle_ref="$(sed -n 's/^\$GentleAiRef = if (\$env:GENTLE_AI_REF) { \$env:GENTLE_AI_REF } else { "\([^"]*\)" }/\1/p' "${PS1_FILE}")"
[[ "${sh_gentle_ref}" == "${GENTLE_AI_REF_PIN}" && "${ps1_gentle_ref}" == "${sh_gentle_ref}" ]] \
    || fail "gentle-ai ref parity: sh='${sh_gentle_ref}' ps1='${ps1_gentle_ref}' expected='${GENTLE_AI_REF_PIN}'"

# The pinned gentle-ai download+verify must run before the installer is executed.
installer_line="$(grep -n 'run_cmd "gentle-ai" bash "${installer}"' "${SH_FILE}" | head -1 | cut -d: -f1)"
verify_line="$(grep -n 'verify_gentle_ai_installer' "${SH_FILE}" | grep -v '()' | head -1 | cut -d: -f1)"
[[ -n "${installer_line}" && -n "${verify_line}" && "${verify_line}" -lt "${installer_line}" ]] \
    || fail "sh gentle-ai verify (line ${verify_line:-none}) must precede bash installer (line ${installer_line:-none})"

# ------------------------------------------------------- extracted functions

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

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-sec01.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

log_file="${TEST_DIR}/events"
run_file="${TEST_DIR}/runs"
: >"${log_file}"
: >"${run_file}"

section() { :; }
log_event() { printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >>"${log_file}"; }
# Mirrors the real run_cmd dry-run contract for the one caller that branches on it
# (mod_dotenv returns before any effect under DRY_RUN=1).
dry_run_note() { printf 'NOTE|%s|%s\n' "$1" "$2" >>"${run_file}"; }
run_cmd() {
    local phase="$1"; shift
    printf 'RUN|%s|%s\n' "${phase}" "$*" >>"${run_file}"
    if (( DRY_RUN == 1 )); then
        return 0
    fi
    # Fake executables do the real work: a clone creates the checkout dir, a
    # checkout detaches, and the pip install stub records that it ran.
    if [[ "$1" == "git" && "$2" == "clone" ]]; then
        local last="${!#}"
        mkdir -p "${last}/.git"
        printf 'fake setup_env\n' > "${last}/setup_env.sh"
        chmod +x "${last}/setup_env.sh"
    fi
    if [[ "$1" == "git" && "$2" == "init" ]]; then
        local last="${!#}"
        mkdir -p "${last}/.git"
        : > "${last}/pyproject.toml"
    fi
    return 0
}
capture_cmd() {
    local var_name="$1"; shift 2
    local out
    out="$("$@" 2>/dev/null)" || return 1
    printf -v "${var_name}" '%s' "${out}"
}
require_command() {
    command -v "$1" >/dev/null 2>&1
}
grep_probe() {
    local _phase="$1" out_file="$2"; shift 2
    grep "$@" >"${out_file}" 2>/dev/null
}

# Fake git: rev-parse HEAD answers ${FAKE_GIT_HEAD}; rev-parse --verify <ref>
# answers ${FAKE_GIT_EXPECTED} (default: the same), so a test can make the
# checkout disagree with the resolved pin.
mkdir -p "${TEST_DIR}/bin"
cat > "${TEST_DIR}/bin/git" <<'FAKEGIT'
#!/usr/bin/env bash
printf 'GIT|%s\n' "$*" >> "${FAKE_GIT_LOG:?}"
args=("$@")
prev=""
for arg in "${args[@]}"; do
    if [[ "${prev}" == "--verify" ]]; then
        printf '%s\n' "${FAKE_GIT_EXPECTED:-${FAKE_GIT_HEAD:?}}"
        exit 0
    fi
    if [[ "${arg}" == "HEAD" && "${prev}" == "rev-parse" ]]; then
        printf '%s\n' "${FAKE_GIT_HEAD:?}"
        exit 0
    fi
    if [[ "${arg}" == "FETCH_HEAD" && "${prev}" == "rev-parse" ]]; then
        printf '%s\n' "${FAKE_GIT_EXPECTED:-${FAKE_GIT_HEAD:?}}"
        exit 0
    fi
    if [[ "${arg}" == "status" && "${prev}" == "--porcelain" ]]; then
        printf '%s' "${FAKE_GIT_STATUS:-}"
        exit 0
    fi
    if [[ "${arg}" == "--porcelain" && "${prev}" == "status" ]]; then
        printf '%s' "${FAKE_GIT_STATUS:-}"
        exit 0
    fi
    prev="${arg}"
done
exit 0
FAKEGIT
chmod +x "${TEST_DIR}/bin/git"
export FAKE_GIT_LOG="${TEST_DIR}/git.log"

# python3 must resolve so mod_skillopt_sleep's require passes; the venv python
# is a stub script that records pip invocations.
ln -s "$(command -v python3)" "${TEST_DIR}/bin/python3"
export PIP_LOG="${TEST_DIR}/pip.log"

eval "$(extract_function verify_installer_sha256)"
eval "$(extract_function verify_gentle_ai_installer)"  # SEC-02: wrapper delegates to the generic helper, extract it too
eval "$(extract_function mod_skillopt_sleep)"
eval "$(extract_function mod_dotenv)"
eval "$(extract_function reconcile_dotenv_settings)"

# --- gentle-ai installer checksum helper (fixture file) ---------------------
# shellcheck disable=SC2034 # consumed by the extracted helper via its globals
GENTLE_AI_INSTALL_SHA256="${GENTLE_AI_SH_SHA256}"
echo -n "gentle-ai fixture installer" > "${TEST_DIR}/installer.sh"
fixture_hash="$(sha256sum "${TEST_DIR}/installer.sh" | cut -d' ' -f1)"

# shellcheck disable=SC2034 # consumed by the extracted helper
GENTLE_AI_INSTALL_SHA256="${fixture_hash}"
: >"${log_file}"
verify_gentle_ai_installer "${TEST_DIR}/installer.sh" \
    || fail "gentle-ai helper rejects a matching checksum"
if grep -Fq "installer_checksum_mismatch" "${log_file}"; then
    fail "gentle-ai helper logs a mismatch on a matching checksum"
fi

# shellcheck disable=SC2034 # consumed by the extracted helper
GENTLE_AI_INSTALL_SHA256="${WRONG_SHA}"
: >"${log_file}"
if verify_gentle_ai_installer "${TEST_DIR}/installer.sh"; then
    fail "gentle-ai helper accepts a mismatching checksum"
fi
grep -Fq "installer_checksum_mismatch" "${log_file}" \
    || fail "gentle-ai helper does not log installer_checksum_mismatch"

# Missing hasher fails closed. Both hashers are hidden and the helper is run in
# a subshell whose PATH has no sha256sum/shasum; an empty hash is not a match.
: >"${log_file}"
mkdir -p "${TEST_DIR}/empty-bin"
ln -s "$(command -v python3)" "${TEST_DIR}/empty-bin/python3"
if (
    PATH="${TEST_DIR}/empty-bin"
    # shellcheck disable=SC2034 # consumed by the extracted helper
    GENTLE_AI_INSTALL_SHA256="${fixture_hash}"
    verify_gentle_ai_installer "${TEST_DIR}/installer.sh"
) 2>/dev/null; then
    fail "gentle-ai helper accepts a matching checksum when no hasher exists (fail-open)"
fi

# --- SkillOpt: mismatch fails closed before pip; match proceeds -------------
setup_skillopt_fixture() {
    local home="$1"
    rm -rf "${home}"
    mkdir -p "${home}/src/.git" "${home}/venv/bin"
    : > "${home}/src/pyproject.toml"
    cat > "${home}/venv/bin/python" <<'FAKEPY'
#!/usr/bin/env bash
printf 'PIP|%s\n' "$*" >> "${PIP_LOG:?}"
exit 0
FAKEPY
    chmod +x "${home}/venv/bin/python"
}

skillopt_home="${TEST_DIR}/skillopt-home"
setup_skillopt_fixture "${skillopt_home}"
: >"${log_file}"; : >"${run_file}"; : >"${PIP_LOG}"; : >"${FAKE_GIT_LOG}"
(
    PATH="${TEST_DIR}/bin:${PATH}"
    export PATH
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DRY_RUN=0
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_HOME="${skillopt_home}"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_VENV="${skillopt_home}/venv"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_REF="${SKILLOPT_REF_PIN}"
    FAKE_GIT_HEAD="${WRONG_SHA}" FAKE_GIT_EXPECTED="${SKILLOPT_REF_PIN}" mod_skillopt_sleep
) >/dev/null 2>&1 && fail "SkillOpt mismatch returns 0"
grep -Fq "repository_revision_mismatch" "${log_file}" \
    || fail "SkillOpt mismatch does not log repository_revision_mismatch"
# run_cmd is stubbed (it records, never execs), so a pip invocation appears in
# the run log, never in PIP_LOG; checking PIP_LOG would be vacuous.
if grep -Fq "pip install" "${run_file}"; then
    fail "SkillOpt mismatch still reached pip install"
fi

: >"${log_file}"; : >"${run_file}"; : >"${PIP_LOG}"; : >"${FAKE_GIT_LOG}"
(
    PATH="${TEST_DIR}/bin:${PATH}"
    export PATH
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DRY_RUN=0
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_HOME="${skillopt_home}"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_VENV="${skillopt_home}/venv"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_REF="${SKILLOPT_REF_PIN}"
    FAKE_GIT_HEAD="${SKILLOPT_REF_PIN}" FAKE_GIT_EXPECTED="${SKILLOPT_REF_PIN}" mod_skillopt_sleep
) >/dev/null 2>&1 || fail "SkillOpt match returns non-zero"
grep -Fq "pip install" "${run_file}" \
    || fail "SkillOpt match never reached pip install (vacuous control)"

# --- SkillOpt: fresh init+fetch path (no --branch <SHA>) ---------------------
skillopt_fresh="${TEST_DIR}/skillopt-fresh"
rm -rf "${skillopt_fresh}"
mkdir -p "${skillopt_fresh}/venv/bin"
cat > "${skillopt_fresh}/venv/bin/python" <<'FAKEPY'
#!/usr/bin/env bash
printf 'PIP|%s\n' "$*" >> "${PIP_LOG:?}"
exit 0
FAKEPY
chmod +x "${skillopt_fresh}/venv/bin/python"
: >"${log_file}"; : >"${run_file}"; : >"${PIP_LOG}"; : >"${FAKE_GIT_LOG}"
(
    PATH="${TEST_DIR}/bin:${PATH}"
    export PATH
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DRY_RUN=0
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_HOME="${skillopt_fresh}"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_VENV="${skillopt_fresh}/venv"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_REPO="https://example.invalid/SkillOpt.git"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_REF="${SKILLOPT_REF_PIN}"
    FAKE_GIT_HEAD="${SKILLOPT_REF_PIN}" FAKE_GIT_EXPECTED="${SKILLOPT_REF_PIN}" mod_skillopt_sleep
) >/dev/null 2>&1 || fail "SkillOpt fresh init+fetch returns non-zero"
grep -Fq "git init" "${run_file}" \
    || fail "SkillOpt fresh path never runs git init"
grep -Fq "fetch --depth 1 https://example.invalid/SkillOpt.git ${SKILLOPT_REF_PIN}" "${run_file}" \
    || fail "SkillOpt fresh path never fetches the pinned SHA"
if grep -Fq -- "--branch" "${run_file}"; then
    fail "SkillOpt fresh path still uses git clone --branch (invalid for a SHA pin)"
fi
grep -Fq "pip install" "${run_file}" \
    || fail "SkillOpt fresh match never reached pip install"

# --- SkillOpt: right HEAD but dirty tree fails closed before pip ------------
: >"${log_file}"; : >"${run_file}"; : >"${PIP_LOG}"; : >"${FAKE_GIT_LOG}"
(
    PATH="${TEST_DIR}/bin:${PATH}"
    export PATH
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DRY_RUN=0
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_HOME="${skillopt_home}"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_VENV="${skillopt_home}/venv"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    SKILLOPT_REF="${SKILLOPT_REF_PIN}"
    FAKE_GIT_HEAD="${SKILLOPT_REF_PIN}" FAKE_GIT_EXPECTED="${SKILLOPT_REF_PIN}" FAKE_GIT_STATUS=' M pyproject.toml' mod_skillopt_sleep
) >/dev/null 2>&1 && fail "SkillOpt dirty-tree returns 0"
grep -Fq "repository_tree_dirty" "${log_file}" \
    || fail "SkillOpt dirty tree does not log repository_tree_dirty"
if grep -Fq "pip install" "${run_file}"; then
    fail "SkillOpt dirty tree still reached pip install"
fi

must_contain "${PS1_FILE}" "status --porcelain" "ps1 SkillOpt clean-tree check"
must_contain "${SH_FILE}" "repository_tree_dirty" "sh clean-tree events"

# --- dotenv: fresh clone pins, existing checkout preserved-and-verified -----
export TMP_DIR="${TEST_DIR}"
export HUMAN_LOG="${TEST_DIR}/human.log"
: >"${HUMAN_LOG}"

dotenv_case() {
    # $1 = label, $2 = head, $3 = expect (exec|blocked), $4 = preexisting (0|1)
    local label="$1" head="$2" expect="$3" preexisting="$4"
    local dir="${TEST_DIR}/dotenv-${label}"
    rm -rf "${dir}"
    if [[ "${preexisting}" == "1" ]]; then
        mkdir -p "${dir}/.git"
        printf 'fake setup_env\n' > "${dir}/setup_env.sh"
        chmod +x "${dir}/setup_env.sh"
    fi
    : >"${log_file}"; : >"${run_file}"; : >"${FAKE_GIT_LOG}"
    local rc=0
    (
        PATH="${TEST_DIR}/bin:${PATH}"
        export PATH
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        OS_FAMILY=linux
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        PM=apt-get
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        DISTRO_ID=debian
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        DRY_RUN=0
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        DOTENV_DIR="${dir}"
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        DOTENV_REPO="https://example.invalid/dotenv.git"
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        DOTENV_COMMIT="${DOTENV_COMMIT_PIN}"
        # shellcheck disable=SC2034 # globals consumed by the extracted module
        DOTENV_REF="${DOTENV_REF_PIN}"
        FAKE_GIT_HEAD="${head}" mod_dotenv
    ) >/dev/null 2>&1 || rc=$?
    if [[ "${expect}" == "blocked" ]]; then
        [[ "${rc}" -ne 0 ]] || fail "dotenv ${label}: mismatch returned 0"
        grep -Fq "repository_revision_mismatch" "${log_file}" \
            || fail "dotenv ${label}: mismatch not logged"
        if grep -Fq "setup_env.sh" "${run_file}"; then
            fail "dotenv ${label}: setup_env.sh ran on a mismatched checkout"
        fi
    else
        [[ "${rc}" -eq 0 ]] || fail "dotenv ${label}: matching checkout returned non-zero"
        grep -Fq "setup_env.sh" "${run_file}" \
            || fail "dotenv ${label}: setup_env.sh never ran on a matching checkout"
    fi
}

dotenv_case fresh-match "${DOTENV_COMMIT_PIN}" exec 0
grep -Fq "clone --no-checkout" "${run_file}" \
    || fail "dotenv fresh clone does not use --no-checkout"
grep -Fq "checkout" "${run_file}" \
    || fail "dotenv fresh clone never detaches at the pin"

dotenv_case existing-mismatch "${WRONG_SHA}" blocked 1
grep -Fq "repository_exists" "${log_file}" \
    || fail "dotenv existing checkout is not preserved (no repository_exists log)"

dotenv_case existing-match "${DOTENV_COMMIT_PIN}" exec 1

# Dry-run note names the pinned ref.
: >"${run_file}"
(
    PATH="${TEST_DIR}/bin:${PATH}"
    export PATH
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    OS_FAMILY=linux
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    PM=apt-get
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DISTRO_ID=debian
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DRY_RUN=1
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DOTENV_DIR="${TEST_DIR}/dotenv-dryrun"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DOTENV_REPO="https://example.invalid/dotenv.git"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DOTENV_COMMIT="${DOTENV_COMMIT_PIN}"
    # shellcheck disable=SC2034 # globals consumed by the extracted module
    DOTENV_REF="${DOTENV_REF_PIN}"
    mod_dotenv
) >/dev/null 2>&1 || fail "dotenv dry-run returns non-zero"
grep -Fq "git clone https://example.invalid/dotenv.git#${DOTENV_REF_PIN}" "${run_file}" \
    || fail "dotenv dry-run note does not name the pinned ref"

printf 'PASS: sec01-pins passed static pin/parity and fake-git mismatch/match checks\n'
