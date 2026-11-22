# fast-anything integration (read-only)

Feature: host-provided `fast-anything` profiling with a read-only wrapper
Branch: `perf/fast-anything-integration`
Worktree: `/root/git/personale/pi.dev/setup-ai/.worktrees/fast-anything-integration`
Date: 2026-11-22

## Decision

setup-ai owns installer logic, so `fast-anything` stays **host-provided**: no
module, no pinned version, no install command, and no change to
`setup-ai.sh` / `setup-ai.ps1` / `bin/setup-ai.mjs`. The repository only adds a
read-only wrapper (`doctor`, `scan`, `list-candidates`) plus documentation and a
scan report. Mutating commands stay refused.

## Log

- 2026-11-22: wrapper test written first; `node tests/fast-anything.test.mjs`
  failed with `MODULE_NOT_FOUND` for `bin/fast-anything.mjs` (red).
- 2026-11-22: wrapper implemented; `node tests/fast-anything.test.mjs` -> exit 0,
  "fast-anything wrapper allowlist, bounds, and candidate listing passed" (green).
- 2026-11-22: `node bin/fast-anything.mjs doctor -C .` -> exit 0, `ready`;
  ruby/java/dotnet/deno missing or too old, irrelevant for Node targets.
- 2026-11-22: `node bin/fast-anything.mjs scan -C . -- node bin/check-workflow-retry-marker.mjs`
  -> exit 0, 29 ms, no repository functions surfaced.
- 2026-11-22: `node bin/fast-anything.mjs scan -C . -- node bin/setup-ai.mjs --list`
  -> exit 0, 82 ms, 2 hotspots (`main` 4.2%, `runScript` 3.1%), both blocked as
  entry-script functions; nothing portable.
- 2026-11-22: `node bin/fast-anything.mjs list-candidates -C .` -> exit 0, bounded
  report `showing 2 of 2 hotspots`.
- 2026-11-22: `node bin/fast-anything.mjs port` -> exit 2, refused before spawn.

## Files

- `bin/fast-anything.mjs` - allowlisted read-only wrapper.
- `tests/fast-anything.test.mjs` - allowlist, forwarding, bounds, missing and
  malformed state.
- `docs/fast-anything.md` - host-provided status, usage, bounds, safety.
- `docs/scans/fast-anything-setup-ai-2026-11-22.md` - dated real scan report.
- `package.json` - `fast` script, test chain and the wrapper in `files`.
- `.gitignore` - `.fast/`.

## Not run

`port`, `verify`, `enable`, `disable`, `bench`, `build`, `report`, `go`, `mcp`.
No source mutation, no provider calls, no commit or push. Native Windows and
macOS scans were not run.
