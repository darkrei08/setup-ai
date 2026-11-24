# 0001 — ai-memory-kit stays a CLI plus a skill

- Date: 2026-11-24
- Status: accepted
- Source: `pi-model-fit/odd/tasks/wayfinder-implementation-20261124.md` S5/S6, executed as `odd/tasks/ai-memory-module.md`

## Context

Repository-centric memory needs three things: a way to scaffold and rehydrate
`.ai/` inside a project, an agent-side protocol for reading and updating it, and a
way to move the machine-readable cache over git. `ai-memory-kit` already ships
exactly that as `bin/aimem` (POSIX shell, zero dependencies), `templates/`, and
`skills/project-memory/SKILL.md`.

The question was whether to make it a Pi extension, since pi is the primary
harness in this toolchain.

## Decision

Keep `ai-memory-kit` as a CLI plus a skill, and install it as a first-class
`setup-ai` module (`ai-memory`). Do not create a Pi extension.

- The CLI owns repository files (`.ai/`, `.engram/`, hooks) and works from any
  shell, including CI and the pre-commit path where no agent session exists.
- The skill is portable: the same `SKILL.md` is installed by the `skills` CLI into
  every detected agent (pi, claude-code, codex, opencode, gemini-cli, cursor,
  antigravity-cli), so a repository's memory is readable by whichever agent opens
  it. An extension would bind it to one harness.
- A Pi extension would duplicate commands the CLI already exposes (`init`,
  `bootstrap`, `save`, `sync`, `status`) and add a second installation path to
  keep verified.
- `pi-herdr-orchestrator` consumes the same contract through the skill and the
  CLI, so no harness-specific surface is needed.

## Consequences

- The module installs the pinned CLI (`AIMEM_REF`/`AIMEM_VERSION`) with the
  upstream installer's skill disabled (`--no-skill`/`-NoSkill`) and installs
  `project-memory` through `npx skills@latest add`, then verifies it per agent.
- The module never runs `aimem init` or `aimem bootstrap`: scaffolding and
  rehydration are per-repository operator actions, documented in
  `docs/modules.md` and `README.md`.
- Uninstall removes only the CLI prefix paths; the skill copies belong to the
  agent skill roots and are left in place.
