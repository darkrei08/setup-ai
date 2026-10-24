# OpenCode Go inside pi

An OpenCode Go subscription is reusable in pi (no lock-in). Authenticate with
OpenCode using `opencode auth login` or `/connect` in the TUI, then provide the
API key to Pi through the environment. Pi expands `$NAME` references in `apiKey`;
the placeholder below is not a literal key. Keep the variable and the key out of
committed role files, shell history, logs, and repository configuration.

```bash
export OPENCODE_API_KEY='your-key'
```

Add a custom provider in pi:

```js
pi.registerProvider("opencode-go", {
  baseUrl: "https://opencode.ai/zen/v1",
  apiKey: "$OPENCODE_API_KEY",
  authHeader: true,
  api: "openai-completions",
  models: [ /* your Go plan model ids */ ],
});
```

or run `/provider add` in pi. Docs: <https://pi.dev/docs/latest/custom-provider>.
Verify the actual OpenCode account and model availability in the provider UI or
with the current OpenCode/Pi model listing; do not infer model IDs from this example.

The `opencode` module installs the CLI and, on Windows, resolves the native
launcher behind the npm shim so the `opencode-pi` extension can spawn it (see
[modules](./modules.md#codex--antigravity--opencode)).

Back to the [README](../README.md).
