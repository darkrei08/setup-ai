# Remote access architecture (SSH-03/SSH-04)

Decision record for the `remote/` Go module. Evidence basis: SSH-01
inventory (no SSH surface exists in setup-ai/pi-dotenv; live
`~/.ssh/config` tunnel block only) and SSH-02 staged diagnosis
(docs/remote-access-guide.md).

## Decisions

1. **Transport: native OpenSSH subprocess, never a reimplemented stack.**
   Windows `sshd` semantics (config, `known_hosts`, algorithms) are matched
   exactly by the system `ssh`; a Go `golang.org/x/crypto/ssh` client would
   re-derive host-key policy — the highest-risk code to own. Trade-off
   accepted: stage classification keys on `-v` markers (pinned client
   behavior, covered by canned-log tests), with ordering rules
   (host-key/kex markers precede auth markers; exit 255 alone never maps
   to AUTH_FAILED).
2. **Policy flags are generated in code**, never taken from inventory
   strings: `BatchMode=yes`, `StrictHostKeyChecking=yes`,
   `PasswordAuthentication=no`, `IdentitiesOnly=yes` + explicit
   `IdentityFile`, `ForwardAgent=no`, `ForwardX11=no`. argv-only exec;
   askpass environment scrubbed. There is no code path that accepts an
   unknown host key (`AutoAddPolicy`/`accept-new` do not exist here).
3. **Component: new thin Go module** `remote/` beside the installer, not
   inside `setup-ai.sh`/`.ps1`. setup-ai stays the installer/lifecycle
   layer; the module spec for an opt-in setup-ai module is separate
   (docs/remote-access-module-spec.md) and the installer is untouched.
4. **Shared service layer**: `internal/cli` serves commands; `internal/tui`
   is a Bubble Tea view over injected `doctor` funcs (gentle-ai layering:
   app routes, cli serves, tui renders). Views contain no business logic.
5. **No database.** Inventory is one JSON file
   (`$SETUPAI_REMOTE_HOSTS` or `~/.config/setupai-remote/hosts.json`),
   secret-free by schema (credential-shaped keys are rejected at load).

## Package layout

| Package | Responsibility |
| --- | --- |
| `cmd/remote` | thin main |
| `internal/app` | args → cli.Run |
| `internal/cli` | command dispatch, JSON/text rendering, exit codes |
| `internal/config` | inventory load/validate (schema, zones, shells) |
| `internal/transport` | native ssh/ssh-keyscan argv exec, bounded capture |
| `internal/doctor` | staged pipeline + stage classifier |
| `internal/executor` | authorized exec/test, per-shell quoting |
| `internal/provision` | inspect/plan (apply disabled in v1) |
| `internal/tui` | Bubble Tea screens over injected doctor func |

## Staged pipeline (fail-fast, ≤1 auth attempt)

`CONFIG_INVALID` → `HOST_NOT_AUTHORIZED` (allow_auth boundary) →
`NETWORK_UNREACHABLE`/`PORT_CLOSED` → `SSH_BANNER_FAILED` →
`KEX_FAILED` → `HOST_KEY_UNKNOWN`/`HOST_KEY_CHANGED` →
`AUTH_FAILED` → `SHELL_FAILED` → `COMMAND_FAILED` → `VERIFIED`.
Hosts with `allow_auth=false` run connectivity stages only and finish
`NOT_RUN` (auth never attempted). Unknown/changed host keys are distinct
terminal codes: no auto-trust, no auto-deletion, re-enrollment is
out-of-band (fingerprint read on the target, conveyed over a second
channel, pinned in inventory).

## Trust zones

`personal` | `lab` | `institutional`. Institutional is default-deny:
tailnet visibility authorizes nothing; enrollment/auth requires the
device owner's authorization recorded in inventory (`allow_auth`).

## Verified evidence (2026-12-13)

- VM136 (lab, `setupai`): `remote doctor vm136` → `VERIFIED`, pwsh 7.6.10,
  3/3 pinned host keys match.
- Office nodes (institutional, `allow_auth=false`): banner/KEX/host-keys
  PASS both nodes (`HOST_KEY_MATCH`), auth `NOT_RUN`. Root cause of the
  earlier failures is AUTH-stage only (see guide H1–H4); the kex resets
  came from a throwaway client, not the servers.


## Transport compatibility audit (REM-03, verified against OpenSSH behavior)

The default transport is deliberately restricted and predictable:
`-F none` (no user `~/.ssh/config` is read), `StrictHostKeyChecking=yes`,
`IdentitiesOnly=yes` with the inventory `identity_file`, `PreferredAuthentications=publickey`,
temporary `known_hosts` built only from inventory pins, `UserKnownHostsFile`
pointed at that temp file, and `GlobalKnownHostsFile` emptied.

| Capability | Support in v1 | Rationale |
|---|---|---|
| Custom port | yes, inventory `port` | explicit data, no config parsing |
| Host aliases | inventory alias is the only name | no `~/.ssh/config` Host blocks are consulted |
| `IdentityFile` per host | yes, inventory `identity_file` | explicit path, fingerprint shown by `keys status` |
| `IdentityAgent` | no | agent forwarding would widen the trust boundary; keys are files named in inventory |
| `ProxyJump` / bastion | no | would introduce an uninventoried intermediate hop; add later only as an inventoried, pinned hop |
| `Include` directives | no | `-F none` disables config inclusion by design |
| SSH certificates | no | certificate authorities are not in the pin model yet; revisit with a CA pin field |

Rationale: loading the operator's SSH client configuration can execute
`LocalCommand`/`ProxyCommand` from files outside the inventory's control
and can silently override host-key checking. The inventory is the single
configuration source; anything not representable there fails closed.

### Failure-mode audit

| Case | Behavior | Evidence |
|---|---|---|
| Host-key change / mismatch | `StrictHostKeyChecking=yes` aborts; trust verdict `MISMATCH` | transport tests, VM136 pin match 3/3 |
| Unknown host key (no pin) | doctor stops before auth | doctor stage tests |
| Multiple host keys | keyscan collects ed25519/rsa/ecdsa; any pin match proceeds | `KeyscanFingerprints` |
| Key rotation | re-pin via `trust inspect`, then update inventory explicitly | guide, enrollment section |
| Concurrent temp `known_hosts` | `os.CreateTemp` unique names; removed on return | transport code + review |
| Temp file permissions | `CreateTemp` default 0600 | stdlib guarantee |
| Config/argument injection | inventory fields validated (schema); remote CMD rejected if it contains shell metacharacters outside the fixed-probe/exec contract | `TestExecCmdQuotingRejected` |
| Timeout | `context.WithTimeout` + `cmd.WaitDelay=1s` so a killed child's inherited pipe cannot block return | `TestRunSSHTimesOutAndKillsChild` |
| Cancellation | context propagated to child; TUI doctor cancellable with `c` | `TestDoctorAsyncAndCancel` |
| Large stdout/stderr | capped buffers (64 KiB ssh runs) | transport `cappedBuffer` |
| ssh exit 255 vs remote exit | transport failures surface as stage codes / exit 4; remote exit codes preserved for `exec` | doctor classifier, `exitOr` |
| Secret leakage | inventory schema is secret-free (public fingerprints only); `SSH_ASKPASS*` stripped from child env | config schema, `scrubEnv` |

The Windows institutional authentication root cause remains **unconfirmed**:
evidence places the failure at the authentication stage; no server-side
configuration defect is asserted.

## Remote shell semantics and effective options (REL-01, verified)

The inventory `shell` field declares which quoting rules the remote command
string is built for. Verified behavior:

- `ssh -G` with the exact policy argv confirms effective options:
  `stricthostkeychecking true`, `identityagent none`, `identitiesonly yes`,
  `passwordauthentication no`, `batchmode yes`, and
  `globalknownhostsfile` == `userknownhostsfile` == the pinned temp file.
  `ProxyJump=none`/`ProxyCommand=none` are asserted on argv (ssh -G omits
  them when none). Covered by `TestPolicyOptionsAreIdenticalOnAllPaths` and
  `TestEffectiveOptionsViaSSH_G`.
- `shell=cmd`: args are rejected before any ssh spawn when they contain
  double-quote, CR/LF, `%`, or a trailing backslash (cmd.exe has no safe
  general quoting; no universal support is claimed). Live VM136 proof:
  `echo "x;y&z"` echoed literally, `100%` rejected locally with exit 3.
- `shell=powershell7|powershell`: argv is PowerShell-quoted and wrapped as
  `pwsh -NoProfile -Command "..."` (quoted for the outer cmd.exe sshd
  default shell, same reject rules). Live VM136 proof: each tricky argument
  (spaces, injection-shaped quote, unicode, empty string, Windows path)
  arrived as exactly one PowerShell argument. Byte transport preserves
  unicode; rendering depends on the remote console codepage.
- `shell=bash`: POSIX single-quote quoting; assumes a POSIX sshd default
  shell on the target (standard for Linux sshd). Covered by unit tests and
  fake-argv logs; no live bash target was available in the cert round.

Output capture preserves stdout/stderr separately and sets `truncated`
(JSON) when either stream exceeded the capture cap.

## Doctor performance accounting (REL-03, measured)

Baseline (pre-optimization, VM136, successful VERIFIED runs): banner
~135 ms median, kex/hostkey ~435 ms, auth ~1.6-1.9 s. Per doctor invocation:
2 keyscan subprocesses, 9 ssh-keygen subprocesses (3 keys x 3 fingerprint
passes), 4 TCP connections (dial + 2 keyscan + auth).

After optimization: 1 keyscan, 0 ssh-keygen (OpenSSH SHA256 fingerprint
computed with stdlib sha256+base64 over the key blob, byte-identical to
ssh-keygen -lf), 3 TCP connections. Wall-clock stage medians on the same
VM were variance-dominated (server load grew across the sample), so no
latency improvement is claimed; the eliminated subprocesses and duplicate
network operation are the deterministic win. No persistent trust cache was
introduced and the final native OpenSSH verification is unchanged.
