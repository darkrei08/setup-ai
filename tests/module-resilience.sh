#!/usr/bin/env bash
# Wiring checks for module resilience: one failed module must not skip the
# rest of the plan, a conflicting pre-existing skill is preserved with a WARN
# (not a module-fatal throw), and opencode's already-present shortcut requires
# an executable version probe. Static by design, like pi-startup-check.sh:
# the behavior needs a provisioned machine, the wiring must hold everywhere.
set -uo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0
check() {
    local label="$1"; shift
    if "$@"; then
        printf 'PASS: %s\n' "${label}"
    else
        printf 'FAIL: %s\n' "${label}"
        FAILURES=$((FAILURES + 1))
    fi
}

has() { grep -Fq -- "$1" "$2"; }
has_not() { ! grep -Fq -- "$1" "$2"; }

check "Bash runs real modules in a subshell and records failures" \
    bash -c "grep -Fq 'MODULES_FAILED=\"\${MODULES_FAILED} \${name}\"' '${ROOT}/setup-ai.sh'"
check "Bash exits non-zero with the failed list after the loop" \
    has 'completed_with_failures' "${ROOT}/setup-ai.sh"
check "Bash summary counts every failed module, not just the current one" \
    bash -c "grep -Fq 'module_failed()' '${ROOT}/setup-ai.sh' && grep -Fq 'elif module_failed' '${ROOT}/setup-ai.sh'"
check "Bash refreshes installer bin dirs (incl. nvm) around the module loop" \
    bash -c "grep -Fq 'refresh_installer_path()' '${ROOT}/setup-ai.sh' && grep -Fq '.nvm/versions/node/' '${ROOT}/setup-ai.sh' && grep -Fq 'refresh_installer_path' '${ROOT}/setup-ai.sh'"
check "Bash opencode already-present requires a version probe" \
    has 'capture_cmd oc_probe "opencode" --optional opencode --version' "${ROOT}/setup-ai.sh"
check "Bash re-imports module state (counters, post-install actions) after the subshell" \
    bash -c "grep -Fq 'declare -p STEP_INSTALLED' '${ROOT}/setup-ai.sh' && grep -Fq 'POST_INSTALL_ACTIONS' '${ROOT}/setup-ai.sh' && grep -Fq 'declare -g' '${ROOT}/setup-ai.sh'"
check "Bash extras preserves conflicting skills with WARN, not ERROR" \
    bash -c "grep -Fq 'skill_conflict_preserved' '${ROOT}/setup-ai.sh' && grep -Fq 'skill_link_conflict_preserved' '${ROOT}/setup-ai.sh' && ! grep -Fq '\"skill_conflict\"' '${ROOT}/setup-ai.sh'"
check "PowerShell continues after module failure (no break)" \
    bash -c "grep -A3 'module_failed' '${ROOT}/setup-ai.ps1' | grep -Fq 'continuing with the remaining modules' && ! grep -A3 'Module \$m failed' '${ROOT}/setup-ai.ps1' | grep -Fq 'break'"
check "PowerShell opencode already-present requires a version probe" \
    has '$opencodePresent = [bool](Invoke-Step -Phase "opencode" -Optional -Verify -Action { opencode --version })' "${ROOT}/setup-ai.ps1"
check "PowerShell extras preserves conflicting skills with WARN, not throw" \
    bash -c "grep -Fq 'skill_conflict_preserved' '${ROOT}/setup-ai.ps1' && grep -Fq 'skill_link_conflict_preserved' '${ROOT}/setup-ai.ps1' && ! grep -Fq 'throw \"Preserving existing conflicting skill' '${ROOT}/setup-ai.ps1'"
check "Preserved canonical conflicts skip linking on both scripts" \
    bash -c "grep -Fq 'skill_link_skipped' '${ROOT}/setup-ai.sh' && grep -Fq 'return 2' '${ROOT}/setup-ai.sh' && grep -Fq 'skill_link_skipped' '${ROOT}/setup-ai.ps1' && grep -Fq 'ExtrasSkillPreserved' '${ROOT}/setup-ai.ps1'"
check "Bash syntax is valid" bash -n "${ROOT}/setup-ai.sh"
if command -v pwsh >/dev/null 2>&1; then
    check "PowerShell parses" \
        bash -c "SETUP_AI_PS1='${ROOT}/setup-ai.ps1' pwsh -NoProfile -Command '\$null=[ScriptBlock]::Create((Get-Content -Raw \$env:SETUP_AI_PS1))'"
fi

if (( FAILURES > 0 )); then
    printf '%s acceptance check(s) failed\n' "${FAILURES}" >&2
    exit 1
fi
printf 'All module resilience checks passed\n'
