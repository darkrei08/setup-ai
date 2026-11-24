# Feature: first-class ai-memory module

Source: `pi-model-fit/odd/tasks/wayfinder-implementation-20261124.md` T7 (specs S5, S6).

## Decision (S6)

`ai-memory-kit` stays a CLI plus a skill. It is not turned into a Pi extension:
the CLI owns per-repository scaffolding (`.ai/`, `.engram/`, hooks) and the
`project-memory` skill is the agent-side directive, so both work for every agent
that reads skills. A Pi extension would bind repository memory to one harness and
would duplicate commands that already run from the shell.

## Problem

`s setup-ai --only ai-memory` installed the pinned CLI, templates, and hooks with
the upstream `--no-skill` flag, so the `project-memory` skill never reached the
agents. The module could also give the impression that installation prepares a
repository, while `.ai/` scaffolding is strictly a per-project action (`aimem
init`), followed by `aimem bootstrap` on a fresh clone.

## Acceptance criteria

A1. `mod_ai_memory` (Bash) and `Mod-AiMemory` (PowerShell) install the pinned
`ai-memory-kit` CLI plus the `project-memory` skill, and verify both. The skill
goes through `npx skills@latest add darkrei08/ai-memory-kit --skill
project-memory --global --agent <detected agent> --copy --yes`, the same path as
every other skill module, and is verified per agent.
A2. Neither installer runs `aimem init` or `aimem bootstrap`. The dry-run plan
states the boundary in one note.
A3. `--dry-run --only ai-memory` executes no command and writes nothing.
A4. The pinned source ref and version stay identical between Bash and PowerShell;
the execution order stays identical across Bash, PowerShell, and the Node
launcher; the Node menu keeps `ai-memory` core in the "Memory & review" category.
A5. `docs/modules.md` documents the CLI, the skill, the per-project `aimem init`
boundary, and `aimem bootstrap` after a clone. `README.md` documents the
after-clone command.
A6. Decision recorded in `.ai/decisions/0001-ai-memory-cli-plus-skill.md`.

## Verification

- `bash tests/ai-memory-module.sh` (new): review-path reuse, skill argv, skill
  landing path, no `init`/`bootstrap`, dry run inert, idempotent re-run.
- `bash tests/agent-install-parity.sh` (extended): pins, skill wiring, no init,
  dry-run notes, three-registry parity.
- `pwsh -NoProfile -File setup-ai.ps1 -DryRun -Only ai-memory` where pwsh exists.
- `bash -n setup-ai.sh`, `git diff --check`, full `npm test`.
