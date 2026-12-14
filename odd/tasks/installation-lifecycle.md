# Installation Lifecycle, Native Compatibility & Dynamic Version Management
Source: operator Windows log (npx @darkrei08/setup-ai@4.3.0, run 20261214T103038Z, CED PC): 18 modules success, quality FAILED `package_not_registered: pi-mcp-adapter`; gentle-ai 2.9.1 configurator ran 31 min, package-local gentle-pi binary v5.3.0 installed.
State: dev ea3dfd3; npm latest 4.3.0; upstream gentle-ai adapter.go retires pi-mcp-adapter (Pi >=0.99.0 built-in MCP).

## Specs
S1 "Remove the obsolete unconditional adapter requirement." — no pi-mcp-adapter install/assert/gate in sh/ps1; retired package pruned from settings on gentle-ai module run (upstream migration parity).
S2 "Replace full-file replacement of shared structured configuration with ownership-aware reconciliation" — dotenv sync of settings.json must preserve unmanaged packages, user settings, selectors, unknown keys; malformed target never overwritten; backup + no-op detection retained.
S3 "Do not report upgrade success if only a different package-local binary was installed." — stale gentle-ai CLI (major < pinned ref major) must be refreshed via pinned installer before configurator runs; CLI path/version verified distinctly from gentle-pi package-local binary.
S4 "Not: pi install npm:pi-extensible-workflows@6.4.0" — pi registration spec floating by default; exact version resolved at install time for verification/report only; explicit env pin preserved.
S5 "Add deterministic regression tests reproducing the exact installation sequence" — gentle-ai registers → dotenv syncs → quality gate passes, on settings fixtures (string + object package forms).
S6 Cross-platform parity: every behavior change mirrored sh+ps1 (repo golden rule); sh dotenv delegation to pi-dotenv setup_env.sh documented/ticketed where upstream-owned.

## Tasks
T1 (S1) adapter removal sh+ps1+tests — branch fix/remove-pi-mcp-adapter
T2 (S2,S5) dotenv reconcile ps1 (+sh post-merge evaluation) + regression tests — branch fix/dotenv-reconcile
T3 (S3,S4) gentle-ai stale refresh + PEW floating spec sh+ps1 — branch fix/gentleai-refresh-pew-floating
T4 (S6) VM136 + LXC verification, CI, GGA, merge PRs to dev

## Log
L1 User spec 2026-12-14 (full lifecycle brief, sections 1-15).
L2 Evidence: operator JSONL 20261214T103038Z — 11:10:11 gentle-ai registers pi-mcp-adapter; 11:10:14 dotenv backed_up+copied settings.json; 11:11:01 quality package_not_registered pi-mcp-adapter. gentle-ai 2.9.1 --version verified, configurator 10:38:29→11:10:04, gentle-pi 5.3.0 package-local binary verified separately.
L3 Upstream: gentle-ai adapter.go "pi-mcp-adapter is retired: Pi >= 0.99.0 ships built-in MCP support... Gentle AI therefore never installs the adapter and removes it wherever it finds it." Managed: gentle-pi, gentle-engram, pi-web-access, pi-btw. ProvisionEngramMCP prunes settings+npm manifest, migrates mcp-adapter.json→mcp.json, malformed JSON never overwritten.
L4 Upstream install.ps1: Windows binary distribution held (Authenticode); go-install only, major-derived module path from latest tag, never @latest; GOBIN→PATH.
L5 pi-dotenv settings (22 pkgs): no pi-mcp-adapter; gentle-pi/gentle-engram/pi-btw floating; PEW floating; git branch pins + one commit pin. setup_env.sh sync_pi rsyncs allowlist overwriting settings.json wholesale (same destructive class on Linux).
L6 #235 OPEN (scope specified full-file copy; PR #237 implemented it) — reconciliation supersedes that scope; amend via comment on lifecycle tickets.
