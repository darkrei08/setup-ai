# setup-ai module spec: remote-access (SSH-11, spec only)

Status: specification. The installer (`setup-ai.sh`, `setup-ai.ps1`,
`bin/setup-ai.mjs`) is **not modified** by the remote module landing;
integration happens only through a separately reviewed module change.

## Module definition (when integrated)

- Name: `remote-access`, opt-in only, never in the default set.
- Mirrored semantics across the three registries (Node `MODULES`,
  Bash `MODULE_ORDER`, PowerShell `$ModuleOrder`): same name, order,
  description, verify step in all three, per AGENTS.md parity rule.
- Artifact: pinned, checksummed `remote` binary release (GoReleaser-style
  tarball) installed to the same tool dir convention as other modules;
  version recorded in the module manifest; `remote version` is the
  verify command.
- Behavior: creates `~/.config/setupai-remote/` with the example
  inventory only; never generates keys, never touches `~/.ssh`,
  never enables sshd, never edits firewall rules. Idempotent reruns
  keep an existing inventory untouched.
- Dry-run: prints planned paths, writes nothing.
- Uninstall: removes the binary and the module-owned config dir only;
  user keys and `~/.ssh/config` are preserved.
- Structured output: all commands support `--json` for Herdr/Pi
  workflows; workflows select targets by inventory `state=verified`
  plus a fresh `remote doctor` VERIFIED, never by tailnet visibility.

## Non-goals

No silent SSH-server enablement on installed machines, no duplication
of the doctor/inventory logic in shell/PowerShell, no scheduler or
remote-agent framework. Provisioning beyond inspect/plan requires a
separate authorized change (SSH-07 apply gate).


## REM-08 integration decision (2026 certification round)

Decision: **standalone executable, installer integration deferred.**
The `remote` binary ships through the `remote.yml` workflow artifacts
(version-stamped with the commit short-SHA, SHA-256 sidecars) once a public
release is cut. Adding an opt-in `remote` module to `setup-ai.sh` /
`setup-ai.ps1` / the Node launcher before a pinned release artifact exists
would make the module unverifiable end-to-end (its download/verify step
could only fail), so the installer stays unchanged in this round.

When the pinned release exists, the module lands as a thin layer following
the existing module patterns: explicit opt-in only, download of the pinned
binary + checksum verification against the release sidecar, ownership
receipt, dry-run, managed uninstall, safe rollback, module parity tests
across sh/ps1/mjs. No default SSH server activation, no firewall changes,
no automatic key enrollment at any point.
