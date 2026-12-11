#!/usr/bin/env bash
# SEC-03 (#216): elevated latest artifacts (Neovim tarball to /opt, Cockpit
# .deb/.rpm via sudo, Cockpit .msi via msiexec) are version-pinned and
# SHA-256-verified before any elevated step. Static pin/parity + ordering
# checks, plus extracted-helper fixture cases (good/bad/missing hasher via
# verify_installer_sha256; tar member-list good/escape/unexpected/missing).
# Offline: no network, ps1 side is static-only (same scope as sec01/sec02).
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SH_FILE="${ROOT}/setup-ai.sh"
PS1_FILE="${ROOT}/setup-ai.ps1"

NVIM_REF_PIN="v0.13.0"
NVIM_TARBALL_SHA256="c5729f72f4e1928b5a986237f6b9e0751471724734389c3d6110dab857a805a0"
COCKPIT_REF_PIN="v1.5.10"
COCKPIT_DEB_SHA256="4323fabf02c5aef48e2e0be1f1f2531bf66b36594560fe2ba43ba38873e325cc"
COCKPIT_RPM_SHA256="ce65c663004c53453b55bace72c62268166690855fe6fae1c99ad6db53a605d1"
COCKPIT_APPIMAGE_SHA256="4b1190cf1bce1aa4317c472e1415e398fc4380cabc44b3174a65283bcc915240"
COCKPIT_MSI_SHA256="48ca3d7a7397861829555fe7c0142803f052b2c7cd5e540358a2f6705e7c9e0b"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

must_contain() {
    local file="$1" needle="$2" label="$3"
    grep -Fq -- "${needle}" "${file}" || fail "${label} (missing: ${needle})"
}

must_not_contain() {
    local file="$1" needle="$2" label="$3"
    if grep -Fq -- "${needle}" "${file}"; then
        fail "${label} (found: ${needle})"
    fi
}

assert_before() {
    # $1 = must-come-first needle, $2 = must-come-after needle, $3 = label, $4 = file
    local before_line after_line
    before_line="$(grep -nF -- "$1" "$4" | head -1 | cut -d: -f1 || true)"
    after_line="$(grep -nF -- "$2" "$4" | head -1 | cut -d: -f1 || true)"
    if [[ -z "${before_line}" || -z "${after_line}" || "${before_line}" -ge "${after_line}" ]]; then
        fail "$3 (before-line '${1}'=${before_line:-none} must precede '${2}'=${after_line:-none})"
    fi
}

# ---------------------------------------------------------------- sh pins

must_contain "${SH_FILE}" "NVIM_REF=\"${NVIM_REF_PIN}\"" "sh nvim ref pin"
must_contain "${SH_FILE}" "NVIM_TARBALL_SHA256=\"${NVIM_TARBALL_SHA256}\"" "sh nvim tarball sha256 pin"
must_contain "${SH_FILE}" "github.com/neovim/neovim/releases/download/\${NVIM_REF}/nvim-linux-x86_64.tar.gz" "sh nvim pinned URL"
must_contain "${SH_FILE}" "COCKPIT_REF=\"${COCKPIT_REF_PIN}\"" "sh cockpit ref pin"
must_contain "${SH_FILE}" "COCKPIT_DEB_SHA256=\"${COCKPIT_DEB_SHA256}\"" "sh cockpit deb sha256 pin"
must_contain "${SH_FILE}" "COCKPIT_RPM_SHA256=\"${COCKPIT_RPM_SHA256}\"" "sh cockpit rpm sha256 pin"
must_contain "${SH_FILE}" "COCKPIT_APPIMAGE_SHA256=\"${COCKPIT_APPIMAGE_SHA256}\"" "sh cockpit appimage sha256 pin"
must_contain "${SH_FILE}" "releases/tags/\${COCKPIT_REF}" "sh cockpit pinned-tag lookup"
# The moving-URL download line is gone (the pinned URL var remains).
if grep -Fq "releases/latest/download/nvim" "${SH_FILE}"; then
    fail "sh still downloads the moving Neovim tarball URL"
fi
if grep -Fq "releases/latest\" -o" "${SH_FILE}"; then
    fail "sh still resolves cockpit via releases/latest"
fi

# Verify-before-sudo ordering at both elevated sites.
assert_before 'verify_installer_sha256 "lazyvim" "${archive}" "${NVIM_TARBALL_SHA256}"' 'sudo tar -C /opt -xzf "${archive}"' "nvim tarball verified before sudo tar" "${SH_FILE}"
assert_before 'verify_nvim_tar_members "${archive}"' 'sudo tar -C /opt -xzf "${archive}"' "nvim members validated before sudo tar" "${SH_FILE}"
assert_before 'verify_installer_sha256 "cockpit" "${installer}" "${expected_sha}"' 'sudo apt-get install -y "${installer}"' "cockpit asset verified before sudo apt-get" "${SH_FILE}"
assert_before 'verify_installer_sha256 "cockpit" "${installer}" "${expected_sha}"' 'sudo dnf install -y "${installer}"' "cockpit asset verified before sudo dnf" "${SH_FILE}"

# ---------------------------------------------------------------- ps1 pins

must_contain "${PS1_FILE}" "\$CockpitRef = \"${COCKPIT_REF_PIN}\"" "ps1 cockpit ref pin"
must_contain "${PS1_FILE}" "\$CockpitMsiSha256 = \"${COCKPIT_MSI_SHA256}\"" "ps1 cockpit msi sha256 pin"
must_contain "${PS1_FILE}" "releases/tags/\$CockpitRef" "ps1 cockpit pinned-tag lookup"
must_contain "${PS1_FILE}" "Cockpit.Tools_\${cockpitVersion}_x64_en-US.msi" "ps1 cockpit exact msi asset"
must_contain "${PS1_FILE}" "Get-FileHash -LiteralPath \$msi -Algorithm SHA256" "ps1 cockpit msi hash check"
if grep -Fq "releases/latest" "${PS1_FILE}"; then
    fail "ps1 still resolves cockpit via releases/latest"
fi
assert_before 'Get-FileHash -LiteralPath $msi -Algorithm SHA256' 'Start-Process msiexec.exe' "cockpit msi hashed before msiexec" "${PS1_FILE}"

# ------------------------------------------------------------- sh fixtures

TMP="$(mktemp -d)"
trap 'rm -rf -- "${TMP}"' EXIT
TMP_DIR="${TMP}"
mkdir -p "${TMP}/bin"

log_event() { printf '%s\n' "$*" >> "${TMP}/events.log"; }

# Extract both helpers verbatim (SEC-01/sec02 pattern).
helper="$(sed -n '/^verify_installer_sha256() {/,/^}/p' "${SH_FILE}")"
[[ -n "${helper}" ]] || fail "could not extract verify_installer_sha256"
eval "${helper}"
helper="$(sed -n '/^verify_nvim_tar_members() {/,/^}/p' "${SH_FILE}")"
[[ -n "${helper}" ]] || fail "could not extract verify_nvim_tar_members"
eval "${helper}"

printf 'payload\n' > "${TMP}/blob.bin"
GOOD_SHA="$(sha256sum "${TMP}/blob.bin" | cut -d ' ' -f1)"
verify_installer_sha256 "fixture" "${TMP}/blob.bin" "${GOOD_SHA}" \
    || fail "good hash must proceed"
if verify_installer_sha256 "fixture" "${TMP}/blob.bin" "0000000000000000000000000000000000000000000000000000000000000000"; then
    fail "bad hash must fail closed"
fi
# Missing hasher: hide both tools behind a PATH without them (coreutils
# cut/sha256sum are resolved by absolute need inside the helper via PATH).
mkdir -p "${TMP}/nohash"
for tool in tar; do ln -s "$(command -v "${tool}")" "${TMP}/nohash/${tool}"; done
if PATH="${TMP}/nohash" verify_installer_sha256 "fixture" "${TMP}/blob.bin" "${GOOD_SHA}"; then
    fail "missing hasher must fail closed"
fi

# Tar member fixtures: good tree, dotdot escape, absolute path, stray tree.
mkdir -p "${TMP}/good/nvim-linux-x86_64/bin"
printf 'x\n' > "${TMP}/good/nvim-linux-x86_64/bin/nvim"
tar -czf "${TMP}/good.tar.gz" -C "${TMP}/good" nvim-linux-x86_64
verify_nvim_tar_members "${TMP}/good.tar.gz" \
    || fail "expected nvim tree must pass member validation"

mkdir -p "${TMP}/escape"
printf 'x\n' > "${TMP}/escape/blob"
# A crafted archive is appended by hand: GNU tar refuses to create ../ members
# from a real tree, so rewrite the listing path through a decoy member name.
tar -czf "${TMP}/escape.tar.gz" -C "${TMP}/escape" blob
python3 - "${TMP}/escape.tar.gz" <<'PY'
import sys, tarfile
src, dst = sys.argv[1], sys.argv[1] + ".new"
with tarfile.open(src, "r:gz") as tin, tarfile.open(dst, "w:gz") as tout:
    for m in tin.getmembers():
        data = tin.extractfile(m).read()
        m.name = "nvim-linux-x86_64/../../evil"
        tout.addfile(m, __import__("io").BytesIO(data))
PY
mv "${TMP}/escape.tar.gz.new" "${TMP}/escape.tar.gz"
if verify_nvim_tar_members "${TMP}/escape.tar.gz"; then
    fail "tar member with .. escape must be rejected"
fi

mkdir -p "${TMP}/stray/other"
printf 'x\n' > "${TMP}/stray/other/blob"
tar -czf "${TMP}/stray.tar.gz" -C "${TMP}/stray" other
if verify_nvim_tar_members "${TMP}/stray.tar.gz"; then
    fail "tar member outside the nvim tree must be rejected"
fi

if verify_nvim_tar_members "${TMP}/does-not-exist.tar.gz"; then
    fail "missing tarball must fail closed"
fi

printf '%s\n' 'PASS: SEC-03 artifact pins static parity + hash/tar fixtures'
