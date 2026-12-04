# Fedora/RHEL dotenv boundary review

Date: 2026-12-04

## Scope

Reviewed the uncommitted dotenv platform-boundary change only. The committed launcher TUI change on the branch was not modified.

## Outcome

The Bash boundary correctly returns success with a WARN before cloning or invoking upstream dotenv when Linux resolves to a package manager other than `apt-get` or `pacman`. PowerShell remains Windows-only for dotenv, and the Bash, PowerShell, and Node module registries remain aligned.

One concrete coverage gap was fixed: the new test covered only Fedora/RHEL `dnf` skips. It now also covers `zypper` and proves that Debian/Ubuntu `apt-get` and Arch `pacman` still reach the upstream dotenv path.

## Verification

- `bash tests/dotenv-platform-boundary.sh`
- `shellcheck tests/dotenv-platform-boundary.sh`
- `bash -n setup-ai.sh`
- `bash tests/agent-install-parity.sh`
- PowerShell parse check
- `npm test`
- `git diff --check`
- `bash tests/container-matrix.sh`
- Dry-run entrypoint checks on `debian:13`, `archlinux:latest`, `fedora:latest`, `rockylinux:9`, and `opensuse/leap:latest`

Native Windows and macOS runtime checks were not available on this Linux host.
