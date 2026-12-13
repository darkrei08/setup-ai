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
