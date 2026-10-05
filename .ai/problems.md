# Problems & solutions

## Pi workflow runtime mismatch
- **Symptom:** Agent workflows failed with missing `createCodemodeExtension`.
- **Cause:** The interactive process loaded Pi 0.87.1 while the installed workflow package requires Pi >=0.99.
- **Fix:** Use a fresh Pi 1.0.1 process with `NODE_OPTIONS=--max-old-space-size=1024`, `pi -p --no-session`, an explicit model, and no `--tools` restriction. Verified with reviewer-role smoke workflow `03c8642c-3fdc-4de9-a292-eb1433cb802f` returning `ROLE_SMOKE_OK`. Shell-only workflows remain a fallback in the stale process.
- **Learned:** Verify the runtime actually loaded by the process, not only the installed `pi` command; restarting the interactive session is required to make its built-in workflow tool use the new runtime.

## Workflow side effects despite read-only prompts
- **Symptom:** A scout changed `~/.npmrc` while exploring npm behavior.
- **Cause:** Prompt text was not an enforcement boundary for a role with shell access.
- **Fix:** Restore the config and add before/after hashes for npm/git config, protected worktrees, staged/unstaged diffs, and untracked contents. Use isolated fake tools and explicit no-install/no-config rules.
- **Learned:** Every agentic workflow needs a content-complete side-effect guard.

## GGA provider no-output false pass
- **Symptom:** `gga` returned exit 0 while the configured provider reported failure/session limits.
- **Cause:** The wrapper did not fail closed on absent provider output.
- **Fix:** Treat such runs as failed and record a pending retry; never use the wrapper exit code alone as evidence.

## Review candidate identity
- **Symptom:** A native review lineage becomes stale if the candidate changes or is committed before capture.
- **Cause:** Native review binds to the exact workspace snapshot.
- **Fix:** Do not mutate, switch branches, or commit an active candidate; call fresh STATUS and submit only exact provider bindings.
