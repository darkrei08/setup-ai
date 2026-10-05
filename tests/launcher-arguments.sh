#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

for args in "--all --only" "--only="; do
    read -r -a argv <<< "${args}"
    set +e
    output=$(node "${ROOT}/bin/setup-ai.mjs" "${argv[@]}" 2>&1)
    rc=$?
    set -e
    [[ "${rc}" -eq 2 ]] || { printf 'FAIL: %s exited %s\n' "${args}" "${rc}" >&2; exit 1; }
    grep -Fq -- '--only requires a non-empty comma-separated module list.' <<<"${output}" || {
        printf 'FAIL: %s did not reject the empty --only value\n' "${args}" >&2
        exit 1
    }
done

printf 'PASS: launcher rejects an empty --only value before --all dispatch\n'
