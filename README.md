# VCam MediaPipe Tasks Vision

An unofficial Swift Package Manager distribution of [Google MediaPipe Tasks Vision](https://github.com/google-ai-edge/mediapipe) for iOS and macOS.

The package provides:

- `MediaPipeTasksVision`
  - MediaPipe's Swift API for the vision tasks over the MediaPipe Tasks C API
    XCFramework
- `MediaPipeTasksVisionHandLandmarker`
  - The standard Hand Landmarker model and helpers for creating `HandLandmarkerOptions`
- `MediaPipeTasksVisionPoseLandmarker`
  - The Pose Landmarker (lite) model and helpers for creating `PoseLandmarkerOptions`
- `MediaPipeTasksVisionFaceLandmarker`
  - The Face Landmarker model and helpers for creating `FaceLandmarkerOptions`

## Requirements

- iOS 17 or later / macOS 14 or later
- arm64 iOS devices/simulators
- macOS: universal (arm64 + x86_64) linking, but MediaPipe inference runs
  only when executing natively on Apple Silicon — see
  [Intel Macs and Rosetta](#intel-macs-and-rosetta-x86_64)
- Xcode 26.x or later

## Installation

You can install this package with Swift Package Manager.

Select one of the following products:

| Product | Description |
|---|---|
| `MediaPipeTasksVision` | MediaPipe Tasks Vision APIs only |
| `MediaPipeTasksVisionHandLandmarker` | APIs and the bundled Hand Landmarker model |
| `MediaPipeTasksVisionPoseLandmarker` | APIs and the bundled Pose Landmarker model |
| `MediaPipeTasksVisionFaceLandmarker` | APIs and the bundled Face Landmarker model |

Select a landmarker product when using the model it bundles; the products can be
used together.

## Hand Landmarker

### Create a Hand Landmarker

The bundled product includes `hand_landmarker.task`. Applications do not need
to copy the model, locate it with `Bundle.module`, or manage its checksum.

```swift
import MediaPipeTasksVision
import MediaPipeTasksVisionHandLandmarker

let options = try HandLandmarkerModel.makeOptions(
    runningMode: .image,
    numberOfHands: 2
)

let handLandmarker = try HandLandmarker(options: options)
```

### Detect hands in a UIImage (iOS)

```swift
import MediaPipeTasksVision
import MediaPipeTasksVisionHandLandmarker
import UIKit

func detectHands(in image: UIImage) throws -> HandLandmarkerResult {
    let options = try HandLandmarkerModel.makeOptions(
        runningMode: .image
    )

    let handLandmarker = try HandLandmarker(options: options)
    let mpImage = try MPImage(uiImage: image)

    return try handLandmarker.detect(image: mpImage)
}
```

Each detected hand contains 21 normalized landmarks, world landmarks, and handedness information.

### Detect hands in a CVPixelBuffer (iOS / macOS)

On macOS there is no `UIImage`; wrap a `CVPixelBuffer` (for example the output
of a camera capture or an `NSImage` rendered into a BGRA buffer) instead:

```swift
import MediaPipeTasksVision
import MediaPipeTasksVisionHandLandmarker

func detectHands(in pixelBuffer: CVPixelBuffer) throws -> HandLandmarkerResult {
    let options = try HandLandmarkerModel.makeOptions(
        runningMode: .image
    )

    let handLandmarker = try HandLandmarker(options: options)
    let mpImage = try MPImage(pixelBuffer: pixelBuffer)

    return try handLandmarker.detect(image: mpImage)
}
```

### Live stream mode

Set the result handler before creating the `HandLandmarker`.

```swift
var options = try HandLandmarkerModel.makeOptions(
    runningMode: .liveStream,
    numberOfHands: 2
)

options.liveStreamResultHandler = { result, timestampInMilliseconds in
    // Called on a serial queue with each frame's result or error.
}

let handLandmarker = try HandLandmarker(options: options)
```

Send frames with monotonically increasing timestamps:

```swift
try handLandmarker.detectAsync(
    image: mpImage,
    timestampInMilliseconds: timestamp
)
```

When using `CVPixelBuffer` or `CMSampleBuffer`, the underlying pixel format must be `kCVPixelFormatType_32BGRA`
(or `kCVPixelFormatType_OneComponent32Float`). An IOSurface-backed BGRA buffer,
such as a camera frame, enters the graph without being copied.

### Access the bundled model

The model URL can be obtained directly when custom options are needed:

```swift
let modelURL = try HandLandmarkerModel.url

let options = HandLandmarkerOptions(
    baseOptions: BaseOptions(modelAssetPath: modelURL.path),
    runningMode: .video,
    numHands: 2
)
```

Model metadata is also available:

```swift
let metadata = try HandLandmarkerModel.metadata()

print(metadata.modelVersion)
print(metadata.testedMediaPipeVersion)
print(metadata.sha256)
```

## Pose Landmarker

### Create a Pose Landmarker

The bundled product includes `pose_landmarker_lite.task` (33 landmarks,
BlazePose GHUM).

```swift
import MediaPipeTasksVision
import MediaPipeTasksVisionPoseLandmarker

let options = try PoseLandmarkerModel.makeOptions(
    runningMode: .video,
    numberOfPoses: 1
)

let poseLandmarker = try PoseLandmarker(options: options)
```

Frames are supplied exactly like the Hand Landmarker: `MPImage(pixelBuffer:)`
on both platforms, `MPImage(uiImage:)` on iOS, and `detectAsync` with a
result handler in live stream mode.

### Pose tracking without MediaPipe types

```swift
import MediaPipeTasksVisionPoseLandmarker

guard MediaPipePoseTrackingSupport.isAvailable else {
    // Fall back to another implementation (e.g. Vision).
    return
}

let tracker = try MediaPipePoseTrackingFactory.makeTracker(
    configuration: PoseLandmarkTrackingConfiguration(numberOfPoses: 1)
)

let result = try tracker.detect(in: pixelBuffer, timestampInMilliseconds: timestamp)
for pose in result.poses {
    print(pose.landmarks.count, pose.worldLandmarks.count, pose.visibilities.count)
}
```

The tracker keeps the CPU delegate in full precision and leaves segmentation
masks off — see [macOS notes](#macos-notes) for why both matter there.

## Face Landmarker

### Create a Face Landmarker

The bundled product includes `face_landmarker.task` (Face Mesh V2): 478
landmarks, the 52 blend shape scores, and the facial transformation matrix.

```swift
import MediaPipeTasksVision
import MediaPipeTasksVisionFaceLandmarker

let options = try FaceLandmarkerModel.makeOptions(
    runningMode: .video,
    numberOfFaces: 1
)

let faceLandmarker = try FaceLandmarker(options: options)
```

Blend shapes are requested by default because they are what most callers are
after; the transformation matrix is opt-in (`outputsTransform: true`). Frames
are supplied exactly like the Hand Landmarker.

### Face tracking without MediaPipe types

```swift
import MediaPipeTasksVisionFaceLandmarker

guard MediaPipeFaceTrackingSupport.isAvailable else {
    // Fall back to another implementation (e.g. Vision).
    return
}

let tracker = try MediaPipeFaceTrackingFactory.makeTracker(
    configuration: FaceLandmarkTrackingConfiguration(numberOfFaces: 1)
)

let result = try tracker.detect(in: pixelBuffer, timestampInMilliseconds: timestamp)
for face in result.faces {
    print(face.landmarks.count, face.blendShapes[.jawOpen] ?? 0)
}
```

`blendShapes` is keyed by `FaceBlendShape`, whose 52 cases are named after the
ARKit blend shape locations (plus `neutral`), so the scores reach an
ARKit-shaped rig without a lookup table of category names.

## Using a custom model

Use the `MediaPipeTasksVision` product and provide an absolute path to your
model file:

```swift
import MediaPipeTasksVision

let options = HandLandmarkerOptions(
    baseOptions: BaseOptions(modelAssetPath: modelURL.path),
    runningMode: .image,
    numHands: 2
)

let handLandmarker = try HandLandmarker(options: options)
```

## Hand tracking without MediaPipe types

`MediaPipeTasksVisionHandLandmarker` also provides a tracker API that hides
every MediaPipe type behind package-defined value types, which keeps app
binaries free of MediaPipe symbol references outside this package:

```swift
import MediaPipeTasksVisionHandLandmarker

guard MediaPipeHandTrackingSupport.isAvailable else {
    // Fall back to another implementation (e.g. Vision).
    return
}

let tracker = try MediaPipeHandTrackingFactory.makeTracker(
    configuration: HandLandmarkTrackingConfiguration(numberOfHands: 2)
)

let result = try tracker.detect(in: pixelBuffer, timestampInMilliseconds: timestamp)
for hand in result.hands {
    print(hand.handedness, hand.landmarks.count)
}
```

## How the binaries are built

Every slice (iOS device, iOS simulator, macOS) of the C API framework is
built from upstream MediaPipe sources plus the patches in
[`source/`](source/README.md), with OpenCV statically linked, and the Swift
API is upstream's, patched the same way and compiled from source by the
package. Google ships no macOS binaries, and building iOS from the same
sources lets camera frames (BGRA `CVPixelBuffer`s) enter the graph without the
CPU copies of the official binaries.

## macOS notes

- Inference runs on the CPU (XNNPACK) by default; the Metal GPU delegate is
  opt-in per tracker.
- The CPU delegate runs models in full precision unless a task opts into FP16
  through `MEDIAPIPE_XNNPACK_FORCE_FP16=1`. The bundled hand tracker opts in
  (~1.8x faster, ~1% landmark drift); the pose tracker must not, because its
  detector stops producing detections in FP16; the face tracker gains neither
  speed nor drift from it and stays in full precision.
- Pose segmentation masks are unavailable: the mask branch of the graph uses
  shaders that the macOS OpenGL context (2.1) rejects, so `PoseLandmarker` is
  only created with `outputSegmentationMasks = false`.
- `MPImage(uiImage:)` is unavailable; `MPImage.orientation` is an
  `MPImageOrientation` with the cases and raw values of
  `UIImage.Orientation` (a type alias of it on iOS).

### Intel Macs and Rosetta (x86_64)

The macOS framework is universal so that universal apps can link and launch
everywhere, but only the arm64 slice contains MediaPipe. The x86_64 slice is
a link-only stub, and the `MediaPipeTasksVision` API is compiled for arm64
only.

Check `MediaPipeHandTrackingSupport.isAvailable` (or, when using the raw
APIs, guard with `#if arch(arm64)`) before creating MediaPipe objects. The
check reflects the executing binary slice, so it is also `false` on Apple
Silicon Macs when the app runs under Rosetta.

## License

This project is licensed under the Apache License 2.0.

MediaPipe, the bundled models, and bundled third-party dependencies remain
subject to their respective licenses and notices.

See:

- [`LICENSE`](LICENSE)
- [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)

