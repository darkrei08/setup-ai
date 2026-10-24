# setup-ai directives audit
- Status: implementation
- Scope: source-backed documentation and configuration guidance only
- Branch: `audit/setup-ai-directives`

## Specs
1. "audit and, only when a current source-level gap is proven, implement the smallest safe updates to Pi Agent/Gentle AI Custom setup directives and software-update/configuration guidance."
2. "Research current official software/config guidance where needed; distinguish recommendations from verified local availability."
3. "Allowed edit surfaces: setup-ai.sh, setup-ai.ps1, bin/setup-ai.mjs, docs/modules.md, docs/pi-workflows-guide.md, docs/opencode-go.md, README.md, AGENTS.md, and directly affected tests/docs only."
4. "If editing, create/update a local ODD task note before source writes, run focused tests plus shell/Node/PowerShell syntax checks available, inspect the diff, and commit only through normal hooks if the unit is coherent."
5. "Do not edit installed software or live ~/.pi/.agents state; do not push, open PRs, or change provider credentials."

## Tasks
- T1 S1-S5 audit source/docs parity and official guidance; route: inline; commit: pending
- T2 S1-S5 correct only proven Pi path, npm policy, and OpenCode Go documentation gaps; route: inline; commit: pending
- T3 S2-S4 run focused, syntax, and diff checks plus SkillOpt evidence; route: inline; commit: pending

## Log
- L1: You are the setup-ai security/directives worker. Read the repository AGENTS.md and all relevant docs before acting. Scope: audit and, only when a current source-level gap is proven, implement the smallest safe updates to Pi Agent/Gentle AI Custom setup directives and software-update/configuration guidance. Use the learning-opportunities skill as a design/audit lens; do not start an interactive learner exercise. Use SkillOpt-Sleep only through its explicit safe path: run status and mock dry-run if available, target an explicitly selected skill, keep auto-adopt off, never expose credentials/transcripts, and report baseline/candidate/gate evidence. Inspect setup-ai.sh, setup-ai.ps1, bin/setup-ai.mjs, module docs, tests, and package/update policy. Research current official software/config guidance where needed; distinguish recommendations from verified local availability. Allowed edit surfaces: setup-ai.sh, setup-ai.ps1, bin/setup-ai.mjs, docs/modules.md, docs/pi-workflows-guide.md, docs/opencode-go.md, README.md, AGENTS.md, and directly affected tests/docs only. Do not edit installed software or live ~/.pi/.agents state; do not push, open PRs, or change provider credentials. If editing, create/update a local ODD task note before source writes, run focused tests plus shell/Node/PowerShell syntax checks available, inspect the diff, and commit only through normal hooks if the unit is coherent. If no gap is proven, leave the worktree unchanged and return evidence. REPORTING: ORCH_RUN=setup-ai-directives-20261024, ORCH_AGENT=setupai-audit, ORCH_MASTER=master. Report phase changes, checks as PASS|FAIL|BLOCKED|NOT RUN, files/commit, security findings, SkillOpt evidence, risks, and exact next action to the master. Never end silently; final state READY, DEVELOPMENT, BLOCKED, or FAILED.
- L2: Source inspection proved `PI_AGENT_DIR="${PI_CODING_AGENT_DIR:-${HOME}/.pi/agent}"` in `setup-ai.sh`, `$env:PI_CODING_AGENT_DIR` in `setup-ai.ps1`, and matching tests. `docs/pi-extensions.md` incorrectly said the Bash installer ignored the variable. Source inspection also proved both installers write `allow-git=all`, while the manual fallback documented only `allow-remote=all`. Official Pi documentation confirmed `$OPENCODE_API_KEY` interpolation in `apiKey`.
- L3: Updated `docs/pi-extensions.md`, `README.md`, `docs/modules.md`, and `docs/opencode-go.md` to reflect the effective agent directory, the complete npm 12 root policy, and safe OpenCode Go environment-key setup. No installer source or live user state was changed.
