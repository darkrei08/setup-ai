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
