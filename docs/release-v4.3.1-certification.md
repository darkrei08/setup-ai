# v4.3.1 certification (Deliverable A, map #275)

Certification of the immutable `v4.3.1` tag (commit
`44ed8f761496884608f33457ccc0c821756088c2`) with the corrected test harness
from `dev` (PR #293/#294). The tag was not moved; the tagged product files
were exercised unmodified (`git diff` over `setup-ai.sh`, `setup-ai.ps1`,
`bin/`, `package.json` against the tag: empty — every change since the tag
is test/workflow/docs only).

## Artifact identity

| Check | Result |
| --- | --- |
| Local `npm pack` of the tag | 100 files, shasum `3498826e2983268a82ae514b9e6f92f411752b8f` |
| npm registry `dist.shasum` for 4.3.1 | identical |
| npm registry `gitHead` | `44ed8f761496884608f33457ccc0c821756088c2` (= tag target) |
| npm registry presence | `4.3.1` public, `latest` = 4.3.1, published 2026-12-14T19:52:27Z (owner approved the stage) |
| GitHub Release | `v4.3.1` published 2026-12-15 (publish workflow recovery dispatch after approval) |

## Runtime certification of the tagged product (corrected harness)

| Check | Result |
| --- | --- |
| Extracted tarball, `node bin/setup-ai.mjs --list` | exit 0, 4.3.1 module list (27 modules) |
| Extracted tarball, `--help` | exit 0 |
| Extracted tarball, `--dry-run --only ai-memory` (isolated HOME/log dir) | exit 0, plan-only, nothing written |
| Release gate on tagged tree | all bash/node steps pass; the two PowerShell-runtime steps and `pi-ownership` timed out on the degraded dev host (host pwsh runtime hangs beyond `--version`; unrelated to product code) |
| Same PowerShell suites in the PowerShell container | PASS (parse, gentle-ai resolver, PEW policy, Engram/MCP gate, dotenv sync) |
| Full 7-row container matrix on tagged tree + corrected harness | exit 0, every row 0 (node:22-bookworm, debian:13, ubuntu:24.04, archlinux, fedora, opensuse/leap, PowerShell LTS Ubuntu) |
| Native CI on the tag commit (run 49359492299) | gate success, windows-latest success, macos-latest success; containers failure (harness defects fixed by PR #294, see below) |

## Defect classification

- **Product defects in 4.3.1: none found.** The installer scripts shipped
  in the tag pass the corrected harness and the full container matrix.
- **Test-harness defects (fixed after the tag, PR #293/#294):**
  `tests/configurator-retry-check.sh` died on unbound `GENTLE_AI_REF` /
  missing extracted helpers; `tests/powershell-dotenv-workflows.ps1` called
  `Sync-PiWorkflowRegistrationPolicy` without extracting it. Both made the
  7-row matrix red at tag time. The matrix also shared stdin with its
  gates, which could report a false green; fixed by passing the gate list
  as a mounted file with `/dev/null` stdin per gate.
- **Environment failures:** local host pwsh runtime hang and a
  `pi-ownership` timeout under host load (both pass in containers/CI).
- **Missing runtime evidence (unchanged):** a complete Windows
  installation on VM136 is **NOT RUN** (sshd stopped, non-elevated
  console; operator action: `Start-Service sshd` from an elevated
  PowerShell). Native Windows CI covers parse/runtime suites and WinGet
  base packages, not a full VM installation.

## Verdict

The staged artifact was safe to approve: the exact bytes the owner
approved are the bytes certified above. No substantive product defect
justifies rejecting or superseding v4.3.1.
