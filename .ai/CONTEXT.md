Status: active
Updated: 2026-12-11
Evidence: main 8ebd81d; dev 78c0a78; npm latest 4.1.1 public (dist-tags verified 2026-12-11)
Owner: maintainer

# Project context

## Purpose
`@darkrei08/setup-ai` is a dependency-free cross-platform installer for an AI coding toolchain. It exposes a Node ESM launcher and parallel Bash and PowerShell implementations.

## Current status
GitHub `main` (`8ebd81d`) contains the v4.1.1 release line and a GitHub Release v4.1.1 exists. npm `latest` is 4.1.1 and public (dist-tags verified 2026-12-11); `package.json` is 4.1.1. `dev` (`78c0a78`) includes #173/#174 and merges #181-#185, #192. v4.1.1 registry-install certification is NOT recorded — it stays an open item in `.ai/todo.md` with no 2FA-block premise. The old dirty branch is a preserved candidate, not the release branch. Native Windows/macOS verification runs in CI on `windows-latest` and `macos-latest` jobs since #173, though not for every installer module. Gentle/Engram integration is pinned globally for agent workflows, but is not committed source.

## Architecture & structure
- `bin/setup-ai.mjs` — Node launcher, OS detection, module menu, and fallback behavior.
- `setup-ai.sh` — Linux/macOS installer and uninstall flows.
- `setup-ai.ps1` — Windows installer and uninstall flows.
- `tests/` — parity, lifecycle, ownership, launcher, startup, and container-matrix checks.
- `docs/` — module and operational documentation.
- `.gga` — repository review configuration.

Behavioral module registries must remain aligned across Node, Bash, and PowerShell. Global npm installs are verified at their exact npm-root package path and are removed only when setup-ai ownership evidence still matches.

## Tech stack
Node.js ESM, Bash, PowerShell, npm, Docker-based Linux distribution checks, and the repository `gga` review hook. Runtime dependencies are intentionally avoided by the launcher.

## Boundaries & non-goals
Do not mutate packages, tasks, services, or files that setup-ai cannot prove it owns. Native Windows runtime verification is required when available; Linux/WSL or Windows containers on this Linux host are not substitutes. Do not commit, push, merge, publish, or close issues until repository review gates pass and the action is authorized.

## External dependencies & services
The installer may invoke npm, system package managers, Docker, PowerShell, and optional external agent CLIs. Tests use isolated fake tools where mutation would be unsafe. GitHub, GGA, and Gentle native review are delivery/review services, not runtime installer dependencies. Gentle/Engram integration is pinned globally for agent workflows and is not committed source.

## Where memory lives

- `.ai/CONTEXT.md` — this file
- `.ai/conventions.md` — conventions adopted
- `.ai/decisions/` — ADRs (no ADRs filed yet)
- `.ai/changelog.md` — notable changes
- `.ai/problems.md` — problems and solutions
- `.ai/reviews/` — review outcomes
- `.ai/todo.md` — open work
- `.ai/directives.md` — repository directives
- `.engram/chunks/` — machine-readable Engram cache
