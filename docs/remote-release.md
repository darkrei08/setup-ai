# setup-ai-remote — standalone release policy (REL-05)

## What ships

The `remote/` Go module is released as a standalone component, independent
of the setup-ai npm package. The installed executable is named
**`setup-ai-remote`** (the generic name `remote` collides with unrelated
software). The CLI surface is unchanged: the binary still identifies itself
as `remote` in usage text and `remote --json version` output, so existing
scripts and the Pi/Herdr JSON contract keep working.

## Tag and promotion policy

- Component tags live in their own namespace: **`remote-vX.Y.Z`**
  (annotated). They cannot match the npm publish workflow trigger
  (`v*.*.*` requires the tag to start with `v`), so cutting a component
  release never publishes setup-ai to npm.
- Tags are cut from **`main`**, after a `dev` → `main` promotion merge
  (the repository's existing release path: `dev` reaches `main` only as a
  verified release merge). The component workflow additionally verifies
  that `HEAD` equals the tagged commit before building.
- Releases are immutable: the workflow fails if a GitHub Release already
  exists for the tag. Fixes are a new patch tag, never a moved tag.

## Artifacts

Per release, `remote-release.yml` builds with `CGO_ENABLED=0`, `-trimpath`,
a pinned Go 1.24.x toolchain, and a version stamp
`<semver>+<full source commit sha>` (check with `setup-ai-remote version`):

| Artifact | GOOS/GOARCH |
|---|---|
| `setup-ai-remote-linux-amd64` | linux/amd64 |
| `setup-ai-remote-linux-arm64` | linux/arm64 |
| `setup-ai-remote-windows-amd64.exe` | windows/amd64 |
| `setup-ai-remote-darwin-amd64` | darwin/amd64 |
| `setup-ai-remote-darwin-arm64` | darwin/arm64 |

Plus `release-manifest.json` (component, version, full commit, and per
artifact: goos, goarch, go_version, sha256) and `checksums.txt`. Every
binary carries a GitHub artifact attestation
(`actions/attest-build-provenance`).

## Consumer verification (before execution)

A checksum downloaded from the same place as the binary only proves
integrity against accidental corruption, not authenticity. Verify both:

```bash
# 1. Integrity against the signed-by-workflow manifest
gh release download remote-v0.1.0 --repo darkrei08/setup-ai --pattern 'release-manifest.json'
gh release download remote-v0.1.0 --repo darkrei08/setup-ai --pattern 'setup-ai-remote-linux-amd64'
sha256sum setup-ai-remote-linux-amd64   # compare with manifest artifact entry

# 2. Authenticity: attestation binds the binary to this repo+workflow+commit
gh attestation verify setup-ai-remote-linux-amd64 \
  --repo darkrei08/setup-ai \
  --signer-workflow darkrei08/setup-ai/.github/workflows/remote-release.yml

# 3. Source identity embedded in the binary
./setup-ai-remote-linux-amd64 version   # remote 0.1.0+<full commit sha>
```

The setup-ai installer module (REL-07) performs steps 1–2 programmatically
before placing the binary: it downloads `release-manifest.json`, selects
the artifact for the detected OS/architecture, verifies the SHA-256, and
checks the attestation. A mismatch aborts installation.

## Rehearsal

`workflow_dispatch` on `remote-release.yml` builds all artifacts and a
manifest fragment set without publishing anything. Use it to validate
workflow changes before tagging.
