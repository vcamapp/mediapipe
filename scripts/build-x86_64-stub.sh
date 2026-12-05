#!/usr/bin/env bash
set -euo pipefail
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$root_dir/config/versions.env"
stub_dir="$root_dir/builder/x86_64-stub"
out_dir="$root_dir/.build-artifacts/macos-stub"
binary="$out_dir/MediaPipeTasksVisionC"
rm -rf "$out_dir"
mkdir -p "$out_dir"

target="x86_64-apple-macos${MINIMUM_MACOS_VERSION}"
xcrun clang -target "$target" -Os -g -Wall -Werror \
  -DMEDIAPIPE_PACKAGE_BUILD="$PACKAGE_BUILD" -DMEDIAPIPE_PACKAGE_BUILD_STRING="\"$PACKAGE_BUILD\"" \
  -c "$stub_dir/Stub.c" -o "$out_dir/Stub.o"
# The install name must match the arm64 framework binary that this slice is
# lipo'd into (see scripts/create-xcframework.sh).
xcrun clang -target "$target" -dynamiclib \
  -install_name '@rpath/MediaPipeTasksVisionC.framework/Versions/A/MediaPipeTasksVisionC' \
  -compatibility_version 1 -current_version 1 \
  "$out_dir/Stub.o" -o "$binary"
xcrun dsymutil "$binary" -o "$binary.dSYM"
lipo -info "$binary"
