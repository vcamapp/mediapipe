// swift-tools-version: 5.9
import PackageDescription

// Set MEDIAPIPE_XCFRAMEWORK_PATH (relative to the package root) to build
// against a locally built XCFramework instead of the released binary;
// scripts/smoke-test.sh uses this to validate unreleased artifacts.
let mediaPipeTasksVisionC: Target = if let path = Context.environment["MEDIAPIPE_XCFRAMEWORK_PATH"], !path.isEmpty {
    .binaryTarget(name: "MediaPipeTasksVisionC", path: path)
} else {
    .binaryTarget(
        name: "MediaPipeTasksVisionC",
        url: "https://github.com/vcamapp/mediapipe/releases/download/0.0.17/MediaPipeTasksVisionC.xcframework.zip",
        checksum: "ba47b0f24d701b963988ae01f6bcc64bcc27012eb3db7ad28403fb5d6f04f19d"
    )
}

let package = Package(
    name: "MediaPipe",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MediaPipeTasksVision", targets: ["MediaPipeTasksVision"]),
        .library(
            name: "MediaPipeTasksVisionHandLandmarker",
            targets: ["MediaPipeTasksVisionHandLandmarker"]
        ),
        .library(
            name: "MediaPipeTasksVisionPoseLandmarker",
            targets: ["MediaPipeTasksVisionPoseLandmarker"]
        ),
        .library(
            name: "MediaPipeTasksVisionFaceLandmarker",
            targets: ["MediaPipeTasksVisionFaceLandmarker"]
        )
    ],
    targets: [
        mediaPipeTasksVisionC,
        // Upstream's Swift API over the C API, copied by source/sync-swift-api.sh.
        .target(
            name: "MediaPipeTasksVision",
            dependencies: ["MediaPipeTasksVisionC"],
            swiftSettings: [.define("MEDIAPIPE_SINGLE_MODULE")]
        ),
        .target(name: "MediaPipeTasksVisionSupport"),
        .target(
            name: "MediaPipeTasksVisionHandLandmarker",
            dependencies: ["MediaPipeTasksVision", "MediaPipeTasksVisionSupport"],
            resources: [.copy("Resources/Models")]
        ),
        .target(
            name: "MediaPipeTasksVisionPoseLandmarker",
            dependencies: ["MediaPipeTasksVision", "MediaPipeTasksVisionSupport"],
            resources: [.copy("Resources/Models")]
        ),
        .target(
            name: "MediaPipeTasksVisionFaceLandmarker",
            dependencies: ["MediaPipeTasksVision", "MediaPipeTasksVisionSupport"],
            resources: [.copy("Resources/Models")]
        ),
        .testTarget(
            name: "MediaPipeTasksVisionHandLandmarkerTests",
            dependencies: ["MediaPipeTasksVisionHandLandmarker"]
        ),
        .testTarget(
            name: "MediaPipeTasksVisionPoseLandmarkerTests",
            dependencies: ["MediaPipeTasksVisionPoseLandmarker"]
        ),
        .testTarget(
            name: "MediaPipeTasksVisionFaceLandmarkerTests",
            dependencies: ["MediaPipeTasksVisionFaceLandmarker"]
        )
    ]
)

// Inference on real images on every slice, run by scripts/smoke-test.sh once
// scripts/prepare-smoke-test.sh has downloaded the models and images.
if Context.environment["MEDIAPIPE_SMOKE_TESTS"] == "1" {
    package.targets.append(.testTarget(
        name: "MediaPipeSmokeTests",
        dependencies: ["MediaPipeTasksVision"],
        path: "smoke-test",
        resources: [.copy("Resources")]
    ))
}
