# Problems & solutions

## Historical workflow runtime mismatch

- **Symptom:** An agent workflow failed because the interactive process loaded an incompatible runtime.
- **Cause:** The process runtime differed from the installed workflow package requirements.
- **Fix:** Restart under a compatible runtime and verify the runtime loaded by the process, not only the installed command. Keep a shell-only fallback when the interactive runtime cannot be refreshed.

## Historical provider no-output false pass

- **Symptom:** A review wrapper returned success without provider output.
- **Cause:** The wrapper did not fail closed when the provider failed or produced no result.
- **Fix:** Treat missing provider output as a failed review; never use the wrapper exit code alone as evidence.

## Historical review candidate identity

- **Symptom:** A native review became stale after the candidate changed.
- **Cause:** Native review binds to the exact workspace snapshot.
- **Fix:** Do not mutate, switch branches, or commit an active candidate before capture; obtain fresh status and submit only the current candidate.

## 2026-10-05 — Root Claude/GGA failure belonged to dotenv

- **Symptom:** A root-hosted `GGA_PROVIDER=claude gga run --no-cache` failed because Claude rejected the dangerous permission mode.
- **Cause:** The active Claude user settings had `permissions.defaultMode: bypassPermissions`.
- **Resolution:** The fix is owned by `darkrei08/dotenv`: its root-only helper sets the mode to `default`, preserves unrelated settings, writes atomically, and verifies read-back. It is released in dotenv `v0.4.4`.
- **setup-ai impact:** `setup-ai` delegates Linux dotenv provisioning to the checkout's `setup_env.sh`; no setup-ai code change was required. New/default dotenv installs receive the released fix. `setup-ai` v4.0.0 remains the current published release.
- **Evidence:** dotenv focused tests passed 6/6, Debian 13/Ubuntu 24.04/Arch checks passed, and a real staged Claude-backed GGA review returned `STATUS: PASSED`. Issue dotenv#30 was updated and remains closed; redundant dotenv#31 was closed as superseded.
