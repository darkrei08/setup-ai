#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-dotenv-settings.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

extract_function() {
    local name="$1"
    awk -v name="${name}" '
        $0 ~ "^" name "\\(\\) \\{" { capture = 1 }
        capture {
            line = $0
            opens = gsub(/\{/, "", line)
            closes = gsub(/\}/, "", line)
            depth += opens - closes
            print
            if (depth == 0) exit
        }
    ' "${ROOT}/setup-ai.sh"
}

eval "$(extract_function seed_dotenv_pi_settings)"

log_file="${TEST_DIR}/log"
log_event() { printf '%s|%s|%s|%s\n' "$1" "$3" "$5" "${6:-}" >>"${log_file}"; }

template="${TEST_DIR}/template.json"
cat >"${template}" <<'JSON'
{
  "defaultProvider": "cliproxyapi",
  "defaultModel": "gpt-5.6-luna",
  "defaultTools": ["+tool_search"],
  "enabledModels": ["cliproxyapi/gpt-5.6-luna"],
  "compaction": { "enabled": true, "reserveTokens": 16384 },
  "packages": ["npm:template-package"]
}
JSON

# Fresh profile: gentle-ai's registration created a settings file with packages
# only, so the template defaults must be merged without replacing live values.
fresh="${TEST_DIR}/fresh.json"
cat >"${fresh}" <<'JSON'
{
  "lastChangelogVersion": "1.7.0",
  "packages": ["npm:gentle-pi"]
}
JSON
seed_dotenv_pi_settings "${template}" "${fresh}" || fail "fresh settings merge failed"
node -e '
  const fs = require("node:fs");
  const settings = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  for (const key of ["defaultProvider", "defaultModel", "defaultTools", "enabledModels", "compaction"]) {
    if (!(key in settings)) throw new Error("missing template default: " + key);
  }
  if (settings.lastChangelogVersion !== "1.7.0") throw new Error("live metadata was overwritten");
  if (JSON.stringify(settings.packages) !== JSON.stringify(["npm:gentle-pi"])) {
    throw new Error("live packages were overwritten");
  }
' "${fresh}" || fail "fresh settings lost values"

# Partial profile: existing values win, but missing defaults are added.
partial="${TEST_DIR}/partial.json"
cat >"${partial}" <<'JSON'
{
  "defaultProvider": "user-provider",
  "defaultModel": "user-model",
  "packages": ["npm:user-package"]
}
JSON
seed_dotenv_pi_settings "${template}" "${partial}" || fail "partial settings merge failed"
node -e '
  const fs = require("node:fs");
  const settings = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  if (settings.defaultProvider !== "user-provider") throw new Error("defaultProvider was overwritten");
  if (settings.defaultModel !== "user-model") throw new Error("defaultModel was overwritten");
  for (const key of ["defaultTools", "enabledModels", "compaction"]) {
    if (!(key in settings)) throw new Error("missing template default: " + key);
  }
  if (JSON.stringify(settings.packages) !== JSON.stringify(["npm:user-package"])) {
    throw new Error("live packages were overwritten");
  }
' "${partial}" || fail "partial settings lost values"
after="$(cat "${partial}")"
seed_dotenv_pi_settings "${template}" "${partial}" || fail "idempotent merge failed"
[[ "$(cat "${partial}")" == "${after}" ]] || fail "second merge changed the profile"

# A missing template is a warning, not a failure.
: >"${log_file}"
seed_dotenv_pi_settings "${TEST_DIR}/missing-template.json" "${fresh}" || fail "missing template failed the seed"
grep -q '^WARN|settings_template_missing|' "${log_file}" || fail "missing template was not logged"

# A host without node keeps `--only dotenv` working: warn and skip.
before="$(cat "${fresh}")"
: >"${log_file}"
( PATH=/nonexistent; seed_dotenv_pi_settings "${template}" "${fresh}" ) || fail "missing node failed the seed"
grep -q '^WARN|settings_seed_skipped|' "${log_file}" || fail "missing node was not logged"
[[ "$(cat "${fresh}")" == "${before}" ]] || fail "missing node modified the settings"

printf 'PASS: dotenv-settings-seed passed all checks\n'
