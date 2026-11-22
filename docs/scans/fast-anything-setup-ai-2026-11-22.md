# fast-anything scan: setup-ai (2026-11-22)

Read-only profiling pass over the setup-ai worktree. No port, verify, enable,
disable or bench was run, and no tracked source was modified.

## Environment

| Fact | Value |
|---|---|
| Host | Linux, `/root/git/personale/pi.dev/setup-ai/.worktrees/fast-anything-integration` |
| fast-anything | 0.7.0 (npm prebuilt, host-provided) |
| Node | v22.23.4 |
| Rust | cargo 1.88.0 |
| Doctor exit | 0 (`ready`); ruby/java/dotnet/deno unavailable or too old, irrelevant for this Node target |
| Wrapper | `bin/fast-anything.mjs` (commit candidate on `perf/fast-anything-integration`) |

## Command

```bash
node bin/fast-anything.mjs scan -C . -- node bin/setup-ai.mjs --list
```

Exit `0`. The profiled run completed in **82 ms**. A first pass over
`node bin/check-workflow-retry-marker.mjs` (29 ms) found no functions from the
repository itself, so it is not reported as a candidate.

## Result

```
   #  function                        time                  calls  verdict
   1  bin/setup-ai.mjs:main           ▍           4.2%          -  ✗ lives in the entry script, which runs on import
   2  bin/setup-ai.mjs:runScript      ▎           3.1%          -  ✗ lives in the entry script, which runs on import

  Nothing portable takes a real share of the run yet.
```

Bounded read-back from the wrapper:

```
fast-anything candidates · /root/git/personale/pi.dev/setup-ai/.worktrees/fast-anything-integration/.fast/state.json
last scan: node bin/setup-ai.mjs --list (node, 0.082s)
1. bin/setup-ai.mjs:main  share=4.2% portability=0.00
   blocked: lives in the entry script, which runs on import: put its main code under if (import.meta.main) (or require.main === m...
2. bin/setup-ai.mjs:runScript  share=3.1% portability=0.00
   blocked: lives in the entry script, which runs on import: put its main code under if (import.meta.main) (or require.main === m...
showing 2 of 2 hotspots; source is not printed
```

## Findings

- No function in the launcher takes a meaningful share of the run: the entry
  point is CLI parsing, menu I/O and process spawning, not a compute loop.
- Both hotspots are module-level functions in an entry script that executes on
  import, so fast-anything marks them unportable until their main code moves under
  `import.meta.main` (or `require.main === module`). Moving code only to please a
  profiler is not justified here.
- The repository has no compute-heavy runtime path. A Rust port has no candidate,
  so none was attempted.

## Reproduce

```bash
node bin/fast-anything.mjs doctor -C .
node bin/fast-anything.mjs scan -C . -- node bin/setup-ai.mjs --list
node bin/fast-anything.mjs list-candidates -C .
```

`.fast/` is local scan state and is git-ignored. Only this report is committed.

## Not run

- `port`, `verify`, `enable`, `disable`, `bench`, `build`, `report`, `go` and `mcp`
  (refused by the wrapper's read-only allowlist).
- Native Windows and macOS verification. This scan ran on Linux only.
