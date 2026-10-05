# Change & refactor log

## 2026-10-05 — Release alignment

GitHub `main` contains the v4.0.0 release line, and `setup-ai` v4.0.0 is released and published. The old dirty branch remains a preserved candidate and is not the release branch. Native Windows/macOS runtime verification is still unavailable. Gentle/Engram integration is pinned globally for agent workflows, but is not committed source.

## 2026-10-05 — Record cross-repository Claude/GGA resolution

The root Claude/GGA failure was traced to dotenv's Claude settings and is fixed by the released dotenv `v0.4.4` helper. The live root setting was repaired and the real GGA/Claude path passed. No setup-ai source change or npm release was needed; setup-ai `v4.0.0` remains the published release.

## 2026-10-04 — Historical issue #105 review

The issue #105 candidate passed the recorded ownership, lifecycle, parity, syntax, diff, and available container checks. Its native review was later approved and acknowledged. Native Windows/macOS runtime verification remained unavailable. This entry is historical and does not describe the release branch.

## 2026-10-05 — Session closure 2026-10-05

2026-10-05. The root Claude/GGA incident belongs to dotenv, which setup-ai invokes through setup_env.sh; setup-ai required no source change. setup-ai v4.0.0 is already released on GitHub and published on npm. Native Windows/macOS verification remains unavailable. Repository memory is in .ai/.engram. Session closed with branch chore/setup-ai-release-confidence at 74d6ac7 before this memory-only entry.
