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
