#!/usr/bin/env bash
# Copies the Swift API of the vision tasks from a patched upstream checkout
# (apply-patches.sh) into Sources/MediaPipeTasksVision. Upstream builds it as
# several Swift modules over per-library C modules; here it is one Swift module
# over the C API of MediaPipeTasksVisionC.xcframework:
# - the C module imports become a plain `import MediaPipeTasksVisionC`: within
#   one module, upstream's per-file access levels on that import conflict
# - MEDIAPIPE_SINGLE_MODULE (Package.swift) drops the imports between
#   upstream's modules
# - every file is compiled for arm64 only, as the x86_64 slice of the
#   framework is a link-only stub
# The interactive segmenter and the mask tracker are left out like in the
# static library (patch 0004).
set -euo pipefail

usage="usage: $0 <mediapipe-src-dir>"
src_dir="$(cd "${1:?$usage}" && pwd)/mediapipe/tasks/ios"
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out_dir="$root_dir/Sources/MediaPipeTasksVision"

rm -rf "$out_dir"
cd "$src_dir"
find common core components vision -path '*/sources/*.swift' \
  ! -path 'vision/interactive_segmenter/*' ! -path 'vision/mask_tracker/*' | sort | while read -r source; do
    relative=$(sed 's#/sources/#/#' <<< "$source")
    mkdir -p "$out_dir/$(dirname "$relative")"
    {
      echo '#if arch(arm64)'
      sed -E 's/^([[:space:]]*)([a-z]+ )?import third_party_mediapipe_tasks_c_[a-z0-9_]+$/\1import MediaPipeTasksVisionC/' "$source" \
        | awk '!(/import MediaPipeTasksVisionC$/ && seen[$0]++)'
      echo '#endif'
    } > "$out_dir/$relative"
  done

if grep -rq 'third_party_mediapipe' "$out_dir"; then
  echo "unrenamed C module imports left in $out_dir" >&2
  exit 1
fi
echo "OK: $(find "$out_dir" -name '*.swift' | wc -l | xargs) files in $out_dir"
