#!/usr/bin/env bash
set -euo pipefail

# Installs pinned, checksum-verified fnox and Bitwarden CLI (bw) binaries for the local secrets
# flow (fnox.toml). Host-side and idempotent. They land in <git common dir>/vault-tools,
# which every worktree of this clone shares, so bw (~150MB) is downloaded once.
# To bump: change the version and its SHA-256 values (the `digest` of each asset on the GitHub
# release). They are pinned in-repo so a re-tagged release can't supply its own. Pick a release
# that is at least two weeks old.

FNOX_VERSION="1.50.0"
BW_VERSION="2026.11.0"

TOOLS_DIR="${VAULT_TOOLS_DIR:-$(git rev-parse --path-format=absolute --git-common-dir)/vault-tools}"

case "$(uname -s)_$(uname -m)" in
    Linux_x86_64 | Linux_amd64) platform="linux_x64" ;;
    Linux_aarch64 | Linux_arm64) platform="linux_arm64" ;;
    Darwin_x86_64) platform="darwin_x64" ;;
    Darwin_arm64) platform="darwin_arm64" ;;
    *)
        echo "No pinned fnox/bw build for $(uname -s) $(uname -m). Install them yourself:" >&2
        echo "  https://fnox.jdx.dev/guide/installation and https://bitwarden.com/help/cli/" >&2
        exit 1
        ;;
esac

case "${platform}" in
    linux_x64)
        fnox_asset="fnox-lite-x86_64-unknown-linux-gnu.tar.gz"
        fnox_sha="533ad3f981c21c3d2cdd1f336c2e488261de4ed18d56d13d9ff2f039f42f011f"
        bw_asset="bw-bit-linux-${BW_VERSION}.zip"
        bw_sha="bfc7643cbc20f970bf04b994f96489703fcf77217a2384f1743e43848363b0ba"
        ;;
    linux_arm64)
        fnox_asset="fnox-lite-aarch64-unknown-linux-gnu.tar.gz"
        fnox_sha="9b5209111d35cf29d260b6e313cd093d997f47d93ddca7a331ace20dc9fd7c62"
        bw_asset="bw-bit-linux-arm64-${BW_VERSION}.zip"
        bw_sha="39e8336376739bbe5306471df0667793757ef1e243df3846461f66be9166e9d8"
        ;;
    darwin_x64)
        fnox_asset="fnox-x86_64-apple-darwin.tar.gz"
        fnox_sha="76bd810eaecdce2e02fcbe51deda070e72dcf85c216d746512c469f4012e7f72"
        bw_asset="bw-bit-macos-${BW_VERSION}.zip"
        bw_sha="56a2e93edeadcb3a2b7dc109a237261f340a4b50da54b4e637e08a60196eb962"
        ;;
    darwin_arm64)
        fnox_asset="fnox-aarch64-apple-darwin.tar.gz"
        fnox_sha="cf8301a5355c3249284b4102c871b0c4b5e5924cd7b61397f7539f4328041eff"
        bw_asset="bw-bit-macos-arm64-${BW_VERSION}.zip"
        bw_sha="d0e50916faa4bbc26d6f59bbd8986ea0d2f42a5b3a6180d422852ff6a965ee25"
        ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

# install NAME VERSION URL SHA256: the version sits in the file name, so a bump installs next to
# the old binary and the NAME symlink only moves once the new one is verified.
install() {
    local name="$1" version="$2" url="$3" expected="$4"
    local dest="${TOOLS_DIR}/${name}-${version}" archive="${tmp}/${url##*/}" actual

    if [ -x "${dest}" ]; then
        ln -sfn "${name}-${version}" "${TOOLS_DIR}/${name}"
        echo "${name} ${version} already installed at ${dest}"
        return
    fi

    echo "Downloading ${url##*/} ..."
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "${archive}" "${url}"

    actual="$(sha256_of "${archive}")"
    if [ "${expected}" != "${actual}" ]; then
        echo "Checksum mismatch for ${url##*/}, refusing to install." >&2
        echo "  expected (pinned): ${expected}" >&2
        echo "  actual:            ${actual}" >&2
        exit 1
    fi

    # Only the one binary is extracted, whatever else the archive holds.
    mkdir -p "${tmp}/${name}"
    case "${archive}" in
        *.zip) unzip -q -o "${archive}" "${name}" -d "${tmp}/${name}" ;;
        *) tar -xzf "${archive}" -C "${tmp}/${name}" "${name}" ;;
    esac

    mkdir -p "${TOOLS_DIR}"
    chmod 755 "${tmp}/${name}/${name}"
    mv "${tmp}/${name}/${name}" "${dest}"
    ln -sfn "${name}-${version}" "${TOOLS_DIR}/${name}"
    echo "Installed ${name} ${version} to ${dest}"
}

install fnox "${FNOX_VERSION}" \
    "https://github.com/jdx/fnox/releases/download/v${FNOX_VERSION}/${fnox_asset}" "${fnox_sha}"
install bw "${BW_VERSION}" \
    "https://github.com/bitwarden/clients/releases/download/cli-v${BW_VERSION}/${bw_asset}" "${bw_sha}"
