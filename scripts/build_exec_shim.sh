#!/usr/bin/env bash
# Builds the pure-Rust exec interposer for arm64-v8a and copies it into the
# native libraries of the Android app.
#
# The interposer is a standalone Cargo package (rust/exec_shim): it is not part
# of the FRB core and it is compiled with the NDK linker of the installed
# Android SDK. The Rust core only preloads it when the library is packaged, so
# running this script is optional for a debug build.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "$SDK" ] || [ ! -d "$SDK" ]; then
    echo "error: ANDROID_HOME / ANDROID_SDK_ROOT is not set" >&2
    exit 1
fi

if [ -n "${ANDROID_NDK_HOME:-}" ]; then
    NDK="$ANDROID_NDK_HOME"
elif [ -n "${ANDROID_NDK_ROOT:-}" ] && [ -d "$ANDROID_NDK_ROOT" ]; then
    NDK="$ANDROID_NDK_ROOT"
else
    NDK="$SDK/ndk/$(ls "$SDK/ndk" | sort -V | tail -1)"
fi

HOST_TAG="linux-x86_64"
CLANG_DIR="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin"
LINKER="$(ls "$CLANG_DIR" | grep -E '^aarch64-linux-android[0-9]+-clang$' | sort -V | tail -1)"
if [ -z "$LINKER" ]; then
    echo "error: no aarch64-linux-android clang found in $CLANG_DIR" >&2
    exit 1
fi

echo "Building librustdroid_exec.so with $LINKER"
cd "$ROOT/rust/exec_shim"

# The host unit tests of the pure rewriting logic.
cargo test

CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$CLANG_DIR/$LINKER" \
    cargo build --release --target aarch64-linux-android

TARGET_DIR="$ROOT/android/app/src/main/jniLibs/arm64-v8a"
mkdir -p "$TARGET_DIR"
cp target/aarch64-linux-android/release/librustdroid_exec.so "$TARGET_DIR/"

echo "Installed $TARGET_DIR/librustdroid_exec.so"
