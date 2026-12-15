# PEW multi-root audit (LC-04, ticket #280)

Evidence sources: operator run log `20261214T103038Z` (CED PC, Windows),
herdr host inventory 2026-12-14, `setup-ai` pi-workflows module code,
pi-dotenv `sync_pi` comments.

## Physical copies and consumers

| # | Root | How it lands there | Consumer | Version evidence |
|---|---|---|---|---|
| 1 | Pi managed npm root (`~/.pi/agent/npm/node_modules/pi-extensible-workflows`) | `pi install npm:pi-extensible-workflows` (settings registration) | Pi package loader for the registered package; PEW workflows/providers registered from here when the agent dir is the managed root | CED log: 6.4.0; herdr: 6.4.0 |
| 2 | Pi extensions root (`~/.pi/agent/extensions/node_modules/...`) | Plain `npm install --save-exact` by setup-ai pi-workflows module | `extensions/piextworkflows.ts` barrel import when loaded as a loose extension | CED log: 6.4.0, transient-rename retry verified |
| 3 | pi-dotenv local root (`<dotenv>/pi/agent/extensions/pi-ext-workflows/node_modules/...`) | Plain `npm install --save-exact` by setup-ai pi-workflows module | Same barrel, resolved inside the dotenv checkout when the agent dir is symlinked/pointed at the checkout | CED log: 6.4.0 retry-verified; herdr: **6.2.2 (drift)** |
| 4 | `<agent>/pi-extensible-workflows/` (dotenv rsync allowlist) | rsync from pi-dotenv repo | Data only (`settings.json` roles/aliases config) — not a code copy | n/a |

Related non-copies: `skills/pi-extensible-workflows` directories inside
packages are skill payloads, and `.ignored_*` trees are npm staging
leftovers — neither is a loaded instance.

## Findings

1. **Isolation is by design in Pi**: each npm root is resolved
   independently; there is no cross-root singleton to deduplicate.
   Multiple physical copies load only when their consumer loads them
   (registration from the managed root; barrel from the extensions or
   dotenv-local root).
2. **Duplicate registration risk is consumer-side**: if both the managed
   registration and a loose barrel extension load in one session, the
   same workflows/hooks can register twice. Setup-ai does not create
   that situation by itself (barrel files are repo-owned; the managed
   registration is the canonical one), and no duplicate-handler evidence
   exists in the operator log.
3. **Version drift is real**: herdr shows managed 6.4.0 vs dotenv-local
   6.2.2 between pi-workflows runs. The module's retry verification
   checks all roots against the resolved version on every run that
   executes it, so drift self-heals then — but persists between runs.
4. Root 3 exists because pi-dotenv's sync deliberately excludes
   `pi-ext-workflows/` from rsync (copying it without its node_modules
   breaks pi startup); setup-ai owns that dependency install.

## Decision

**Keep the three-code-copy topology** (roots 1–3); it maps to three
distinct consumers under Pi's per-root resolution, and removing any
copy without runtime proof would break the barrel consumers. Guard
drift instead of removing copies:

- pi-workflows module installs the same resolved version into all roots
  and retry-verifies each `io.js` on every run (existing behavior).
- Registration policy (#279) keeps the managed-root spec floating;
  plain roots stay `--save-exact` per transaction.

Removal of any root requires a runtime experiment proving the remaining
consumers still resolve, register, and execute workflows — tracked on
#280 with PEW #21/#22 coordination. Reducing footprint (one measured
6.4.0 tree is ~tens of MB) is not worth an unproven resolution change.

## Measured runtime matrix (2026-12-15, herdr host)

Method: each physical copy's entry module was loaded in Node with a
recording fake-pi (no provider call), counting registration calls.
`setup-ai doctor` now reports root version drift between runs.

| Root | Version | Import result | Registrations recorded |
|---|---|---|---|
| Pi managed npm root | 6.4.0 | fails standalone: peer `@earendil-works/pi-coding-agent` is host-provided at Pi load time | n/a (host loader supplies the peer) |
| Pi extensions root (pnpm store 6.4.0) | 6.4.0 | loads | 25 calls: 6 `on`, 8 `events.on`, 6 tools, 2 commands, 3 entry renderers |
| pi-dotenv local root | **6.2.2** | loads | 25 calls: 6 `on`, 8 `events.on`, 6 tools, 1 command, 1 shortcut, 3 entry renderers |

Findings from the probe:

- **Version drift changes the registration surface**: 6.2.2 registers a
  shortcut and one command; 6.4.0 registers two commands and no shortcut.
  Drift is therefore observable behavior, not just a number.
- **No global singleton pollution**: loading copies added no new
  `globalThis` properties.
- On this host the default agent dir has exactly one PEW registration
  (`npm:pi-extensible-workflows`, floating) and no loose
  `pi-ext-workflows` barrel entry under `extensions/`, so the managed
  copy is the only instance in a default session. The dotenv-local copy
  serves sessions whose agent dir is the dotenv checkout.

**Still NOT RUN**: an isolated real-Pi session with both consumers
enabled in one agent dir, counting duplicate handler invocations. A
credential-free isolated agent dir cannot start `pi list`/sessions: Pi
requires a configured provider (it validates credentials at startup),
and copying `auth.json` into a fixture was deliberately not done. That
experiment needs an authorized provider credential in the disposable
agent dir; until then #280 stays open with this matrix as evidence.
