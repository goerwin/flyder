#!/bin/bash
# Downloads an official release build of a bundled search tool (system libraries only),
# verified against the pinned checksum, and prints the path of its binary.
# Usage: fetch-tool.sh rg|fd
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
case "$1" in
    rg)
        TOOL_ARCHIVE="ripgrep-16.0.0-aarch64-apple-darwin"
        TOOL_URL="https://github.com/BurntSushi/ripgrep/releases/download/16.0.0/$TOOL_ARCHIVE.tar.gz"
        TOOL_SHA256="5a145656d5067144001bfce6648767fd3254599aa736f1ffdb7fb907760b8ca1"
        ;;
    fd)
        TOOL_ARCHIVE="fd-v10.5.2-aarch64-apple-darwin"
        TOOL_URL="https://github.com/sharkdp/fd/releases/download/v10.5.2/$TOOL_ARCHIVE.tar.gz"
        TOOL_SHA256="81bf98a16d3d7230e4a9123fcede243d71ea31a577113476ed43f1cdf4773162"
        ;;
    *)
        echo "usage: $0 rg|fd" >&2
        exit 1
        ;;
esac
TOOL_DIR="$FLYDER_ROOT_DIR/.build/vendor/$TOOL_ARCHIVE"

if [[ ! -x "$TOOL_DIR/$1" ]]; then
    download_dir="$(mktemp -d "${TMPDIR:-/tmp}/flyder-$1.XXXXXX")"
    trap 'rm -rf "$download_dir"' EXIT
    curl -fsSL -o "$download_dir/tool.tar.gz" "$TOOL_URL"
    echo "$TOOL_SHA256  $download_dir/tool.tar.gz" | shasum -a 256 -c - >/dev/null
    mkdir -p "$TOOL_DIR"
    tar -xzf "$download_dir/tool.tar.gz" -C "$download_dir"
    cp "$download_dir/$TOOL_ARCHIVE/$1" "$download_dir/$TOOL_ARCHIVE/LICENSE-MIT" "$TOOL_DIR/"
fi
printf '%s\n' "$TOOL_DIR/$1"
