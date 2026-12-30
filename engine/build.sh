#!/bin/bash
# Builds target/release/libvietkey.a, which the Swift package links:
#   Engine/build.sh [arm64] [x86_64]      (default: this Mac's architecture)
# Run it before "swift build".
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0

[ $# -gt 0 ] || set -- "$(uname -m)"
libraries=()
for arch in "$@"; do
    target="${arch/arm64/aarch64}-apple-darwin"
    cargo build --quiet --release --target "$target" ||
        { echo "Needs Rust (https://rustup.rs) and: rustup target add $target" >&2; exit 1; }
    libraries+=("target/$target/release/libvietkey.a")
done
mkdir -p target/release
lipo -create "${libraries[@]}" -output target/release/libvietkey.a
