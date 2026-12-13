# remote — secure SSH access management for setup-ai environments

Native-OpenSSH based CLI + Bubble Tea TUI. No custom SSH protocol, no
passwords anywhere, `StrictHostKeyChecking=yes` always in code, one
publickey auth attempt per doctor run.

```sh
go build -o remote ./cmd/remote
cp examples/hosts.example.json ~/.config/setupai-remote/hosts.json  # edit per host
./remote doctor vm136        # staged diagnosis, stops at the failing stage
./remote doctor --all --json # machine-readable for agents/workflows
./remote tui                 # dashboard / hosts / doctor / help
```

Inventory path: `$SETUPAI_REMOTE_HOSTS`, else
`$XDG_CONFIG_HOME/setupai-remote/hosts.json`, else `~/.config/...`.
The inventory is secret-free by schema: any `password`/`passphrase`/
`private_key` field fails validation (`CONFIG_INVALID`).

Docs: `../docs/remote-access-architecture.md` (design),
`../docs/remote-access-guide.md` (operator guide + evidence matrix),
`../docs/remote-access-module-spec.md` (setup-ai opt-in integration spec).
