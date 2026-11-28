#!/bin/bash
# Downloads the official ripgrep build (no Homebrew library dependencies), verified
# against the pinned checksum, and prints the path of the `rg` binary.
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RG_VERSION="16.0.0"
RG_ARCHIVE="ripgrep-$RG_VERSION-aarch64-apple-darwin"
RG_SHA256="5a145656d5067144001bfce6648767fd3254599aa736f1ffdb7fb907760b8ca1"
RG_DIR="$FLYDER_ROOT_DIR/.build/vendor/$RG_ARCHIVE"

if [[ ! -x "$RG_DIR/rg" ]]; then
    download_dir="$(mktemp -d "${TMPDIR:-/tmp}/flyder-rg.XXXXXX")"
    trap 'rm -rf "$download_dir"' EXIT
    curl -fsSL -o "$download_dir/rg.tar.gz" \
        "https://github.com/BurntSushi/ripgrep/releases/download/$RG_VERSION/$RG_ARCHIVE.tar.gz"
    echo "$RG_SHA256  $download_dir/rg.tar.gz" | shasum -a 256 -c - >/dev/null
    mkdir -p "$RG_DIR"
    tar -xzf "$download_dir/rg.tar.gz" -C "$download_dir"
    cp "$download_dir/$RG_ARCHIVE/rg" "$download_dir/$RG_ARCHIVE/LICENSE-MIT" "$RG_DIR/"
fi
printf '%s\n' "$RG_DIR/rg"
