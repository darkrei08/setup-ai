# fast-anything (host-provided profiler)

[fast-anything](https://github.com/EL4CTEO/fast-anything) profiles an application,
ranks the functions worth porting to Rust, and can record calls, build and verify a
port. It is **host-provided**: setup-ai does not install, pin or configure it, and
there is no module for it in `setup-ai.sh`, `setup-ai.ps1` or the launcher. Install
and upgrade it on the host yourself.

The repository ships a **read-only wrapper** so an agent can profile a project
without being able to rewrite tracked source:

```bash
node bin/fast-anything.mjs doctor [-C <dir>]
node bin/fast-anything.mjs scan [-C <dir>] -- <command...>
node bin/fast-anything.mjs list-candidates [-C <dir>]

npm run fast -- doctor
npm run fast -- scan -- node bin/check-workflow-retry-marker.mjs
npm run fast -- list-candidates
```

## Allowlist

| Command | Behavior |
|---|---|
| `doctor` | Forwards to `fast-anything doctor`; checks the host toolchain and agents. |
| `scan` | Forwards to `fast-anything scan`, which profiles the command and writes `<dir>/.fast/`. |
| `list-candidates` | Reads `<dir>/.fast/state.json` and prints a bounded candidate report. |

Everything else is refused with exit 2 before the binary is spawned. That includes
`port`, `verify`, `enable`, `disable`, `bench`, `build`, `report`, `status`, `go`
and `mcp`, because they record calls, compile, mutate tracked source or expose the
full tool surface. A port or an `enable` needs its own reviewed work unit.

`fast-anything` must already be on `PATH`. `FAST_ANYTHING_BIN` overrides the binary
path, which is what the focused test uses.

## Bounded candidate report

`list-candidates` prints at most **10** of the hotspots from the last scan, sorted
by score, with share, portability and the first blocker. Identifiers and blockers
are clipped to **120** characters; function source is never printed. The report is
a view only: it does not spawn the profiler and does not change any file.

Example:

```
fast-anything candidates · /path/to/repo/.fast/state.json
last scan: node app.mjs (node, 0.082s)
1. app.mjs:levenshtein  share=51.8% portability=0.90
showing 1 of 1 hotspots; source is not printed
```

## Scan safety and limits

- `scan` runs the target command, so only point it at entrypoints that are safe to
  execute. It is not a sandbox.
- A scan writes local profiling state under `.fast/`; the repository ignores that
  directory. Commit only the reports you intend to keep.
- Profiling has no effect on the installer. `setup-ai.sh` and `setup-ai.ps1` are
  unchanged and do not depend on this tool.
- Rust is required by the host tool only for `port`/`verify`/`bench`, which this
  wrapper refuses. Node >= 18 is enough for the wrapper itself.

## Verification

```bash
node tests/fast-anything.test.mjs
node bin/fast-anything.mjs doctor
node bin/fast-anything.mjs list-candidates
```

The first scan in this repository and its result are recorded in
[scans/fast-anything-setup-ai-2026-11-22.md](scans/fast-anything-setup-ai-2026-11-22.md).
