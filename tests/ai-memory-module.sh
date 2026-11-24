#!/usr/bin/env bash
# The ai-memory module owns the pinned aimem CLI, the project-memory skill and the
# per-project boundary: installing the toolchain must never scaffold or bootstrap a
# repository, so no `aimem init`/`aimem bootstrap` may ever be executed here.
# A pre-provisioned AIMEM_PREFIX takes the reuse path, so no network is needed.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-ai-memory.XXXXXXXX")"
trap 'rm -rf -- "${TMP}"' EXIT

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

mkdir -p "${TMP}/bin" "${TMP}/home" "${TMP}/prefix/bin" "${TMP}/prefix/share/ai-memory-kit/templates"

# Fake aimem: reports the pinned version and records every argument list.
cat > "${TMP}/prefix/bin/aimem" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_AIMEM_LOG}"
[[ "${1:-}" == "version" ]] && printf 'aimem 0.1.0\n'
exit 0
FAKE
chmod +x "${TMP}/prefix/bin/aimem"

# Fake npx: records argv and installs every requested skill at the shared root.
cat > "${TMP}/bin/npx" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_NPX_LOG}"
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    if [[ "${args[i]}" == "--skill" ]]; then
        for ((j = i + 1; j < ${#args[@]}; j++)); do
            [[ "${args[j]}" == --* ]] && break
            mkdir -p "${HOME}/.agents/skills/${args[j]}"
            printf 'fake\n' > "${HOME}/.agents/skills/${args[j]}/SKILL.md"
        done
    fi
done
FAKE
printf '#!/usr/bin/env bash\nexec "$@"\n' > "${TMP}/bin/sudo"
# The installer preflight only checks for curl and git; record any real use so a
# reuse-path run proves it fetched and cloned nothing.
for tool in curl git; do
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "${FAKE_TOOL_LOG}"\nexit 1\n' > "${TMP}/bin/${tool}"
done
chmod +x "${TMP}/bin/npx" "${TMP}/bin/sudo" "${TMP}/bin/curl" "${TMP}/bin/git"

run_setup() {
    HOME="${TMP}/home" AIMEM_PREFIX="${TMP}/prefix" \
        FAKE_AIMEM_LOG="${TMP}/aimem.log" FAKE_NPX_LOG="${TMP}/npx.log" FAKE_TOOL_LOG="${TMP}/tool.log" \
        PATH="${TMP}/bin:${PATH}" bash "${ROOT}/setup-ai.sh" "$@" >"${TMP}/out.txt" 2>&1 \
        || { cat "${TMP}/out.txt" >&2; fail "setup-ai.sh $* exited non-zero"; }
}

expected_npx="--yes skills@latest add darkrei08/ai-memory-kit --skill project-memory --global --agent pi --copy --yes"

# Dry run: plans the CLI and the skill, runs neither, writes nothing.
run_setup --dry-run --only ai-memory --yes
[[ ! -s "${TMP}/npx.log" ]] || fail "dry-run executed npx"
[[ ! -s "${TMP}/aimem.log" ]] || fail "dry-run executed aimem"
[[ -z "$(ls -A "${TMP}/home")" ]] || fail "dry-run wrote into HOME"
grep -F -- 'ai-memory-kit v0.1.0' "${TMP}/out.txt" >/dev/null || fail "dry-run did not plan the pinned CLI"
grep -F -- 'project-memory' "${TMP}/out.txt" >/dev/null || fail "dry-run did not plan the project-memory skill"
grep -F -- 'aimem init' "${TMP}/out.txt" >/dev/null || fail "dry-run did not state the per-project boundary"

# Reuse path: CLI already at its exact path, so only the skill is installed.
: > "${TMP}/npx.log"
: > "${TMP}/aimem.log"
run_setup --only ai-memory --yes
[[ "$(cat "${TMP}/npx.log")" == "${expected_npx}" ]] || { cat "${TMP}/npx.log" >&2; fail "unexpected skill argv"; }
[[ "$(cat "${TMP}/aimem.log")" == "version" ]] || { cat "${TMP}/aimem.log" >&2; fail "the module executed aimem beyond its version probe"; }
[[ -f "${TMP}/home/.agents/skills/project-memory/SKILL.md" ]] || fail "project-memory skill missing at the shared root"
grep -F -- 'skill_verified' "${TMP}/out.txt" >/dev/null || fail "the module did not report the skill verification"
[[ ! -s "${TMP}/tool.log" ]] || { cat "${TMP}/tool.log" >&2; fail "the reuse path fetched or cloned something"; }

# Idempotent: a second run repeats the same single skill install and succeeds.
: > "${TMP}/npx.log"
run_setup --only ai-memory --yes
[[ "$(cat "${TMP}/npx.log")" == "${expected_npx}" ]] || fail "re-run changed the skill argv"

# Windows: the registry accepts the module and a dry run writes nothing.
if command -v pwsh >/dev/null 2>&1; then
    rm -rf "${TMP}/home" && mkdir -p "${TMP}/home"
    HOME="${TMP}/home" pwsh -NoProfile -File "${ROOT}/setup-ai.ps1" -DryRun -Only ai-memory >"${TMP}/pwsh.txt" 2>&1 \
        || { cat "${TMP}/pwsh.txt" >&2; fail "setup-ai.ps1 -DryRun -Only ai-memory exited non-zero"; }
    grep -F -- 'ai-memory' "${TMP}/pwsh.txt" >/dev/null || fail "PowerShell dry run did not plan ai-memory"
    # pwsh writes only its own profile cache here, so assert on setup-ai's own paths.
    [[ ! -e "${TMP}/home/.local/bin/aimem" && ! -e "${TMP}/home/.local/share/ai-memory-kit" ]] \
        || fail "PowerShell dry run installed ai-memory-kit"
fi

printf 'PASS: ai-memory module installs the CLI and the skill, and never scaffolds a repository\n'
