#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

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

eval "$(extract_function mod_dotenv)"

# setup-ai owns shared skills in mod_skills; dotenv must never invoke its
# independent manifest, including when --only dotenv is selected.
grep -Fq 'run_cmd "dotenv" env SETUP_AI_SKIP_SKILLS=1 bash "${DOTENV_DIR}/setup_env.sh"' "${ROOT}/setup-ai.sh" \
    || { printf 'FAIL: dotenv does not disable upstream shared-skill installation\n' >&2; exit 1; }

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-dotenv-platform.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

log_file="${TEST_DIR}/events"
dry_run_file="${TEST_DIR}/dry-run"
section() { :; }
log_event() { printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >>"${log_file}"; }
dry_run_note() { printf '%s|%s\n' "$1" "$2" >>"${dry_run_file}"; }

for distro_pm in fedora:dnf rhel:dnf opensuse-leap:zypper; do
    IFS=: read -r distro pm <<<"${distro_pm}"
    : >"${log_file}"
    : >"${dry_run_file}"
    # shellcheck disable=SC2034 # Globals are consumed by the extracted production function.
    OS_FAMILY=linux PM="${pm}" DISTRO_ID="${distro}" DRY_RUN=0
    # shellcheck disable=SC2034 # Globals are consumed by the extracted production function.
    DOTENV_DIR="${TEST_DIR}/${distro}"
    mod_dotenv || { printf 'FAIL: %s dotenv boundary returned non-zero\n' "${distro}" >&2; exit 1; }
    grep -Fqx "WARN|dotenv|skipped_unsupported_distribution|dotenv/setup_env.sh supports Debian/Ubuntu and Arch only; skipped on ${distro} (${pm})" "${log_file}" \
        || { printf 'FAIL: %s boundary warning missing\n' "${distro}" >&2; exit 1; }
    [[ ! -s "${dry_run_file}" ]] \
        || { printf 'FAIL: %s boundary reached the upstream dotenv path\n' "${distro}" >&2; exit 1; }
    [[ ! -e "${DOTENV_DIR}" ]] \
        || { printf 'FAIL: %s boundary touched the dotenv checkout\n' "${distro}" >&2; exit 1; }
done

for distro_pm in debian:apt-get ubuntu:apt-get arch:pacman; do
    IFS=: read -r distro pm <<<"${distro_pm}"
    : >"${log_file}"
    : >"${dry_run_file}"
    # shellcheck disable=SC2034 # Globals are consumed by the extracted production function.
    OS_FAMILY=linux PM="${pm}" DISTRO_ID="${distro}" DRY_RUN=1
    # shellcheck disable=SC2034 # Globals are consumed by the extracted production function.
    DOTENV_DIR="${TEST_DIR}/${distro}"
    # shellcheck disable=SC2034 # Global is consumed by the extracted production function.
    DOTENV_REPO=https://example.invalid/dotenv.git
    # shellcheck disable=SC2034 # Global is consumed by the extracted production function.
    DOTENV_REF=v0.4.61
    mod_dotenv || { printf 'FAIL: %s supported dotenv path returned non-zero\n' "${distro}" >&2; exit 1; }
    [[ ! -s "${log_file}" ]] \
        || { printf 'FAIL: %s supported dotenv path logged a warning\n' "${distro}" >&2; exit 1; }
    grep -Fq "git clone https://example.invalid/dotenv.git#${DOTENV_REF} ${DOTENV_DIR}" "${dry_run_file}" \
        || { printf 'FAIL: %s supported dotenv path was skipped\n' "${distro}" >&2; exit 1; }
done

printf 'PASS: dotenv-platform-boundary passed supported and unsupported package-manager checks\n'
