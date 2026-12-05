#!/usr/bin/env bash
set -euo pipefail
root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$root_dir/config/versions.env"
macos_framework="$root_dir/.build-artifacts/MediaPipeTasksVisionC.xcframework/macos-arm64_x86_64"
[[ -d "$macos_framework" ]] || { echo "Build the XCFramework first." >&2; exit 1; }
"$root_dir/scripts/prepare-smoke-test.sh"

# x86_64 stub: an executable must link against the stub slice, and (when
# Rosetta is available) dyld must load it.
stub_smoke="$root_dir/.build-artifacts/stub-smoke"
printf 'int main(void) { return 0; }\n' | xcrun clang -x c - \
  -target "x86_64-apple-macos${MINIMUM_MACOS_VERSION}" \
  -F "$macos_framework" -Wl,-needed_framework,MediaPipeTasksVisionC \
  -Wl,-rpath,"$macos_framework" -o "$stub_smoke"
if arch -x86_64 /usr/bin/true 2>/dev/null; then
  arch -x86_64 "$stub_smoke"
else
  echo "Rosetta is unavailable; skipped running the x86_64 stub smoke test."
fi

# Package-level validation against the just-built XCFramework: the Swift
# targets must build for both macOS architectures, the unit tests exercise the
# availability/factory API natively, and the smoke tests run inference on real
# images on macOS and the iOS Simulator.
export MEDIAPIPE_XCFRAMEWORK_PATH=".build-artifacts/MediaPipeTasksVisionC.xcframework"
for triple in "arm64-apple-macosx${MINIMUM_MACOS_VERSION}" "x86_64-apple-macosx${MINIMUM_MACOS_VERSION}"; do
  swift build --package-path "$root_dir" --triple "$triple" \
    --scratch-path "$root_dir/.build-artifacts/spm-validation" --manifest-cache none
done
export MEDIAPIPE_SMOKE_TESTS=1
swift test --package-path "$root_dir" \
  --scratch-path "$root_dir/.build-artifacts/spm-validation" --manifest-cache none

simulator_id=$(xcrun simctl list devices available | sed -n 's/.*iPhone 15 Pro (\([A-F0-9-]*\)).*/\1/p' | head -1)
[[ -n "$simulator_id" ]] || simulator_id=$(xcrun simctl list devices available | sed -n 's/.*iPhone.* (\([A-F0-9-]*\)).*/\1/p' | head -1)
[[ -n "$simulator_id" ]] || { echo "No available iOS Simulator found." >&2; exit 1; }
(cd "$root_dir" && xcodebuild test -scheme MediaPipe-Package -destination "platform=iOS Simulator,id=$simulator_id" \
  -derivedDataPath "$root_dir/.build-artifacts/smoke-dd" -only-testing:MediaPipeSmokeTests CODE_SIGNING_ALLOWED=NO)
