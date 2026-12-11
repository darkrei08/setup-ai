#!/usr/bin/env bash
# Behavioral checks for the optional CLIProxyAPI + Keeper Compose module.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/setup-ai-cliproxyapi.XXXXXXXX")"
trap 'rm -rf -- "${TEST_DIR}"' EXIT

function_source="$(sed -n '/^mod_cliproxyapi() {/,/^}/p' "${ROOT}/setup-ai.sh")"
capture_source="$(sed -n '/^capture_cmd() {/,/^}/p' "${ROOT}/setup-ai.sh")"
[[ -n "${function_source}" && -n "${capture_source}" ]] || { echo 'FAIL: required setup-ai function is missing' >&2; exit 1; }
eval "${function_source}"
eval "${capture_source}"

DRY_RUN=0
SCRIPT_DIR="${ROOT}"
CLIPROXYAPI_DIR="${TEST_DIR}/stack"
POST_INSTALL_ACTIONS=()
HUMAN_LOG="${TEST_DIR}/human.log"
DOCKER_CALLS="${TEST_DIR}/docker.calls"
RUN_STEPS="${TEST_DIR}/run.steps"
TMP_DIR="${TEST_DIR}/tmp"
VERBOSE=0
RUNNING_SERVICES=""
FAIL_CONFIG_GREP=0
mkdir -p "${TEST_DIR}/bin" "${CLIPROXYAPI_DIR}" "${TMP_DIR}"
: > "${DOCKER_CALLS}"
cat > "${TEST_DIR}/bin/docker" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${DOCKER_CALLS}"
if [[ "$*" == *"ps --status running --services" ]]; then
    printf '%s\n' "${RUNNING_SERVICES}"
elif [[ "$*" == *"ps -a -q" ]]; then
    printf '%s' "${PROJECT_IDS}"
elif [[ "$1" == inspect ]]; then
    printf '%s\n' "${WORKING_DIRS}"
fi
SH
chmod +x "${TEST_DIR}/bin/docker"
PATH="${TEST_DIR}/bin:${PATH}"
PROJECT_IDS=""
WORKING_DIRS=""
export PATH DOCKER_CALLS RUNNING_SERVICES PROJECT_IDS WORKING_DIRS

section() { :; }
grep() {
    if [[ "${FAIL_CONFIG_GREP}" == 1 && "${1:-}" == -Eq ]]; then return 2; fi
    command grep "$@"
}
log_event() { printf '%s|%s|%s\n' "$2" "$3" "$4" >> "${HUMAN_LOG}"; }
dry_run_note() { log_event INFO "$1" dry_run_note "$2"; }
record_step() { :; }
run_cmd() {
    local phase="$1" step=run; shift
    if [[ "${1:-}" == --verify ]]; then step=verify; shift; fi
    printf '%s|%s|%s\n' "${phase}" "${step}" "$*" >> "${RUN_STEPS}"
    "${@}"
}

# An empty directory is seeded with local example templates: placeholders, private modes,
# no Docker invocation, and a second run never overwrites what the user edited.
mod_cliproxyapi
[[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: Docker ran without a configured stack' >&2; exit 1; }
grep -q 'configuration_seeded' "${HUMAN_LOG}" || { echo 'FAIL: seeding was not logged' >&2; exit 1; }
for f in docker-compose.yml config.yaml keeper.env; do
    [[ -f "${CLIPROXYAPI_DIR}/${f}" ]] || { echo "FAIL: ${f} was not seeded" >&2; exit 1; }
done
command grep -q 'REPLACE_WITH' "${CLIPROXYAPI_DIR}/config.yaml" "${CLIPROXYAPI_DIR}/keeper.env" || { echo 'FAIL: seeded files lost their placeholders' >&2; exit 1; }
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*)
        # NTFS has ACLs, not Unix modes, so chmod 600 still reads back 644 here.
        echo 'SKIP: private file mode is emulated on Windows (the PowerShell path covers ACLs)'
        ;;
    *)
        [[ "$(stat -c %a "${CLIPROXYAPI_DIR}/config.yaml" 2>/dev/null || stat -f %Lp "${CLIPROXYAPI_DIR}/config.yaml")" == 600 ]] || { echo 'FAIL: seeded config is not private' >&2; exit 1; }
        ;;
esac
printf 'edited\n' > "${CLIPROXYAPI_DIR}/config.yaml"
: > "${HUMAN_LOG}"
mod_cliproxyapi
[[ "$(cat "${CLIPROXYAPI_DIR}/config.yaml")" == edited ]] || { echo 'FAIL: seeding overwrote a user file' >&2; exit 1; }
if grep -q 'configuration_seeded' "${HUMAN_LOG}"; then echo 'FAIL: nothing was missing but seeding ran' >&2; exit 1; fi
rm -f "${CLIPROXYAPI_DIR}"/*
: > "${DOCKER_CALLS}"

# The Git-backed layout is selectable and seeds a single .env with placeholders.
CLIPROXYAPI_STORAGE=gitstore mod_cliproxyapi
command grep -q 'YOUR_USER' "${CLIPROXYAPI_DIR}/.env" || { echo 'FAIL: gitstore .env was not seeded' >&2; exit 1; }
[[ ! -e "${CLIPROXYAPI_DIR}/config.yaml" ]] || { echo 'FAIL: gitstore seeded local files' >&2; exit 1; }
[[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: Docker ran for a seeded gitstore layout' >&2; exit 1; }
# A directory that only has .env is detected as gitstore without any variable.
: > "${HUMAN_LOG}"
mod_cliproxyapi
[[ ! -e "${CLIPROXYAPI_DIR}/config.yaml" ]] || { echo 'FAIL: .env-only directory was treated as local' >&2; exit 1; }
# Placeholders in the other layout's files still block start: the compose file may mount them.
printf 'GITSTORE_GIT_URL=private\n' > "${CLIPROXYAPI_DIR}/.env"
printf 'api-keys: [REPLACE_WITH_A_LONG_RANDOM_CLIENT_KEY]\n' > "${CLIPROXYAPI_DIR}/config.yaml"
: > "${DOCKER_CALLS}"
CLIPROXYAPI_STORAGE=gitstore mod_cliproxyapi
if grep -q 'up -d' "${DOCKER_CALLS}"; then echo 'FAIL: stack started with placeholders in the other layout' >&2; exit 1; fi
rm -f "${CLIPROXYAPI_DIR}/config.yaml"
rm -f "${CLIPROXYAPI_DIR}/.env" "${CLIPROXYAPI_DIR}/docker-compose.yml"
if CLIPROXYAPI_STORAGE=bogus mod_cliproxyapi; then echo 'FAIL: invalid storage was accepted' >&2; exit 1; fi
grep -q 'storage_invalid' "${HUMAN_LOG}" || { echo 'FAIL: invalid storage was not logged' >&2; exit 1; }
: > "${DOCKER_CALLS}"

# A directory where a required regular file belongs blocks start before Compose runs.
for layout_case in local:config.yaml local:docker-compose.yml gitstore:.env; do
    rm -rf "${CLIPROXYAPI_DIR}"; mkdir -p "${CLIPROXYAPI_DIR}"
    for f in docker-compose.yml config.yaml keeper.env .env; do printf 'private=1\n' > "${CLIPROXYAPI_DIR}/${f}"; done
    rm -f "${CLIPROXYAPI_DIR}/${layout_case#*:}"; mkdir "${CLIPROXYAPI_DIR}/${layout_case#*:}"
    : > "${DOCKER_CALLS}"; : > "${HUMAN_LOG}"
    if CLIPROXYAPI_STORAGE="${layout_case%%:*}" mod_cliproxyapi; then echo "FAIL: directory at ${layout_case#*:} was accepted" >&2; exit 1; fi
    if grep -q 'up -d' "${DOCKER_CALLS}"; then echo "FAIL: Compose up ran with a directory at ${layout_case#*:}" >&2; exit 1; fi
    grep -q 'config_not_file' "${HUMAN_LOG}" || { echo 'FAIL: non-file config was not logged' >&2; exit 1; }
done
rm -rf "${CLIPROXYAPI_DIR}"; mkdir -p "${CLIPROXYAPI_DIR}"
: > "${DOCKER_CALLS}"

# Dry-run must not invoke Docker, even when configuration files are present.
cat > "${CLIPROXYAPI_DIR}/docker-compose.yml" <<'EOF'
services: {}
EOF
printf 'api-keys: [private]\nremote-management: {secret-key: private}\n' > "${CLIPROXYAPI_DIR}/config.yaml"
printf 'CPA_MANAGEMENT_KEY=private\nLOGIN_PASSWORD=private\n' > "${CLIPROXYAPI_DIR}/keeper.env"
DRY_RUN=1
mod_cliproxyapi
[[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: dry-run invoked Docker' >&2; exit 1; }

# A configured normal run validates, starts, and reads back the exact Compose project.
DRY_RUN=0
: > "${RUN_STEPS}"
RUNNING_SERVICES=$'cli-proxy-api\ncpa-usage-keeper'
mod_cliproxyapi
expected="${TEST_DIR}/expected.calls"
printf 'compose version\ncompose --project-directory %s -f %s config -q\ncompose --project-directory %s -f %s ps -a -q\ncompose --project-directory %s -f %s up -d\ncompose --project-directory %s -f %s ps --status running --services\n' \
    "${CLIPROXYAPI_DIR}" "${CLIPROXYAPI_DIR}/docker-compose.yml" \
    "${CLIPROXYAPI_DIR}" "${CLIPROXYAPI_DIR}/docker-compose.yml" \
    "${CLIPROXYAPI_DIR}" "${CLIPROXYAPI_DIR}/docker-compose.yml" \
    "${CLIPROXYAPI_DIR}" "${CLIPROXYAPI_DIR}/docker-compose.yml" > "${expected}"
[[ "$(<"${expected}")" == "$(<"${DOCKER_CALLS}")" ]] || { echo 'FAIL: Docker Compose call sequence differs' >&2; exit 1; }
printf 'cliproxyapi|run|docker compose --project-directory %s -f %s config -q\ncliproxyapi|run|docker compose --project-directory %s -f %s up -d\n' \
    "${CLIPROXYAPI_DIR}" "${CLIPROXYAPI_DIR}/docker-compose.yml" \
    "${CLIPROXYAPI_DIR}" "${CLIPROXYAPI_DIR}/docker-compose.yml" > "${TEST_DIR}/expected.steps"
[[ "$(<"${TEST_DIR}/expected.steps")" == "$(<"${RUN_STEPS}")" ]] || { echo 'FAIL: setup-ai run steps differ' >&2; exit 1; }

# Containers of the same project name started from another directory are not ours.
PROJECT_IDS="abc123"
WORKING_DIRS="/elsewhere/cliproxyapi"
: > "${DOCKER_CALLS}"
: > "${HUMAN_LOG}"
if mod_cliproxyapi; then
    echo 'FAIL: foreign Compose project was not refused' >&2
    exit 1
fi
grep -q 'project_conflict' "${HUMAN_LOG}" || { echo 'FAIL: project conflict was not logged' >&2; exit 1; }
if grep -q 'up -d' "${DOCKER_CALLS}"; then
    echo 'FAIL: Compose up ran against a foreign project' >&2
    exit 1
fi
# Our own containers (same working dir) are updated normally.
WORKING_DIRS="${CLIPROXYAPI_DIR}"
RUNNING_SERVICES=$'cli-proxy-api\ncpa-usage-keeper'
: > "${HUMAN_LOG}"
mod_cliproxyapi || { echo 'FAIL: own Compose project was refused' >&2; exit 1; }
# The same directory spelled with duplicate slashes is still ours (Docker
# reports the directory as typed; macOS runners hand us // segments).
WORKING_DIRS="${CLIPROXYAPI_DIR}//"
: > "${HUMAN_LOG}"
mod_cliproxyapi || { echo 'FAIL: own Compose project with duplicate slashes was refused' >&2; exit 1; }
PROJECT_IDS=""
WORKING_DIRS=""

# Compose can exit successfully when one service is stopped.
: > "${HUMAN_LOG}"
RUNNING_SERVICES="cli-proxy-api"
if mod_cliproxyapi; then
    echo 'FAIL: stopped services were reported as running' >&2
    exit 1
fi
grep -q 'stack_not_running' "${HUMAN_LOG}" || { echo 'FAIL: stopped services were not reported' >&2; exit 1; }
if grep -q 'stack_started' "${HUMAN_LOG}"; then
    echo 'FAIL: stopped services were reported as started' >&2
    exit 1
fi

# Operational config-read failures abort before Compose starts.
FAIL_CONFIG_GREP=1
: > "${DOCKER_CALLS}"
: > "${HUMAN_LOG}"
if mod_cliproxyapi; then
    echo 'FAIL: configuration read failure was ignored' >&2
    exit 1
fi
grep -q 'configuration_check_failed' "${HUMAN_LOG}" || { echo 'FAIL: configuration read failure was not logged' >&2; exit 1; }
if grep -Eq 'config -q|up -d' "${DOCKER_CALLS}"; then
    echo 'FAIL: Compose started after a configuration read failure' >&2
    exit 1
fi
FAIL_CONFIG_GREP=0

# Docker availability is reported before credential placeholders, matching PowerShell.
printf 'api-keys: [REPLACE_WITH_PRIVATE_KEY]\n' > "${CLIPROXYAPI_DIR}/config.yaml"
mv "${TEST_DIR}/bin/docker" "${TEST_DIR}/bin/docker.disabled"
: > "${DOCKER_CALLS}"
: > "${HUMAN_LOG}"
SAFE_PATH="${PATH}"
PATH="${TEST_DIR}/empty-path"
mod_cliproxyapi
PATH="${SAFE_PATH}"
[[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: Docker was invoked when unavailable' >&2; exit 1; }
grep -q 'docker_missing' "${HUMAN_LOG}" || { echo 'FAIL: missing Docker was not logged' >&2; exit 1; }
if grep -q 'configuration_placeholder' "${HUMAN_LOG}"; then
    echo 'FAIL: Bash placeholder check ran before the Docker prerequisite check' >&2
    exit 1
fi
if grep -q 'stack_started' "${HUMAN_LOG}"; then
    echo 'FAIL: missing Docker was reported as a started stack' >&2
    exit 1
fi
printf 'PASS: configured, missing-config, and dry-run Compose behavior\n'

# --- CLIPROXYAPI_MODE -------------------------------------------------------
# The default is the local stack; the other two modes must never touch Docker or
# seed templates, and remote mode only rewrites baseUrl in the Pi provider file.
PI_AGENT_DIR="${TEST_DIR}/pi-agent"
mkdir -p "${PI_AGENT_DIR}"
rm -rf "${CLIPROXYAPI_DIR}"; mkdir -p "${CLIPROXYAPI_DIR}"
: > "${DOCKER_CALLS}"; : > "${HUMAN_LOG}"
CLIPROXYAPI_MODE=disabled mod_cliproxyapi || { echo 'FAIL: disabled mode failed' >&2; exit 1; }
grep -q 'module_disabled' "${HUMAN_LOG}" || { echo 'FAIL: disabled mode was not logged' >&2; exit 1; }
# Glob instead of find: minimal container images (opensuse/leap) may not ship findutils (#193).
seeded=""
for entry in "${CLIPROXYAPI_DIR}"/* "${CLIPROXYAPI_DIR}"/.[!.]* "${CLIPROXYAPI_DIR}"/..?*; do
    if [[ -e "${entry}" || -L "${entry}" ]]; then seeded="${entry}"; break; fi
done
[[ -z "${seeded}" ]] || { echo 'FAIL: disabled mode seeded files' >&2; exit 1; }
[[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: disabled mode invoked Docker' >&2; exit 1; }

if CLIPROXYAPI_MODE=bogus mod_cliproxyapi; then echo 'FAIL: invalid mode was accepted' >&2; exit 1; fi
grep -q 'mode_invalid' "${HUMAN_LOG}" || { echo 'FAIL: invalid mode was not logged' >&2; exit 1; }

if CLIPROXYAPI_MODE=remote mod_cliproxyapi; then echo 'FAIL: remote mode without a URL was accepted' >&2; exit 1; fi
grep -q 'remote_url_missing' "${HUMAN_LOG}" || { echo 'FAIL: missing remote URL was not logged' >&2; exit 1; }

# No provider file: warn, propose the content, install nothing.
: > "${HUMAN_LOG}"
CLIPROXYAPI_MODE=remote CLIPROXYAPI_BASE_URL='http://10.0.0.5:8317' mod_cliproxyapi || { echo 'FAIL: remote mode without the client file failed' >&2; exit 1; }
grep -q 'client_config_missing' "${HUMAN_LOG}" || { echo 'FAIL: missing client file was not logged' >&2; exit 1; }
[[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: remote mode invoked Docker' >&2; exit 1; }

# The JSON edit needs node (the installer's own JSON runtime); the other container
# rows have no node, so they skip these fixtures and the node row covers them.
if ! command -v node >/dev/null 2>&1; then
    echo 'SKIP: remote JSON fixtures need node (covered by the node:22-bookworm row)'
else
    client="${PI_AGENT_DIR}/cliproxyapi.json"
    assert_json() { # file, expression over c, message
        node -e 'const fs=require("node:fs");const c=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));if(!eval(process.argv[2]))process.exit(1)' "$1" "$2" || { echo "FAIL: $3" >&2; exit 1; }
    }
    run_remote() { CLIPROXYAPI_MODE=remote CLIPROXYAPI_BASE_URL="$1" mod_cliproxyapi; }
    file_mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
    no_temp() {
        local leftovers="" candidate
        for candidate in "$(dirname "$1")"/.*.tmp; do
            if [[ -e "${candidate}" || -L "${candidate}" ]]; then leftovers="${candidate}"; break; fi
        done
        [[ -z "${leftovers}" ]] || { echo "FAIL: temporary file left next to $1" >&2; exit 1; }
    }
    assert_mode() { # file, mode: NTFS does not keep Unix modes, so only assert them on Unix
        case "$(uname -s)" in
            MINGW* | MSYS* | CYGWIN*) return 0 ;;
        esac
        [[ "$(file_mode "$1")" == "$2" ]] || { echo "FAIL: $1 mode changed from $2" >&2; exit 1; }
    }

    # Formatted JSON: only baseUrl changes (normalized, trailing slash dropped), mode is kept.
    printf '{\n  "baseUrl": "http://127.0.0.1:8317",\n  "apiKey": "private-client-key",\n  "nested": {\n    "list": [1, {\n      "keep": true\n    }],\n    "value": "x\\"y"\n  }\n}\n' > "${client}"
    chmod 640 "${client}"
    : > "${HUMAN_LOG}"
    run_remote 'https://10.0.0.5:8317/' || { echo 'FAIL: remote mode failed' >&2; exit 1; }
    grep -q 'client_configured' "${HUMAN_LOG}" || { echo 'FAIL: remote configuration was not logged' >&2; exit 1; }
    assert_json "${client}" 'c.baseUrl==="https://10.0.0.5:8317"' 'baseUrl was not updated and normalized'
    assert_json "${client}" 'c.apiKey==="private-client-key"' 'apiKey changed'
    assert_json "${client}" 'c.nested.list[1].keep===true && c.nested.value==="x\"y"' 'unrelated values changed'
    assert_mode "${client}" 640
    [[ ! -s "${DOCKER_CALLS}" ]] || { echo 'FAIL: remote mode invoked Docker' >&2; exit 1; }
    no_temp "${client}"

    # Compact JSON stays compact, repeated runs are idempotent.
    printf '{"apiKey":"k","baseUrl":"http://127.0.0.1:8317"}' > "${client}"
    run_remote 'http://10.0.0.5:8317' || { echo 'FAIL: compact JSON failed' >&2; exit 1; }
    grep -q '^{"apiKey"' "${client}" || { echo 'FAIL: compact JSON was reformatted' >&2; exit 1; }
    first="$(cat "${client}")"
    run_remote 'http://10.0.0.5:8317' || { echo 'FAIL: repeated run failed' >&2; exit 1; }
    [[ "$(cat "${client}")" == "${first}" ]] || { echo 'FAIL: repeated run changed the file' >&2; exit 1; }

    # Every rejection leaves the file untouched.
    expect_reject() { # file-content, url, message
        printf '%s' "$1" > "${client}"
        local before
        before="$(cat "${client}")"
        if run_remote "$2"; then echo "FAIL: accepted $3" >&2; exit 1; fi
        [[ "$(cat "${client}")" == "$before" ]] || { echo "FAIL: $3 rewrote the file" >&2; exit 1; }
        no_temp "${client}"
    }
    expect_reject '{"baseUrl": ' 'http://10.0.0.5:8317' 'malformed JSON'
    expect_reject '{"apiKey": "k"}' 'http://10.0.0.5:8317' 'a file without baseUrl'
    expect_reject '{"baseUrl": "http://a", "apiKey": ""}' 'http://10.0.0.5:8317' 'an empty apiKey'
    expect_reject '{"baseUrl": "http://a", "apiKey": 42}' 'http://10.0.0.5:8317' 'a non-string apiKey'
    expect_reject '{"baseUrl": "http://a", "baseUrl": "http://b", "apiKey": "k"}' 'http://10.0.0.5:8317' 'duplicate baseUrl'
    expect_reject '{"apiKey": "k", "nested": {"baseUrl": "http://b"}}' 'http://10.0.0.5:8317' 'a nested baseUrl'
    expect_reject '{"baseUrl": "http://a", "apiKey": "k"}' 'ftp://10.0.0.5:8317' 'an ftp URL'
    expect_reject '{"baseUrl": "http://a", "apiKey": "k"}' 'http://user:pass@10.0.0.5:8317' 'a URL with credentials'
    expect_reject '{"baseUrl": "http://a", "apiKey": "k"}' 'http://10.0.0.5:8317/?x=1' 'a URL with a query'
    expect_reject '[1, 2]' 'http://10.0.0.5:8317' 'a JSON array'
    expect_reject '{"baseUrl":"http://a","apiKey":"k"}' 'http://10.attacker.example:8317' 'a hostname-prefix bypass'

    # SEC-08: plain http to a public host is rejected and leaves the file untouched.
    for pub in 'http://8.8.8.8:8317' 'http://example.com:8317' 'http://100.128.0.1:8317' 'http://172.32.0.1:8317' 'http://10.attacker.example:8317' 'http://localhost.attacker.example:8317' 'http://999.10.0.1:8317' 'http://010.0.0.1:8317'; do
        if run_remote "$pub"; then echo "FAIL: SEC-08 accepted public http $pub" >&2; exit 1; fi
    done
    # SEC-08: private/tailnet http and public https stay accepted.
    printf '%s' '{"baseUrl":"http://127.0.0.1:8317","apiKey":"k"}' > "${client}"
    for ok in 'http://127.0.0.1:8317' 'http://10.0.0.5:8317' 'http://100.95.65.95:8317' 'https://example.com:8317' 'http://[::1]:8317'; do
        run_remote "$ok" || { echo "FAIL: SEC-08 rejected $ok" >&2; exit 1; }
    done

    # An escaped spelling of a key is the same key: the duplicate check must decode it.
    expect_reject '{"\u0062aseUrl": "http://a", "baseUrl": "http://b", "apiKey": "k"}' 'http://10.0.0.5:8317' 'an escaped duplicate baseUrl'

    # A malformed file that contains a key must not print it in the diagnostic.
    printf '{"apiKey": "SENTINEL-SECRET-123", ' > "${client}"
    if leak_out="$(run_remote 'http://10.0.0.5:8317' 2>&1)"; then echo 'FAIL: malformed JSON was accepted' >&2; exit 1; fi
    [[ "${leak_out}" != *SENTINEL-SECRET-123* ]] || { echo 'FAIL: the apiKey leaked into the diagnostic' >&2; exit 1; }

    # The URL is validated before the informational paths (dry-run, missing file), like PowerShell.
    DRY_RUN=1
    if 
run_remote 'ftp://10.0.0.5:8317'; then DRY_RUN=0; echo 'FAIL: dry-run accepted an ftp URL' >&2; exit 1; fi
    DRY_RUN=0
    rm -f "${client}"
    if run_remote 'ftp://10.0.0.5:8317'; then echo 'FAIL: a missing file accepted an ftp URL' >&2; exit 1; fi

    # A read-only file is refused, not replaced through the directory.
    printf '{"baseUrl": "http://a", "apiKey": "k"}\n' > "${client}"
    chmod 400 "${client}"
    if run_remote 'http://10.0.0.5:8317'; then chmod 600 "${client}"; echo 'FAIL: read-only file was rewritten' >&2; exit 1; fi
    chmod 600 "${client}"
    assert_json "${client}" 'c.baseUrl==="http://a"' 'read-only file changed'

    # A symlinked configuration is updated through the link, and the link survives.
    # Git Bash on Windows without symlink privilege silently copies instead of
    # linking; there the link premise cannot be established, so skip honestly
    # (the PowerShell path covers link behavior on Windows).
    mkdir -p "${TEST_DIR}/dotenv"; printf '{"baseUrl": "http://a", "apiKey": "k"}\n' > "${TEST_DIR}/dotenv/cliproxyapi.json"
    ln -sf "${TEST_DIR}/dotenv/cliproxyapi.json" "${client}"
    if [[ -L "${client}" ]]; then
        run_remote 'http://10.0.0.5:8317' || { echo 'FAIL: symlinked file failed' >&2; exit 1; }
        [[ -L "${client}" ]] || { echo 'FAIL: the symlink was replaced' >&2; exit 1; }
        assert_json "${TEST_DIR}/dotenv/cliproxyapi.json" 'c.baseUrl==="http://10.0.0.5:8317"' 'the symlink target was not updated'
    else
        case "$(uname -s 2>/dev/null)" in
            MSYS*|CYGWIN*|MINGW*)
                echo 'SKIP: symlink not created on this Windows host (no symlink privilege); target-update assertion skipped' >&2
                ;;
            *)
                echo 'FAIL: the symlink was replaced' >&2; exit 1
                ;;
        esac
    fi

    # Custom PI_CODING_AGENT_DIR is honored.
    PI_AGENT_DIR="${TEST_DIR}/custom-agent"; mkdir -p "${PI_AGENT_DIR}"
    printf '{"baseUrl": "http://a", "apiKey": "k"}\n' > "${PI_AGENT_DIR}/cliproxyapi.json"
    run_remote 'http://10.0.0.5:8317' || { echo 'FAIL: custom PI_CODING_AGENT_DIR failed' >&2; exit 1; }
    assert_json "${PI_AGENT_DIR}/cliproxyapi.json" 'c.baseUrl==="http://10.0.0.5:8317"' 'custom directory was not updated'
fi
printf 'PASS: cliproxyapi modes (local, remote, disabled)\n'
