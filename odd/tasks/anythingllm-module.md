# AnythingLLM module

Adds AnythingLLM as an opt-in setup-ai module that runs the official container on
127.0.0.1:3001 with a persistent storage volume and wires its OpenAI-compatible
provider to the local CLIProxyAPI.

## Specs

S1. The module runs the official image only: `mintplexlabs/anythingllm:latest`,
pulled explicitly with `docker pull mintplexlabs/anythingllm:latest` before the
container is created, because a cached tag is not proof of the official image.

S2. Detached named container with a persistent storage volume, localhost-only
binding, name `anythingllm`, port `127.0.0.1:3001:3001`, volume
`anythingllm_storage:/app/server/storage`, `--restart unless-stopped`.

S3. Provider wiring is the generic OpenAI-compatible provider pointed at the local
proxy: `LLM_PROVIDER=generic-openai`, `GENERIC_OPEN_AI_BASE_PATH` default
`http://host.docker.internal:8317/v1`, `GENERIC_OPEN_AI_MODEL_PREF`, and the proxy
client key. `host.docker.internal` maps to the Docker bridge gateway, so the proxy
must listen on an address that gateway can reach (`0.0.0.0:8317`), not on
`127.0.0.1` alone. The key comes from the environment (`ANYTHINGLLM_LLM_KEY`) and is
never generated, read from another application, printed, or logged: it is passed
with `--env-file`, so it never appears in argv or in a logged command, and a
failure to delete that temporary file fails the module.

S4. Verification is the instance's own ping endpoint:
`curl -fsS http://127.0.0.1:3001/api/ping` must answer exactly `{"online":true}`
within a one-minute retry budget; a probe that never succeeds fails the module.
The provider is then read back from `/api/setup-complete` with `jq` (`.results`),
which must report `LLMProvider=generic-openai` and the same base path the container
was created with, read from its own environment, for a created and a reused
container alike, so a rerun is independent of the creation-time variables. Finally a real chat
completion is sent from inside the container, using the container's own
`GENERIC_OPEN_AI_BASE_PATH`, `GENERIC_OPEN_AI_MODEL_PREF` and key, and must return
a `choices` array: a serving container that cannot use the proxy fails here, and no
secret ever reaches the installer's shell or its command log.

S5. Missing Docker, or a missing model/key when a container has to be created,
logs a warning and a post-install action and creates nothing. `--dry-run` /
`-DryRun` never invokes Docker.

S6. An existing `anythingllm` container is reused and verified without needing
those variables, and never destroyed: its storage volume holds user data.
Provider settings are applied on creation only. A failed container-state read is
an error, never treated as "container absent", and a same-named container whose
image, `127.0.0.1:3001` binding or `${volume}:/app/server/storage` mount differs
is an error, never started or claimed.

S7. The module appears in every registry: `MODULE_ORDER` / `$ModuleOrder` /
`MODULES`, module description, optional list, Windows uninstall inventory,
`docs/modules.md`, `docs/install-matrix.md`, and `tests/agent-install-parity.sh`.
Order is fixed at `... cliproxyapi anythingllm extras`, with `extras` last. The Bash
uninstall declares the container and its volume not covered, the same way it
treats the CLIProxyAPI stack.

## Tasks

- T1 (S1-S6) Implement `mod_anythingllm` in `setup-ai.sh` and `Mod-Anythingllm` in `setup-ai.ps1`.
- T2 (S7) Register the module in all inventories, docs and the parity test.
- T3 (S4) Verify: `bash -n setup-ai.sh`, `tests/agent-install-parity.sh`, `npm test`, dry-run of the new module.

## Log

L1 (operator request, verbatim):

> Stand up AnythingLLM locally, wire it to the existing LLM proxy, and add its installer entry to setup-ai.
>
> ## Steps
> 1. Verify the image reference and the documented run shape for AnythingLLM (official image, port 3001, storage volume, required env). Prefer primary documentation over memory.
> 2. Check disk and RAM headroom before pulling; report the image size. Pull only if headroom is comfortable, otherwise report and stop.
> 3. Run it detached with a named container, a persistent volume for storage, port 3001 bound to 127.0.0.1 only. Verify with its health/ping endpoint and report the exact HTTP result.
> 4. Wire its LLM provider to the LOCAL proxy: AnythingLLM supports an OpenAI-compatible provider, so point it at http://127.0.0.1:8317 with the key from /root/git/cliproxyapi/config.yaml (read it without printing it). Because the proxy fans out to every configured provider, that single setting is what makes AnythingLLM able to use all of them. Verify by listing the models it can see, or by a minimal completion through the container. Never print the key.
> 5. Report precisely, with evidence, whether Pi agents can read AnythingLLM today: does AnythingLLM expose an MCP server or a documented HTTP API? If only HTTP+API key, state the exact gap and what a Pi tool would need (base URL, key handling, one endpoint) — do not build a custom extension unless a documented path exists.
> 6. Add an AnythingLLM module to setup-ai following the existing pattern (both installers, all inventories, desc, optional, docs, parity test), installing the container via the documented docker run shape and verifying the ping endpoint. Run the repo checks, commit on a branch, push, open a PR. If setup-ai already has a container-module pattern, follow it exactly.

L2. Evidence, upstream docs (docs.anythingllm.com): official image
`mintplexlabs/anythingllm:latest`, port 3001, storage volume
`:/app/server/storage`, optional `.env` mount. MCP support in Docker means
AnythingLLM acts as an MCP *client*; it exposes no MCP server. The documented
programmatic surface is the HTTP developer API under `/api/v1` with
`Authorization: Bearer <api key>`, key created in the UI.

L3. The proxy client key lives in the live CLIProxyAPI config under
`access.api-keys`; the path `/root/git/cliproxyapi/config.yaml` in the request is
stale, the real one is
`/root/git/personale/cliproxy/cliproxy-stack/data/cliproxy/gitstore/config/config.yaml`.
The key is passed to the container through its environment and never printed.

L4. Live instance verified before the module was written: image 3.44 GB on a host
with 25 GB free on `/` and 13 GB available RAM; container `anythingllm` up and
healthy with `host.docker.internal:host-gateway`; `/api/ping` -> `{"online":true}`;
`/api/setup-complete` reports `LLMProvider=generic-openai`,
`GenericOpenAiBasePath=http://host.docker.internal:8317/v1`,
`LLMModel=gpt-5.6-sol`; `/v1/models` through the container listed 31 models and a
`gpt-5.6-sol` chat completion answered `OK`. `/api/v1/workspaces` returns 403
`No valid api key found` because no AnythingLLM user or API key exists yet.

L5. The repository pre-commit gate (GGA v2.10.1) reviewed the first two commits and
rejected both; every finding was fixed rather than bypassed:

- Round 1: the provider gate ran before the container-state read (a rerun without
  the creation-only variables skipped an installed container), a failed `docker ps`
  read as "absent", the ping probe hid `curl` failures and matched a substring, the
  PowerShell cleanup swallowed its own error, and the documented 60-second probe was
  really 210 seconds. Fixed: state read first, state-read failures are errors, exact
  `{"online":true}` body match, cleanup failures logged, 55-second probe budget.
- Round 2: an existing container was trusted by name alone, the ping did not prove
  the provider, Bash and PowerShell disagreed on ping semantics, and the Windows
  uninstall paragraph was stale. Fixed: the reused container must match image,
  `127.0.0.1:3001` binding and `anythingllm_storage:/app/server/storage`, the
  provider is read back from `/api/setup-complete`, PowerShell matches the exact
  body, and the uninstall paragraph now matches the code.
- Round 3: the provider readback only ran for newly created containers, a failed
  env-file cleanup was only a warning, and `host.docker.internal:host-gateway`
  reaches the Docker bridge gateway rather than host loopback. Fixed: the readback
  is unconditional, a cleanup failure fails the module, and the hint and docs state
  that the proxy must listen where the bridge gateway can reach it.
- Round 4: the final ping test looked at the body only, so a truncated response from
  a failing request could pass; the provider readback scanned the whole response
  textually with `sed`; and the Node `skillopt-sleep` description omitted the
  `(optional)` marker both installers carry. Fixed: a `serving` flag that only a
  successful request plus exact body can set, `jq` reading `.results` (with a
  missing `jq` reported as an error instead of falling back to text), and the Node
  description aligned with the installers.
- Round 5: the module never pulled the official tag, so `docker run` could reuse a
  cached image. Fixed: an explicit `docker pull mintplexlabs/anythingllm:latest`
  before the container is created.
- Round 6: Bash never mentioned AnythingLLM in its uninstall surface, the uninstall
  carried an unreachable `systemd-unit` remover, and the two shells disagreed on
  ping exactness. Fixed: an explicit not-covered line (the same precedent
  CLIProxyAPI already follows), removal of the unreachable remover, and PowerShell
  trimming only trailing CR/LF, which is exactly what Bash's command substitution
  strips.
- Round 7: `Set-Content -Encoding ascii` could mangle a non-ASCII value (and
  PS 5.1's `utf8` writes a BOM that would corrupt the first `--env-file` line), and
  nothing proved the configured model and key actually work. Fixed: BOM-less
  `[IO.File]::WriteAllText` with `UTF8Encoding($false)`, and a real chat completion
  through the container that must return a `choices` array.
- Round 8: the volume check matched a lookalike name (`other_anythingllm_storage`),
  and both completion guards accepted a truthy value that is not an array. Fixed:
  the whole inspected shape is compared for equality, and the completion must be a
  non-empty `choices` array with a message (Bash via `jq`, PowerShell via `@()`).
- Round 9: Bash accepted a `choices` array whose first element had no message,
  PowerShell's `@()` also accepted a bare object, and the three Docker probes read
  `$LASTEXITCODE` after a call that throws under
  `PSNativeCommandUseErrorActionPreference`. Fixed: `.[0] | has("message")`, a raw
  `"choices": [` assertion so both shells require array syntax, and `try`/`catch`
  around every native probe, which is the idiom this script already uses.
- Round 10: PowerShell's raw regex could match a nested `choices` array in an error
  body, and both shells logged the raw proxy response on probe failure, which a
  proxy error echoing the Authorization header would turn into a key leak. Fixed:
  the top-level `choices` property of the parsed body must carry a message, the
  regex is gone, and only the body length is logged, never its content.
- Round 11: PowerShell's `-ne`/`-eq` are case-insensitive, and `has("message")`
  accepted a null message. Fixed: `-cne` for the shape and provider comparisons,
  and both shells now require a message object with non-null content.
- Round 12: the PowerShell ping used case-insensitive `-eq`, and `@()` still accepted
  a single `choices` object. Fixed: `-ceq` for the ping body, and the `choices` value
  must be `-is [array]` with at least one message object carrying non-null content.
- Round 13: the readback compared the base path with the environment default, so a
  container created with a custom `ANYTHINGLLM_LLM_BASE_PATH` failed a later rerun
  that did not set it. Fixed: the container's own `GENERIC_OPEN_AI_BASE_PATH` is the
  reference, which keeps reruns independent of creation-time variables; the provider
  must still be `generic-openai`.
- Round 14: the PowerShell readback captured the whole container environment, so the
  proxy key landed in an installer variable. Fixed: the inspect output is filtered
  inside the pipeline, so only the base-path line is ever assigned.

L6. Checks observed after the fixes: `bash -n setup-ai.sh`, `npm test`,
`tests/agent-install-parity.sh` (23 entries match), `pwsh` parse, `--dry-run`, a
real rerun without the provider variables (reuse + ping + readback, exit 0), the
shape guard against synthetic wrong image, wrong volume and public-binding values,
and the PowerShell ping/readback/shape snippets executed under `pwsh` against the
live instance, plus a deliberate `ANYTHINGLLM_LLM_BASE_PATH` mismatch (module exits
1, container untouched). The creation path was proved separately with `docker
create` using the module's exact flags into a throwaway container and volume, then
removed.

L7. Delivery branch was re-based by re-applying the same change onto the current
`origin/main` (f4b7940) instead of rewriting history: the original branch was built on a
stale local `main` (merge base 94ba2f9) that predates the toon/lea/sqz/llmlingua
context-tool modules, so it conflicted in every registry file. The module bodies, docs
section and parity additions were carried over verbatim from the reviewed commit; only
the registry anchors follow the newer upstream lines. Re-verified after the port:
`bash -n`, `npm test`, `tests/agent-install-parity.sh` (27 entries), `pwsh` parse, a
`--dry-run`, and a real run against the live container (exit 0).
