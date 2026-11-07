# AnythingLLM module

Adds AnythingLLM as an opt-in setup-ai module that runs the official container on
127.0.0.1:3001 with a persistent storage volume and wires its OpenAI-compatible
provider to the local CLIProxyAPI.

## Specs

S1. The module runs the official image only: `mintplexlabs/anythingllm:latest`
(`docker pull mintplexlabs/anythingllm:latest`).

S2. Detached named container with a persistent storage volume, localhost-only
binding, name `anythingllm`, port `127.0.0.1:3001:3001`, volume
`anythingllm_storage:/app/server/storage`, `--restart unless-stopped`.

S3. Provider wiring is the generic OpenAI-compatible provider pointed at the local
proxy: `LLM_PROVIDER=generic-openai`, `GENERIC_OPEN_AI_BASE_PATH` default
`http://host.docker.internal:8317/v1`, `GENERIC_OPEN_AI_MODEL_PREF`, and the proxy
client key. The key comes from the environment (`ANYTHINGLLM_LLM_KEY`) and is
never generated, read from another application, printed, or logged: it is passed
with `--env-file`, so it never appears in argv or in a logged command.

S4. Verification is the instance's own ping endpoint:
`curl -fsS http://127.0.0.1:3001/api/ping` must answer `{"online":true}`.

S5. Missing Docker, or a missing model/key, logs a warning and a post-install
action and starts nothing. `--dry-run` / `-DryRun` never invokes Docker.

S6. An existing `anythingllm` container is reused, never destroyed: its storage
volume holds user data. Provider settings are applied on creation only.

S7. The module appears in every registry: `MODULE_ORDER` / `$ModuleOrder` /
`MODULES`, module description, optional list, Windows uninstall inventory,
`docs/modules.md`, `docs/install-matrix.md`, and `tests/agent-install-parity.sh`.
Order is fixed at `... cliproxyapi anythingllm extras`, with `extras` last.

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
