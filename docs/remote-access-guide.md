# Remote access operator guide

## Install and inventory

```sh
cd remote && go build -o remote ./cmd/remote   # Go ≥1.24; deps: bubbletea/bubbles/lipgloss
mkdir -p ~/.config/setupai-remote
cp remote/examples/hosts.example.json ~/.config/setupai-remote/hosts.json
```

Prefer the pinned standalone release: the setup-ai installer `remote`
module (opt-in) or a direct download of `setup-ai-remote-<os>-<arch>`
from the `remote-v0.1.0` GitHub Release, verified per
remote-release.md (manifest SHA-256 + `gh attestation verify`
before execution). The binary still identifies itself as `remote`.

Edit per host: stable `alias` (no IP/user in the name), `hostname`
(Tailscale IP/MagicDNS or LAN address — reachability only, never
identity), `port`, authorized `user`, `os`, `shell` (the shell sshd
actually runs: Windows default is `cmd`), `identity_file` (path
reference to your private key — never key content), `trust_zone`,
`allow_auth` (true only when the owner authorized diagnostics/auth for
that host), `host_keys` pins (SHA256 fingerprints read on the target).

## Commands

| Command | Auth? | Effect |
| --- | --- | --- |
| `remote version` | no | prints version |
| `remote hosts list [--json]` | no | inventory table/JSON |
| `remote hosts show HOST [--json]` | no | one record |
| `remote config check [--json]` | no | schema validation (secret fields rejected) |
| `remote doctor [HOST\|--all] [--json]` | ≤1/host | staged diagnosis, exit 4 unless VERIFIED |
| `remote trust inspect HOST` | no | offered vs pinned host keys |
| `remote keys status` | no | client-key public fingerprints + agent state |
| `remote connect HOST` | authorized only | interactive ssh |
| `remote exec HOST -- CMD...` | authorized only | argv-quoted per target shell, exit preserved |
| `remote test HOST\|--all` | authorized only | fixed per-shell probe |
| `remote provision HOST --plan\|--inspect\|--apply` | inspect: authorized | plan is local text; apply disabled in v1 |
| `remote tui` | doctor screen authorized | Bubble Tea: Dashboard/Hosts/Doctor/Help (1–4, tab, r, q) |

Exit codes: 0 ok, 2 usage/config, 3 refused/not-authorized, 4 remote failure.

`exec`/`test`/`connect` re-verify host-key pins (keyscan compare) before
authenticating — the inventory pin is enforced on every path. For `cmd`
hosts, arguments containing `"`, CR/LF, `%`, or a trailing backslash are
refused: cmd.exe has no safe general quoting for them.

## Operator diagnostic checklist

Walk the stages in order; stop at the first failure and fix that stage
locally — never retry remotely with different credentials:

1. `remote config check` — exit 2 means the inventory itself is invalid
   (missing file, malformed JSON, schema violation, secret field).
   Fix the JSON; no network involved.
2. `remote doctor HOST` — read the staged codes top-down:
   `CONFIG_INVALID` (config stage failed) → fix inventory.
   `HOST_NOT_AUTHORIZED` / `NOT_RUN` (allow_auth false or state not
   verified) → enrollment/authorization decision, out-of-band; doctor
   intentionally attempts no authentication.
   `PORT_CLOSED` / DNS / timeout stages → transport reachability
   (firewall, tailnet ACL, sshd listening) — check from the host's
   side, not by trying other usernames.
   `HOST_KEY_MISMATCH` → trust break: stop, re-pin only via the
   out-of-band fingerprint procedure below.
   AUTH-stage failure after banner/KEX/host-keys pass → Windows
   checks H1–H4 below, owner-run on the target.
3. Exit codes: 0 verified/ok, 2 usage/config, 3 refused (not
   authorized / disabled path), 4 remote/stage failure. Anything
   other than `VERIFIED` means no exec/test/connect.
4. One publickey attempt per doctor run for authorized hosts;
   diagnostics never use passwords.

## Windows SSH troubleshooting (owner-run, local)

Failure is AUTH-stage only when banner/KEX/host-keys pass. Check locally,
in order:

1. **H1 wrong keys file / ACL.** Administrators-group accounts read
   `C:\ProgramData\ssh\administrators_authorized_keys` (ACL: only
   `SYSTEM:F` + `BUILTIN\Administrators:F`, via
   `icacls ... /inheritance:r /grant "Administrators:F" /grant "SYSTEM:F"`);
   standard users read `%USERPROFILE%\.ssh\authorized_keys`.
   Verify with `ssh-keygen -lf <file>` (fingerprints only) +
   `Get-LocalGroupMember Administrators`.
2. **H2 account exists/enabled/local.** `Get-LocalUser <name>` —
   Microsoft/Entra accounts cannot use key auth; `root` does not exist
   on Windows.
3. **H3 effective sshd config.** `sshd.exe -T -C user=...,host=...,addr=...`
   filtered to `pubkeyauthentication|allowusers|denyusers|authorizedkeysfile`;
   restart `sshd` after edits; names are matched lower-case.
4. **H4 server logs.** `OpenSSH/Operational` event log (or
   `%ProgramData%\ssh\logs` with `LOCAL0`) distinguishes handshake
   failures from auth failures.

Never diagnose by trying more usernames/passwords remotely: one
publickey attempt per doctor run, then fix server-side config locally.

## Compromised password rotation (procedure)

A password that appeared in a script/chat/log is compromised. The owner
rotates it out-of-band on the account, checks `4624/4625` + OpenSSH logs
for use, deletes script copies/history, and — after an authorized key
enrollment is verified — sets `PasswordAuthentication no` in
`sshd_config` + restarts sshd. Diagnostics never use passwords; the
secret is never reproduced in tickets, code, or logs.

## Enrollment (out-of-band)

1. Owner authorizes the host (`allow_auth` + review date discipline).
2. On the target: install the public key in the correct file per H1,
   verify ACL, restrict `sshd_config` (`AllowUsers`), restart sshd.
3. Read host fingerprints on the target
   (`ssh-keygen -lf C:\ProgramData\ssh\ssh_host_ed25519_key.pub`),
   conveys them over a second channel; pin into inventory.
4. `remote doctor HOST` must reach `VERIFIED` before any exec/test use.

## Tailscale notes

Tailnet membership is transport, not authorization. Keep ACLs scoped to
the specific tailnet devices, prefer MagicDNS names in `hostname`, and
never import every peer as an authorized host.

## Rollback

`remote` is a standalone binary + one JSON file under
`~/.config/setupai-remote/`. Rollback = delete both. No installer,
firewall, or sshd state is changed by build/doctor/test; `provision
--apply` does not exist in v1.

## Evidence matrix (2026-12-13)

| Check | Result |
| --- | --- |
| `go vet ./...`, `go test ./...`, `-race` (doctor/cli) | PASS |
| Cross-build linux/windows/darwin amd64 | PASS |
| `remote doctor vm136` (live) | VERIFIED (pwsh 7.6.10, 3/3 keys match) |
| `remote doctor office` (live, user `admin`) | VERIFIED (3/3 pins match; `test` + `exec whoami` exit 0) |
| `remote exec vm136 -- pwsh -NoProfile -Command ...` | exit 0, `7.6.10` |
| `remote trust inspect office-ced-desktop` | MATCH (3 offered = 3 pinned) |
| TUI pty capture (dashboard/hosts/doctor VERIFIED) | PASS |
| Office AUTH root cause | RESOLVED: username `admin`, operator-installed key already in the correct file; local H1–H3 checks not needed |
| `provision --apply` | NOT RUN (disabled in v1) |
| Released `remote-v0.1.0` (annotated tag on `main`, PR #268 promotion) | PUBLISHED; consumer-verified: manifest SHA-256 match, `gh attestation verify` PASS, version stamp `0.1.0+<full sha>`, config-check smoke (workflow run 49107262158) |
| Native `go test ./...` on Windows/macOS/Linux CI runners | PASS (portable Go fakes, REL-02; e.g. run 49106324354) |
| setup-ai installer `remote` module (sh/ps1/mjs parity) | MERGED to `dev` (PR #269); sh path exercised end-to-end vs the real release; ps1 download path parse/dry-run verified, full Windows run pending a Windows host |
| Final REL-08 review (released binary) | PASS for version/config/exit-codes/authz boundaries/`provision --apply` refusal; live VM136 doctor NOT re-run (no enrollment inventory on the review host; dev-phase VERIFIED runs stand as recorded) |
| Live LXC-on-Proxmox run | PASS: `setup-ai-remote` v0.1.0 (sha256 verified) runs in LXC 130 Debian 13; `doctor vm136` VERIFIED from inside the LXC |


## JSON contract for Pi / Herdr workflows (REM-09)

Operational commands accept `--json` and emit a single JSON object on stdout
(errors become `{"error": "..."}` with the documented exit code). The interactive
commands (`connect`, `tui`) reject `--json` with exit 2 instead of launching. Workflows
consume these deterministically — no LLM call is involved in routine SSH
checks:

- `remote doctor <host> --json` → staged result (`alias`, `code`, `stages[]`, `remote_output`)
  for capability routing: only hosts with `code=VERIFIED` and a probe output
  matching the declared capability (e.g. `pwsh` present) are selected.
- `remote exec <host> --json -- <cmd>` → `{exit_code, stdout, stderr}`; remote
  exit codes are preserved, transport failures exit 4.
- `remote provision <host> --plan/--inspect --json` → plan text or
  read-only inspection output; `--apply` always returns the DISABLED error.

Concurrency contract: a workflow must run at most one `remote` invocation
per host at a time (doctor performs exactly one public-key attempt for
authorized hosts). No private key material, passwords, or inventory beyond
the authorized-hosts file is ever emitted; inventory records contain only
public fingerprints.
