#!/usr/bin/env bash
set -euo pipefail

PREFIX="${PREFIX:-$HOME/.local/bin}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p "$PREFIX"

echo "Installing erwache to $PREFIX/erwache"
install -m 0755 "$SCRIPT_DIR/bin/erwache" "$PREFIX/erwache"

echo "Building erwache-lid-sentinel -> $PREFIX/erwache-lid-sentinel"
swiftc -O \
    -framework CoreGraphics \
    -framework IOKit \
    -F /System/Library/PrivateFrameworks \
    -framework DisplayServices \
    "$SCRIPT_DIR/src/erwache-lid-sentinel.swift" \
    -o "$PREFIX/erwache-lid-sentinel"

chmod 0755 "$PREFIX/erwache-lid-sentinel"

echo "Done. Ensure $PREFIX is on your PATH."
