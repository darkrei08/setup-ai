#!/usr/bin/env bash
# Skills batching regression (#281): mod_skills/mod_ee must issue ONE skills-CLI
# invocation per source with repeated --agent flags (upstream supported form),
# not one invocation per agent. Extraction harness mirrors the other suites:
# production functions are sourced verbatim, run_cmd records its argv.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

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

extract_function mod_ee > "${TEST_DIR}/fns.sh"
extract_function mod_skills >> "${TEST_DIR}/fns.sh"
[[ -s "${TEST_DIR}/fns.sh" ]] || fail "could not extract mod_ee/mod_skills"

CALLS="${TEST_DIR}/calls.log"
: > "${CALLS}"
section() { :; }
require_command() { :; }
log_event() { :; }
agent_config_dir() { printf '%s\n' "${TEST_DIR}/agent-config"; }
verify_skill_for_agents() { printf 'verify:%s:%s\n' "$2" "$*" >> "${CALLS}.verify"; }
run_cmd() {
    local phase="$1"; shift
    printf '%s|%s\n' "${phase}" "$*" >> "${CALLS}"
}
mkdir -p "${TEST_DIR}/agent-config"
export HOME="${TEST_DIR}/home"
mkdir -p "${HOME}"

SKILLS_CLI_SPEC="skills"
ENGINEERING_EXCELLENCE_SLUG="darkrei08/Engineering-Excellence"
ENGINEERING_EXCELLENCE_SKILL="engineering-excellence"
SKILL_AGENT_NAMES=(pi claude-code codex)
SKILL_REGISTRY=(
    "herdr|skills|herdrdev/herdr|herdr|*"
    "mattpocock|skills|mattpocock/skills|triage,grill-me|*"
    "taste|extras|Leonxlnx/taste-skill|design-taste-frontend|pi"
)
UPSTREAM_SKILL_NAMES=(herdr triage grill-me)

source "${TEST_DIR}/fns.sh"

mod_ee || fail "mod_ee failed"
mod_skills || fail "mod_skills failed"

ee_calls="$(grep -c '^engineering-excellence|' "${CALLS}")"
skills_calls="$(grep -c '^skills|' "${CALLS}")"
[[ "${ee_calls}" == "1" ]] || fail "mod_ee issued ${ee_calls} invocations, expected 1 batched call"
[[ "${skills_calls}" == "2" ]] || fail "mod_skills issued ${skills_calls} invocations for 2 sources, expected 2 batched calls"

ee_agents="$(grep '^engineering-excellence|' "${CALLS}" | grep -o -- '--agent' | wc -l | tr -d ' ')"
[[ "${ee_agents}" == "3" ]] || fail "mod_ee passed ${ee_agents} --agent flags, expected 3"
for a in pi claude-code codex; do
    grep '^engineering-excellence|' "${CALLS}" | grep -q -- "--agent ${a}" || fail "mod_ee missing --agent ${a}"
    grep '^skills|.*herdrdev/herdr' "${CALLS}" | grep -q -- "--agent ${a}" || fail "mod_skills herdr entry missing --agent ${a}"
done
grep '^skills|.*mattpocock/skills' "${CALLS}" | grep -q -- '--skill triage grill-me' \
    || fail "mod_skills did not pass both skills in one --skill list"
grep -q 'verify:engineering-excellence' "${CALLS}.verify" || fail "mod_ee verification was skipped"
grep -q 'verify:triage' "${CALLS}.verify" || fail "mod_skills verification was skipped"

printf 'PASS: skills batching issues one invocation per source with repeated --agent flags\n'
