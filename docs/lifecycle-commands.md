# Lifecycle commands — design (LC-07, map #275)

Status: read-only commands implemented in `bin/lifecycle.mjs` + launcher
(`status`, `doctor`, `versions`, `ownership`, `report`, `plan`, all with
`--json`); `sync`/`repair`/`rollback` are reserved and refuse with a precise
reason until their ownership/rollback contracts are proven. Regression
suite: `tests/lifecycle.test.mjs` (runs in `npm test`, hence in the release
gate). No new state
framework: lifecycle reads the **existing** ownership receipts, module
registry, settings readbacks, and JSONL run logs the installer already
writes. OS-specific provisioning stays in `setup-ai.sh` / `setup-ai.ps1`;
platform-independent read models live in the Node launcher
(`bin/setup-ai.mjs`, zero runtime dependencies).

## Commands

| Command | Mode | Contract |
|---|---|---|
| `setup-ai status` | read-only | Per-module observed state from receipts + settings readback: installed version, registered spec, owner, last run outcome. |
| `setup-ai doctor` | read-only | Actionable findings with remediation hints: stale CLI below policy, retired adapter present under native MCP, duplicate registrations, settings conflicts, version drift across roots. Never mutates. |
| `setup-ai versions` | read-only | Desired vs resolved vs installed vs registered per component. |
| `setup-ai plan` | read-only | Reconciliation preview over the selected modules: per-module proposed operation (`KEEP`/`INSTALL`/`UPDATE`/`BLOCKED`/`NOT_RUN`) derived from the observed snapshot (component readback or historical label), with evidence, risk, verification and rollback fields. Always `verified: false`; historical outcomes never upgrade to a live action. `--dry-run` gives the installer-verified plan. |
| `setup-ai report` | read-only | Latest persistent engineering report path + run summary classification. |
| `setup-ai ownership` | read-only | Receipt inventory: what setup-ai owns, what it must never overwrite. |
| `setup-ai sync` | mutate | Reconcile config only (dotenv merge + registration policy), no reinstalls. Later phase. |
| `setup-ai repair` | mutate, bounded | Fix exactly one finding (e.g. re-register a missing package); never whole-toolchain reinstall. Later phase. |
| `setup-ai rollback` | mutate | Restore from `.bak.<run-id>` backups written by the owning module. Later phase. |

Existing entry points keep working unchanged: interactive menu, `--all`,
`--only`, `--extras`, `--dry-run`, `--uninstall`, presets, non-interactive
runs. Lifecycle commands are additive flags on the same launcher.

## Common result model

Every read-only command emits the same shape (text table by default,
`--json` when requested — launcher already documents `--json` contracts):

- `component`, `owner` (gentle-ai | pi | pi-dotenv | setup-ai | user)
- `desired` (policy: floating channel | pinned ref | minimum-compatible)
- `resolved` (what install would pick now), `installed` (on disk),
  `registered` (in pi settings), `runtime` (what the agent actually loads)
- `evidence` (receipt path, settings excerpt source, version probe)
- `conflict` (empty, or typed: duplicate-registration, stale-pin,
  shadowed-binary, config-drift, retired-present)
- `state`: `ok` | `drift` | `conflict` | `missing` | `NOT_RUN` | `failed`

A run whose module steps all succeed but whose quality gate fails is
classified `failed` (existing run_summary behavior, preserved).

## Persistent reports

Logs and engineering reports now default to an operator-owned state
directory that survives npx cache eviction:

- Windows: `%LOCALAPPDATA%\setup-ai\logs`
- Linux/macOS: `${XDG_STATE_HOME:-~/.local/state}/setup-ai/logs`
- Override: `SETUP_AI_LOG_DIR` (dry runs still use a temp dir)

Reports record run identity, installer version + source revision,
selected modules, resolved versions, changes, backups, durations, exit
codes, and gate outcomes. Credentials, tokens, and secret values are
never written (existing redaction rules in the log helpers apply).
Retention is operator-owned: setup-ai does not auto-delete reports.

## Rollout order

1. Persistent log dir (this change).
2. Read-only `status` / `doctor` / `versions` in the Node launcher over
   receipts + settings readback.
3. `plan` reusing existing dry-run machinery.
4. Mutating `sync` / `repair` / `rollback` only after per-command
   ownership + rollback contracts exist (receipts already provide them
   for package registrations and settings backups).
