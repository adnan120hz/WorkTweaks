#!/bin/bash
# build-ios.sh — WorkTweaks backup FFI
# Builds the Rust static library for iOS (device slice only) and packages
# WorkTweaksBackupFFI.xcframework next to the app target.
#
# Run from rust-core/ (this is how .github/workflows/build-backup-ffi.yml
# invokes it: `cd rust-core && ./build-ios.sh`). Output:
#   ../worse_query/WorkTweaksBackupFFI.xcframework
#
# Device slice only — no simulator slice in this xcframework (matches
# the workflow's `targets: aarch64-apple-ios`).
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-18.0}"

# Make ~/.cargo visible to non-login shells (Xcode build phases, CI).
# Do NOT `source "$HOME/.cargo/env"` here: under `set -u`, an unset
# variable referenced inside that file aborts this script at the
# source line — `|| true` cannot save it, because an unbound-variable
# expansion is a fatal shell error, not a command failure. (Seen in
# CI 2026-12-02: the runner's env file trips it; the trace dies
# exactly at the source line.) Prepending to PATH is all this script
# needs from that file — it is exactly what the file does.
case ":${PATH}:" in
    *:"$HOME/.cargo/bin":*) ;;
    *) export PATH="$HOME/.cargo/bin:$PATH" ;;
esac

# Remap $HOME so absolute source paths don't appear in the binary's log output
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=${HOME}=/build"
export CFLAGS="${CFLAGS:-} -ffile-prefix-map=${HOME}=/build"
export TARGET_CFLAGS="${TARGET_CFLAGS:-} -ffile-prefix-map=${HOME}=/build"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/rust-core"

echo "==> Installing iOS target (if needed)"
rustup target add aarch64-apple-ios 2>/dev/null || true

echo "==> Building Rust static lib (release, device)"
cargo build --release --target aarch64-apple-ios

cd "$ROOT"
echo "==> Repackaging WorkTweaksBackupFFI.xcframework"
rm -rf "$ROOT/worse_query/WorkTweaksBackupFFI.xcframework"
xcodebuild -create-xcframework \
  -library rust-core/target/aarch64-apple-ios/release/libworktweaks_backup_ffi.a \
  -headers rust-core/include \
  -output "$ROOT/worse_query/WorkTweaksBackupFFI.xcframework"

echo "==> Done."
