#!/usr/bin/env bash
# SEC-07: ps1 must save/restore prior GITHUB_TOKEN/GH_TOKEN around configurator (bash parity).
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "${ROOT}"
ps1=setup-ai.ps1
fail() { printf 'FAIL sec07: %s\n' "$1" >&2; exit 1; }
grep -qF 'hadPrevGithubToken' "${ps1}" || fail 'missing GITHUB_TOKEN save'
grep -qF 'prevGithubToken' "${ps1}" || fail 'missing GITHUB_TOKEN prev var'
grep -qF 'hadPrevGhToken' "${ps1}" || fail 'missing GH_TOKEN save'
grep -qF 'prevGhToken' "${ps1}" || fail 'missing GH_TOKEN prev var'
grep -qF 'Remove-Item Env:GITHUB_TOKEN' "${ps1}" || fail 'missing GITHUB_TOKEN remove'
grep -qF 'Remove-Item Env:GH_TOKEN' "${ps1}" || fail 'missing GH_TOKEN remove'
# shellcheck disable=SC2016
grep -qF '$env:GITHUB_TOKEN = $prevGithubToken' "${ps1}" || fail 'missing GITHUB_TOKEN restore'
# shellcheck disable=SC2016
grep -qF '$env:GH_TOKEN = $prevGhToken' "${ps1}" || fail 'missing GH_TOKEN restore'
# shellcheck disable=SC2016 # literal ps1 tokens
if grep -qF '$ghToken' "${ps1}" && ! awk '/ghToken = Get-GitHubToken/{s=NR} /configuratorOutput/{c=NR} END{exit !(s && c && s<c)}' "${ps1}"; then fail 'save ordering wrong'; fi
printf 'sec07 token restore OK\n'
