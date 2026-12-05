import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Testing
import MediaPipeTasksVision
#if canImport(UIKit)
import UIKit
#endif

private func assertValidHandResult(_ result: HandLandmarkerResult) {
    #expect(result.landmarks.count > 0)
    #expect(result.landmarks.allSatisfy { $0.count == 21 })
    #expect(result.handedness.count == result.landmarks.count)
    #expect(result.worldLandmarks.count == result.landmarks.count)
}

private func makeHandLandmarker() throws -> HandLandmarker {
    let modelURL = try resourceURL("hand_landmarker", withExtension: "task")
    return try HandLandmarker(options: HandLandmarkerOptions(baseOptions: BaseOptions(modelAssetPath: modelURL.path)))
}

private func resourceURL(_ name: String, withExtension fileExtension: String) throws -> URL {
    try #require(Bundle.module.url(forResource: name, withExtension: fileExtension, subdirectory: "Resources"))
}

private func testImageURL(_ name: String) throws -> URL {
    try resourceURL(name, withExtension: "jpg")
}

// CVPixelBuffer is the platform-independent input path (and the only one on
// macOS, which has no UIImage). This mirrors how camera frames are consumed:
// IOSurface-backed, which is what lets every slice hand the buffer to the
// graph without a CPU copy (source/patches/0009).
private func makeBGRAPixelBuffer(contentsOf url: URL) throws -> CVPixelBuffer {
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let cgImage = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))

    var pixelBuffer: CVPixelBuffer?
    let attributes = [
        kCVPixelBufferCGImageCompatibilityKey: true,
        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
    ] as CFDictionary
    let status = CVPixelBufferCreate(
        kCFAllocatorDefault, cgImage.width, cgImage.height,
        kCVPixelFormatType_32BGRA, attributes, &pixelBuffer
    )
    #expect(status == kCVReturnSuccess)
    let buffer = try #require(pixelBuffer)

    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let context = try #require(CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: cgImage.width, height: cgImage.height,
        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
    ))
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
    return buffer
}

private func assertValidPoseResult(_ result: PoseLandmarkerResult) {
    #expect(result.landmarks.count == 1)
    #expect(result.landmarks.allSatisfy { $0.count == 33 })
    #expect(result.worldLandmarks.count == result.landmarks.count)
}

private func makePoseLandmarker(delegate: Delegate) throws -> PoseLandmarker {
    let modelURL = try resourceURL("pose_landmarker_lite", withExtension: "task")
    return try PoseLandmarker(options: PoseLandmarkerOptions(
        baseOptions: BaseOptions(modelAssetPath: modelURL.path, delegate: delegate),
        numPoses: 1
    ))
}

private func assertValidFaceResult(_ result: FaceLandmarkerResult) {
    #expect(result.faceLandmarks.count == 1)
    #expect(result.faceLandmarks.allSatisfy { $0.count == 478 })
    // The bundle's second model scores the 52 expression channels; it is the
    // only output that tells whether it ran at all.
    #expect(result.faceBlendshapes.count == result.faceLandmarks.count)
    #expect(result.faceBlendshapes.allSatisfy { $0.categories.count == 52 })
    // The scores are consumed by index, so the order is part of the contract.
    #expect(result.faceBlendshapes.first?.categories.first?.categoryName == "_neutral")
    #expect(result.faceBlendshapes.first?.categories.last?.categoryName == "noseSneerRight")
    #expect(result.facialTransformationMatrixes.allSatisfy { $0.rows == 4 && $0.columns == 4 })
}

private func makeFaceLandmarker(delegate: Delegate) throws -> FaceLandmarker {
    let modelURL = try resourceURL("face_landmarker", withExtension: "task")
    return try FaceLandmarker(options: FaceLandmarkerOptions(
        baseOptions: BaseOptions(modelAssetPath: modelURL.path, delegate: delegate),
        numFaces: 1,
        outputFaceBlendshapes: true,
        outputFacialTransformationMatrixes: true
    ))
}

// Serialized: swift-testing runs tests in parallel by default, and
// concurrent MediaPipe graphs deadlock on the simulator's shared OpenGL
// context (observed on a 3-core CI runner: every test stopped logging and
// the run never finished).
@Suite(.serialized)
struct MediaPipeSmokeTests {
    @Test func handLandmarkerDetectsFixedImageFromPixelBuffer() throws {
        let pixelBuffer = try makeBGRAPixelBuffer(contentsOf: testImageURL("hand"))
        let image = try MPImage(pixelBuffer: pixelBuffer)
        let result = try makeHandLandmarker().detect(image: image)
        assertValidHandResult(result)
    }

    #if canImport(UIKit)
    @Test func handLandmarkerDetectsFixedUIImage() throws {
        let uiImage = try #require(UIImage(contentsOfFile: testImageURL("hand").path))
        let image = try MPImage(uiImage: uiImage)
        let result = try makeHandLandmarker().detect(image: image)
        assertValidHandResult(result)
    }
    #endif

    // The CPU delegate must stay in full precision: the pose detector returns no
    // detection at all when XNNPACK runs the model in FP16.
    @Test func poseLandmarkerDetectsFixedImageOnCPU() throws {
        let pixelBuffer = try makeBGRAPixelBuffer(contentsOf: testImageURL("pose"))
        let result = try makePoseLandmarker(delegate: .cpu).detect(image: try MPImage(pixelBuffer: pixelBuffer))
        assertValidPoseResult(result)
    }

    #if os(macOS)
    // Segmentation masks are not requested, so the graph must not build its mask
    // branch: those calculators need shaders the macOS OpenGL context rejects.
    @Test func poseLandmarkerDetectsFixedImageOnGPU() throws {
        let pixelBuffer = try makeBGRAPixelBuffer(contentsOf: testImageURL("pose"))
        let result = try makePoseLandmarker(delegate: .gpu).detect(image: try MPImage(pixelBuffer: pixelBuffer))
        assertValidPoseResult(result)
    }
    #endif

    @Test func faceLandmarkerDetectsFixedImageOnCPU() throws {
        let pixelBuffer = try makeBGRAPixelBuffer(contentsOf: testImageURL("face"))
        let result = try makeFaceLandmarker(delegate: .cpu).detect(image: try MPImage(pixelBuffer: pixelBuffer))
        assertValidFaceResult(result)
    }

    #if os(macOS)
    @Test func faceLandmarkerDetectsFixedImageOnGPU() throws {
        let pixelBuffer = try makeBGRAPixelBuffer(contentsOf: testImageURL("face"))
        let result = try makeFaceLandmarker(delegate: .gpu).detect(image: try MPImage(pixelBuffer: pixelBuffer))
        assertValidFaceResult(result)
    }
    #endif
}
