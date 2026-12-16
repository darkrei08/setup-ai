# remote — command coverage matrix (REM-02)

Generated from the registered command tree (`remote help`, binary
`remote 0.1.0`) and verified against the test suite in `remote/`.
Every public command has at least one explicit test or a recorded live run.

| Command | Flags | Output | Exit codes | Mutating? | Evidence |
|---|---|---|---|---|---|
| `version` | — | `remote X.Y.Z[+<sha>]` | 0 | no | `TestVersion` (cli), CI native smoke |
| `help` / `--help` / no args | — | usage + command list | 0 | no | `TestHelp` |
| `hosts list` | `--json` | table or JSON array of inventory records | 0, 2 (config) | no | `TestHostsList`, CI smoke |
| `hosts show HOST` | `--json` | one record; unknown host errors | 0, 2, 3 | no | `TestHostsShow` |
| `config check` | `--json` | `inventory OK: … (N hosts, secret-free schema)` | 0, 2 (missing/malformed/invalid) | no | `TestConfigCheck*` incl. missing file + malformed JSON |
| `doctor [HOST\|--all]` | `--json` | staged codes `CONFIG_INVALID` … `VERIFIED`/`NOT_RUN` + `remote=` probe output | 0 (verified), 3 (refused), 4 (stage failure) | no (1 public-key attempt for authorized hosts) | `TestDoctor*`, live VM136 `VERIFIED` |
| `trust inspect HOST` | `--json` | `MATCH`/`MISMATCH`/`NO_PIN` verdict vs inventory pins | 0, 3, 4 | no (keyscan only) | `TestTrustInspectMatch` + mismatch test |
| `keys status` | `--json` | public key fingerprints + agent state | 0, 2 | no | `TestKeysStatusMissingKey` |
| `connect HOST` | — | interactive ssh; refuses unauthorized hosts before spawn | 0, 3 (refused) | session only | `TestConnectRefusePaths` |
| `exec HOST -- CMD...` | `--json` | remote stdout/stderr, remote exit code preserved | 0–255 remote, 2 usage, 3 refused, 4 transport | runs CMD remotely | `TestExec*` incl. quoting rejection, `--json` after `--` |
| `test HOST\|--all` | `--json` | fixed per-shell probe result | 0, 3 (refused), 4 | no (fixed probe) | `TestTestRefusesUnauthorized`, live VM136 |
| `provision HOST --plan` | `--json` | ordered plan steps (text or `{alias,os,plan}`) | 0, 2, 3 | no | `TestProvisionPlanJSON` |
| `provision HOST --inspect` | `--json` | read-only remote OpenSSH state (`{alias,output}`, errors as `{"error":...}`) | 0, 3, 4 | no | `TestProvisionCLIPaths` |
| `provision HOST --apply` | `--json` | **DISABLED in v1** error; nothing executed | 3 | no | `TestProvisionApplyJSON` |
| `tui` | — | Bubble Tea UI, same services | 0, 4 | no | `internal/tui` tests (navigation, async doctor, cancel) |

## Negative and boundary coverage

| Case | Expected | Evidence |
|---|---|---|
| Unknown command | exit 2, message `unknown command` | `TestUnknownCommand`, live run |
| Missing inventory file | exit 2 | `TestConfigCheckMissingInventory` |
| Malformed JSON inventory | exit 2 | `TestConfigCheckMalformedJSON` |
| Schema violation (bad shell/state) | exit 2 with field named | live smoke (shell/state) |
| Missing ssh binary | transport exit -1, stage failure, no panic | `TestRunSSHMissingBinary` |
| Timeout kills remote command | returns ≤ timeout+WaitDelay, child killed | `TestRunSSHTimesOutAndKillsChild` |
| Unauthorized host (connect/test/exec) | exit 3 before any ssh spawn | `TestConnectRefusePaths`, `TestTestRefusesUnauthorized` |
| Command-injection string as CMD | exit 3, ssh never invoked | `TestExecCmdQuotingRejected` |
| Cancellation | doctor context cancel surfaces as error, UI unblocks | `TestDoctorAsyncAndCancel` |

## Compiled-binary evidence

Service tests alone are not treated as CLI proof: the CI `remote` workflow
runs the compiled binary natively on Linux/Windows/macOS with the full
`go test` suite on every platform (portable Go test fakes since REL-02;
no shell-script fakes remain), plus `version` with the injected `+<sha>`
stamp, `config check`, `hosts list` against a generated inventory, on
every PR touching `remote/`. Live runs: VM136 (Windows, `VERIFIED`),
recorded during development and re-verified after transport hardening;
the final REL-08 review host had no enrollment inventory, so the live
VM136 doctor was **not re-run** there (released-binary smoke, exit-code
and authorization-boundary checks were run instead). Linux/macOS native
evidence comes from CI runners and local Linux binary runs; a live
LXC-on-Proxmox run was **NOT RUN** in the certification round (no `pct`
path from the certifying host) — earlier wording claiming it was run has
been corrected here.
