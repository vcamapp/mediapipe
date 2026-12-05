#!/usr/bin/env bash
set -euo pipefail
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$root_dir/config/versions.env"
binary="$root_dir/.build-artifacts/MediaPipeTasksVisionC.xcframework"
[[ -f "$binary/Info.plist" ]] || { echo "XCFramework not found" >&2; exit 1; }
[[ -d "$binary/ios-arm64" && -d "$binary/ios-arm64-simulator" && -d "$binary/macos-arm64_x86_64" ]] || { echo "Required slices are missing" >&2; exit 1; }
slice_count=$(find "$binary" -mindepth 1 -maxdepth 1 -type d \( -name 'ios-*' -o -name 'macos-*' \) | wc -l | tr -d ' ')
[[ "$slice_count" == 3 ]] || { echo "Unexpected XCFramework slice count: $slice_count" >&2; exit 1; }

check_common() {
  local framework="$1" plist="$2" expected_archs="$3"
  file "$framework/MediaPipeTasksVisionC" | grep -q 'dynamically linked' || { echo "Not dynamic: $framework" >&2; exit 1; }
  [[ "$(lipo -archs "$framework/MediaPipeTasksVisionC" | tr ' ' '\n' | sort | xargs)" == "$expected_archs" ]] || { echo "Unexpected architecture: $framework" >&2; exit 1; }
  plutil -extract CFBundlePackageType raw -o - "$plist" | grep -q '^FMWK$' || { echo "Invalid framework package type" >&2; exit 1; }
  plutil -extract CFBundleExecutable raw -o - "$plist" | grep -q '^MediaPipeTasksVisionC$' || { echo "Invalid executable name" >&2; exit 1; }
  plutil -extract CFBundleIdentifier raw -o - "$plist" | grep -q '^com.vcamapp.mediapipe.tasks.vision.c$' || { echo "Invalid bundle identifier" >&2; exit 1; }
  plutil -extract CFBundleShortVersionString raw -o - "$plist" | grep -q "^${PACKAGE_VERSION//./\\.}$" || { echo "Invalid framework version" >&2; exit 1; }
  plutil -extract CFBundleVersion raw -o - "$plist" | grep -q "^${PACKAGE_BUILD}$" || { echo "Invalid framework build" >&2; exit 1; }
  local dependencies
  # Only the tab-indented lines are load commands; the header lines (one per
  # architecture) carry the file's own path, which lives under .build-artifacts.
  dependencies=$(otool -L "$framework/MediaPipeTasksVisionC" | grep $'^\t')
  ! grep -Eiq '\.build-artifacts|Bazel|DerivedData|/tmp/|/Users/.*/workspace' <<< "$dependencies" || { echo "Build-path dependency found: $framework" >&2; exit 1; }
}

check_symbols() {
  local binary_file="$1" arch="$2"
  local symbols
  symbols=$(nm -gU -arch "$arch" "$binary_file")
  for symbol in $REQUIRED_C_SYMBOLS; do
    grep -q " _${symbol}\$" <<< "$symbols" || { echo "Missing public symbol: $symbol ($binary_file, $arch)" >&2; exit 1; }
  done
}

# App Store Connect scans ObjC class names for SDKs on Apple's "commonly used
# third-party SDK" list and rejects statically linked copies for lacking a
# signature (ITMS-91065). Google's internal builds of MediaPipe link
# GTMSessionFetcher and GoogleToolboxForMac into their telemetry client.
check_no_listed_sdk_classes() {
  local binary_file="$1"
  local classes
  classes=$(otool -ov "$binary_file" | awk '/^ +name +0x/ {print $3}' | grep -E '^(GTM|GIP|IonNetworkHelper)' | sort -u || true)
  [[ -z "$classes" ]] || { echo "Listed third-party SDK classes found in $binary_file:" >&2; echo "$classes" >&2; exit 1; }
}

check_dsym() {
  local slice="$1" binary_file="$2"
  local dsym="$binary/$slice/dSYMs/MediaPipeTasksVisionC.framework.dSYM"
  [[ -d "$dsym" ]] || { echo "Missing dSYM: $slice" >&2; exit 1; }
  # Compare per-architecture UUID sets; universal binaries carry one per slice.
  local binary_uuids dsym_uuids
  binary_uuids=$(dwarfdump --uuid "$binary_file" | awk '{print $2, $3}' | sort)
  dsym_uuids=$(dwarfdump --uuid "$dsym" | awk '{print $2, $3}' | sort)
  [[ -n "$binary_uuids" && "$binary_uuids" == "$dsym_uuids" ]] || { echo "dSYM UUID mismatch: $slice" >&2; exit 1; }
}

# OpenCV must be statically linked; an external dylib dependency would force
# consumers to ship or install OpenCV themselves.
check_static_opencv() {
  local opencv_deps
  opencv_deps=$(otool -L "$1" | grep -i opencv || true)
  [[ -z "$opencv_deps" ]] || { echo "$1 must not depend on external OpenCV dylibs:" >&2; echo "$opencv_deps" >&2; exit 1; }
}

# --- iOS slices (shallow framework bundles) ----------------------------------
for slice in ios-arm64 ios-arm64-simulator; do
  framework="$binary/$slice/MediaPipeTasksVisionC.framework"
  [[ -f "$framework/Info.plist" && -f "$framework/Headers/MediaPipeTasksVisionC.h" && -f "$framework/Modules/module.modulemap" ]] || { echo "Incomplete framework bundle: $framework" >&2; exit 1; }
  check_common "$framework" "$framework/Info.plist" arm64
  plutil -extract MinimumOSVersion raw -o - "$framework/Info.plist" | grep -q "^${MINIMUM_IOS_VERSION//./\\.}$" || { echo "Invalid minimum OS: $slice" >&2; exit 1; }
  install_name=$(otool -D "$framework/MediaPipeTasksVisionC" | tail -1)
  [[ "$install_name" == '@rpath/MediaPipeTasksVisionC.framework/MediaPipeTasksVisionC' ]] || { echo "Invalid install name: $install_name" >&2; exit 1; }
  check_dsym "$slice" "$framework/MediaPipeTasksVisionC"
  check_no_listed_sdk_classes "$framework/MediaPipeTasksVisionC"
  check_static_opencv "$framework/MediaPipeTasksVisionC"
done
check_symbols "$binary/ios-arm64/MediaPipeTasksVisionC.framework/MediaPipeTasksVisionC" arm64

# --- macOS slice (versioned framework bundle: Versions/A) ---------------------
# Universal: arm64 carries the MediaPipe implementation, x86_64 is the
# link-only stub (builder/x86_64-stub).
framework="$binary/macos-arm64_x86_64/MediaPipeTasksVisionC.framework"
versioned="$framework/Versions/A"
[[ -d "$versioned" ]] || { echo "macOS framework is not a versioned bundle: $framework" >&2; exit 1; }
[[ -f "$versioned/Resources/Info.plist" && -f "$versioned/Headers/MediaPipeTasksVisionC.h" && -f "$versioned/Modules/module.modulemap" ]] || { echo "Incomplete framework bundle: $framework" >&2; exit 1; }
[[ -L "$framework/MediaPipeTasksVisionC" && -L "$framework/Headers" ]] || { echo "macOS framework top-level symlinks are missing" >&2; exit 1; }
check_common "$framework" "$versioned/Resources/Info.plist" 'arm64 x86_64'
plutil -extract LSMinimumSystemVersion raw -o - "$versioned/Resources/Info.plist" | grep -q "^${MINIMUM_MACOS_VERSION//./\\.}$" || { echo "Invalid minimum macOS version" >&2; exit 1; }
install_name=$(otool -D "$framework/MediaPipeTasksVisionC" | tail -1)
[[ "$install_name" == '@rpath/MediaPipeTasksVisionC.framework/Versions/A/MediaPipeTasksVisionC' ]] || { echo "Invalid install name: $install_name" >&2; exit 1; }
check_dsym macos-arm64_x86_64 "$framework/MediaPipeTasksVisionC"
check_symbols "$framework/MediaPipeTasksVisionC" arm64
otool -l -arch x86_64 "$framework/MediaPipeTasksVisionC" | grep -A3 'LC_BUILD_VERSION' | grep -q "minos ${MINIMUM_MACOS_VERSION%%.*}\." || { echo "Invalid x86_64 minimum macOS version" >&2; exit 1; }
check_static_opencv "$framework/MediaPipeTasksVisionC"
# The x86_64 slice must stay a link-only stub: no MediaPipe or OpenCV
# implementation may leak in, and it must depend on system libraries only.
if nm -arch x86_64 "$framework/MediaPipeTasksVisionC" | grep -Eq '__ZN9mediapipe|__ZN2cv|_Mp[A-Z]'; then
  echo "x86_64 slice contains MediaPipe/OpenCV implementation symbols" >&2
  exit 1
fi
stub_deps=$(otool -L -arch x86_64 "$framework/MediaPipeTasksVisionC" | tail -n +3 | awk '{print $1}')
while IFS= read -r dependency; do
  [[ "$dependency" == /usr/lib/* || "$dependency" == /System/Library/Frameworks/* ]] || { echo "Unexpected x86_64 stub dependency: $dependency" >&2; exit 1; }
done <<< "$stub_deps"
