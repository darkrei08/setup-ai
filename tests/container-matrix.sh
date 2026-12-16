#!/usr/bin/env bash
# Container matrix for the setup-ai scripts: the same gates on every distribution
# family the installer claims, plus the PowerShell parse check in a container.
#
# The repository is copied into a writable directory inside the container because
# sourcing setup-ai.sh writes its logs next to the script, so a read-only mount
# fails for the wrong reason. Images are pulled, used with --rm, and nothing is
# left behind. macOS and Windows are not containerizable here: a Linux Docker host
# cannot run a Windows container, and there is no macOS container at all.
#
# Each row reports the image digest, the failing gate, its exit code, the duration
# and the tail of the failure, so a red row names its own cause instead of printing
# a table of codes. Gates never print secrets: the suites use synthetic fixtures.
set -uo pipefail
REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
FAILED_ROWS=0
FAILURE_TAIL_LINES="${FAILURE_TAIL_LINES:-30}"
# Optional ROWS=<substring> limits the matrix to matching images, for local
# iteration on one distribution. CI leaves it empty and runs every row.
ROWS="${ROWS:-}"
ROW_FMT='%-46s %-38s %-8s %-6s %s\n'

printf "$ROW_FMT" "IMAGE" "GATE" "DIGEST" "EXIT" "SECONDS"
printf '%s\n' "--------------------------------------------------------------------------------------------------------------"

image_digest() {
  docker image inspect --format '{{if .RepoDigests}}{{index .RepoDigests 0}}{{else}}{{.Id}}{{end}}' "$1" 2>/dev/null \
    || printf 'unknown'
}

run() { # image, label, prelude, gate-command...
  local img="$1" label="$2" prelude="$3"
  shift 3
  if [[ -n "${ROWS}" && "${img}" != *"${ROWS}"* ]]; then return 0; fi
  local started rc out digest short_digest pull_rc=0

  # The pull is bounded and never ignored: an unbounded pull hangs the matrix with
  # no failed row, and a failed or timed-out pull must not let a stale cached image
  # count as a green gate. Both cases fail the row, with digest, duration and cause.
  local pull_started=$SECONDS pull_out=""
  pull_out="$(timeout 600 docker pull -q "$img" 2>&1)" || pull_rc=$?
  if (( pull_rc != 0 )); then
    (( FAILED_ROWS += 1 ))
    digest="$(image_digest "$img")"
    short_digest="${digest##*@}"
    short_digest="${short_digest#sha256:}"
    short_digest="${short_digest:0:12}"
    [[ "$digest" == "unknown" ]] && short_digest="none"
    printf "$ROW_FMT" "$img" "$label" "$short_digest" "$pull_rc" "$(( SECONDS - pull_started ))"
    printf '    failing gate: image pull failed (docker pull rc=%s); refusing to run against a possibly stale cached image\n' "$pull_rc"
    printf '    image: %s\n' "$img"
    printf '    pull output (last %s lines):\n' "$FAILURE_TAIL_LINES"
    printf '%s\n' "$pull_out" | tail -n "$FAILURE_TAIL_LINES" | sed 's/^/    | /'
    return 0
  fi

  digest="$(image_digest "$img")"
  short_digest="${digest##*@}"
  short_digest="${short_digest#sha256:}"
  short_digest="${short_digest:0:12}"

  started=$SECONDS
  # The gate list travels as a file, not as an environment blob or a loop stdin:
  # a child that inherits a shared descriptor (script(1), an installer prompt) can
  # consume it, and the row then reports success without running the rest.
  local gates_file
  gates_file="$(mktemp)"
  printf '%s\n' "$@" > "$gates_file"
  out="$(timeout 1800 docker run --rm -v "${REPO}":/repo:ro -v "${gates_file}":/gates:ro \
    -e GATE_PRELUDE="${prelude}" "$img" bash -lc '
      set -uo pipefail
      setup_rc=0
      cp -r /repo /work || setup_rc=$?
      if (( setup_rc == 0 )); then cd /work || setup_rc=$?; fi
      if (( setup_rc != 0 )); then printf ":: SETUP FAILED (%s): copy the repository into /work\n" "${setup_rc}"; exit "${setup_rc}"; fi
      if [[ -n "${GATE_PRELUDE}" ]]; then
        prelude_rc=0
        bash -c "${GATE_PRELUDE}" </dev/null || prelude_rc=$?
        if (( prelude_rc != 0 )); then printf ":: PRELUDE FAILED (%s): %s\n" "${prelude_rc}" "${GATE_PRELUDE}"; exit "${prelude_rc}"; fi
      fi
      gates=()
      while IFS= read -r line; do gates+=("${line}"); done < /gates
      for gate in "${gates[@]}"; do
        [[ -z "${gate}" ]] && continue
        printf ":: gate: %s\n" "${gate}"
        gate_rc=0
        bash -c "${gate}" </dev/null || gate_rc=$?
        if (( gate_rc != 0 )); then printf ":: GATE FAILED (%s): %s\n" "${gate_rc}" "${gate}"; exit "${gate_rc}"; fi
      done
    ' 2>&1)"
  rc=$?
  rm -f -- "$gates_file"

  printf "$ROW_FMT" "$img" "$label" "$short_digest" "$rc" "$(( SECONDS - started ))"
  if (( rc != 0 )); then
    (( FAILED_ROWS += 1 ))
    local failed_gate
    failed_gate="$(printf '%s\n' "$out" | sed -n -e 's/^:: GATE FAILED ([0-9]*): //p' -e 's/^:: PRELUDE FAILED ([0-9]*): //p' -e 's/^:: SETUP FAILED ([0-9]*): //p' | tail -1)"
    if [[ -z "$failed_gate" ]]; then
      # A timeout or kill never prints a failure marker; the last gate that
      # started is the one that was running, so name it rather than 'unknown'.
      failed_gate="$(printf '%s\n' "$out" | sed -n 's/^:: gate: //p' | tail -1)"
      [[ -n "$failed_gate" ]] && failed_gate="${failed_gate} (last gate started; the container ended mid-gate, e.g. timeout)"
    fi
    printf '    failing gate: %s\n' "${failed_gate:-unknown (container failed before the first gate)}"
    printf '    image: %s\n' "$img"
    printf '    digest: %s\n' "$digest"
    printf '    exit code: %s\n' "$rc"
    printf '    last %s lines:\n' "$FAILURE_TAIL_LINES"
    printf '%s\n' "$out" | tail -n "$FAILURE_TAIL_LINES" | sed 's/^/    | /'
  fi
}

# shellcheck disable=SC2016 # deferred command run later inside the container; vars expand there
AI_MEMORY_DRY_RUN='aimem_prefix="$(mktemp -d)" && trap '\''rm -rf -- "${aimem_prefix}"'\'' EXIT && AIMEM_PREFIX="${aimem_prefix}" bash setup-ai.sh --dry-run --only ai-memory >/dev/null'
BASH_GATES=(
  "bash -n setup-ai.sh"
  "bash tests/version-parity.sh >/dev/null"
  "bash tests/gentle-ai-cli-resolution.sh >/dev/null"
  "bash tests/dotenv-platform-boundary.sh >/dev/null"
  "bash tests/dotenv-workflows-link.sh >/dev/null"
  "bash tests/opencode-postinstall.sh >/dev/null"
  "bash tests/configurator-retry-check.sh >/dev/null"
  "bash tests/cliproxyapi-compose.sh >/dev/null"
  "bash tests/module-resilience.sh >/dev/null"
  "bash tests/legacy-rotator-uninstall.sh >/dev/null"
  "bash tests/llmlingua-venv.sh >/dev/null"
  "${AI_MEMORY_DRY_RUN}"
)
NODE_GATES=(
  "${BASH_GATES[@]}"
  "bash tests/pi-ownership.sh >/dev/null"
  "bash tests/skills-registry.sh >/dev/null"
  "node bin/setup-ai.mjs --list >/dev/null"
  "bash tests/jsonl-schema.sh >/dev/null"
  "bash tests/pi-startup-check.sh >/dev/null"
)
PWSH_GATES=(
  'pwsh -NoProfile -Command "$null=[ScriptBlock]::Create((Get-Content -Raw /work/setup-ai.ps1)); \"parse ok\""'
  "pwsh -NoProfile -File tests/cliproxyapi-compose.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-uninstall-inventory.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-dotenv-workflows.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-keyboard-layouts.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-node-minimum.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-session-path.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-skill-arguments.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-user-path.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-gentle-ai-profile.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-run-summary.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/powershell-dotenv-config-sync.ps1 >/dev/null"
  "pwsh -NoProfile -File tests/rotator-task-receipts.ps1 >/dev/null"
)

run node:22-bookworm      "bash gates + node launcher + jsonl" "" "${NODE_GATES[@]}"
run debian:13             "bash gates"                          "" "${BASH_GATES[@]}"
run ubuntu:24.04          "bash gates"                          "" "${BASH_GATES[@]}"
run archlinux:latest      "bash gates"                          "" "${BASH_GATES[@]}"
run fedora:latest         "bash gates (util-linux-script)" 'dnf install -y -q util-linux-script >/dev/null 2>&1' "${BASH_GATES[@]}"
run opensuse/leap:latest  "bash gates"                          "" "${BASH_GATES[@]}"
run mcr.microsoft.com/powershell:lts-ubuntu-22.04 "pwsh parse + lifecycle tests" "" "${PWSH_GATES[@]}"

echo
echo "Not containerizable here: Windows (no Windows container on a Linux host) and macOS (no container image)."
echo "The live winget path is therefore pending on a Windows host, as recorded in the pull requests."

if (( FAILED_ROWS != 0 )); then exit 1; fi
