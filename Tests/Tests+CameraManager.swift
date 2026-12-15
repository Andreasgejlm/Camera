//
//  Tests+CameraManager.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.


import Testing
import SwiftUI
import AVKit
@testable import MijickCamera

@MainActor @Suite("Camera Manager Tests") struct CameraManagerTests {
    var cameraManager: CameraManager = .init(
        captureSession: MockCaptureSession(),
        captureDeviceInputType: MockDeviceInput.self
    )
}

// MARK: Setup
extension CameraManagerTests {
    @Test("Setup: Waits For The Camera View") func setupWaitsForCameraView() async throws {
        // `onAppear` can start setup before SwiftUI has made the camera view.
        let setup = Task { try await cameraManager.setup() }
        await Task.sleep(seconds: 0.3)
        #expect(cameraManager.captureSession.outputs.isEmpty)

        cameraManager.initialize(in: UIView(frame: .init(origin: .zero, size: .init(width: 1000, height: 1000))))
        try await setup.value
        #expect(cameraManager.captureSession.outputs.isEmpty == false)
        #expect(cameraManager.cameraGridView.parent != nil)
    }
    @Test("Setup: Cancel Releases A Setup Waiting For The View") func cancelReleasesWaitingSetup() async throws {
        let setup = Task { try await cameraManager.setup() }
        await Task.sleep(seconds: 0.3)

        cameraManager.cancel()
        try await setup.value
        #expect(cameraManager.captureSession.outputs.isEmpty)
    }
    @Test("Setup: Default Attributes") func setupWithDefaultAttributes() async throws {
        try await setupCamera()

        #expect(cameraManager.captureSession.isRunning == true)
        #expect(cameraManager.captureSession.deviceInputs.count == 2)
        #expect(cameraManager.photoOutput.parent != nil)
        #expect(cameraManager.videoOutput.parent != nil)
        #expect(cameraManager.captureSession.outputs.count == 3)
        #expect(cameraManager.cameraView != nil)
        #expect(cameraManager.cameraLayer.isHidden == true)
        #expect(cameraManager.cameraMetalView.parent != nil)
        #expect(cameraManager.cameraGridView.parent != nil)
        #expect(cameraManager.motionManager.manager.accelerometerUpdateInterval > 0)
        #expect(cameraManager.notificationCenterManager.parent != nil)
        #expect(cameraManager.attributes.photoCaptureMode == .still)
    }
    @Test("Setup: Custom Attributes") func setupWithCustomAttributes() async throws {
        cameraManager.attributes.cameraPosition = .front
        cameraManager.attributes.zoomFactor = 2137
        cameraManager.attributes.lightMode = .on
        cameraManager.attributes.resolution = .hd1280x720
        cameraManager.attributes.frameRate = 666
        cameraManager.attributes.cameraExposure.duration = .init(value: 1, timescale: 10)
        cameraManager.attributes.cameraExposure.targetBias = 0.66
        cameraManager.attributes.cameraExposure.iso = 2000
        cameraManager.attributes.cameraExposure.mode = .custom
        cameraManager.attributes.hdrMode = .off
        cameraManager.attributes.isGridVisible = false

        try await setupCamera()

        #expect(currentDevice.uniqueID == cameraManager.frontCameraInput?.device.uniqueID)
        #expect(currentDevice.videoZoomFactor == currentDevice.maxAvailableVideoZoomFactor)
        #expect(currentDevice.lightMode == .on)
        #expect(cameraManager.captureSession.sessionPreset == .hd1280x720)
        #expect(currentDevice.activeVideoMinFrameDuration == .init(value: 1, timescale: Int32(currentDevice.maxFrameRate!)))
        #expect(currentDevice.activeVideoMaxFrameDuration == .init(value: 1, timescale: Int32(currentDevice.maxFrameRate!)))
        #expect(currentDevice.exposureDuration == .init(value: 1, timescale: 10))
        #expect(currentDevice.exposureTargetBias == 0.66)
        #expect(currentDevice.iso == currentDevice.maxISO)
        #expect(currentDevice.exposureMode == .custom)
        #expect(currentDevice.hdrMode == .off)
        #expect(cameraManager.cameraGridView.alpha == 0)

        #expect(cameraManager.attributes.zoomFactor == currentDevice.maxAvailableVideoZoomFactor)
        #expect(cameraManager.attributes.frameRate == Int32(currentDevice.maxFrameRate!))
        #expect(cameraManager.attributes.cameraExposure.iso == currentDevice.maxISO)
    }
    @Test("Setup: Recordings Are Written Without Movie Fragments") func setupDisablesMovieFragments() async throws {
        // With 10-second fragments, recordings longer than 10 seconds lost
        // their audio track (#12).
        try await setupCamera()

        #expect(cameraManager.videoOutput.output.movieFragmentInterval.isValid == false)
    }
    @Test("Setup: Audio Source Unavailable") func setupWithAudioSourceUnavailable() async throws {
        cameraManager.attributes.isAudioSourceAvailable = false
        try await setupCamera()

        #expect(cameraManager.captureSession.deviceInputs.count == 1)
    }
}

// MARK: Cancel
extension CameraManagerTests {
    @Test("Cancel Camera Session") func cancelCameraSession() async throws {
        try await setupCamera()
        cameraManager.cancel()

        #expect(cameraManager.captureSession.isRunning == false)
        #expect(cameraManager.captureSession.deviceInputs.count == 0)
        #expect(cameraManager.captureSession.outputs.count == 0)
    }

    @Test("Cancel Camera Session Clears Live Photo Temp File") func cancelCameraSessionClearsLivePhotoTempFile() async throws {
        let livePhotoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mijick-camera-test-live-photo-\(UUID().uuidString).mov")

        FileManager.default.createFile(atPath: livePhotoURL.path, contents: .init("temp".utf8))
        #expect(FileManager.default.fileExists(atPath: livePhotoURL.path))

        cameraManager.attributes.capturedMedia = MCameraMedia(
            image: UIImage(),
            metadata: nil as Data?,
            livePhotoMovieURL: livePhotoURL
        )

        cameraManager.cancel()
        #expect(FileManager.default.fileExists(atPath: livePhotoURL.path) == false)
    }
}

// MARK: Pause / Resume
extension CameraManagerTests {
    @Test("Pause: Stops Session And Keeps Pipeline") func pauseKeepsPipeline() async throws {
        try await setupCamera()
        let session = cameraManager.captureSession as? MockCaptureSession
        let outputCount = cameraManager.captureSession.outputs.count

        cameraManager.pause(.screenHidden)
        await waitForSessionQueue()

        #expect(cameraManager.captureSession.isRunning == false)
        #expect(cameraManager.cameraView.viewWithTag(.pauseCoverTag) != nil)
        #expect(cameraManager.captureSession as? MockCaptureSession === session)
        #expect(cameraManager.captureSession.deviceInputs.count == 2)
        #expect(cameraManager.captureSession.outputs.count == outputCount)
    }
    @Test("Resume: Restarts Session Without Rebuilding") func resumeRestartsSession() async throws {
        try await setupCamera()
        let outputCount = cameraManager.captureSession.outputs.count

        cameraManager.pause(.screenHidden)
        cameraManager.resume(.screenHidden)
        // No frames arrive in the simulator, so the cover lifts on its timeout.
        await Task.sleep(seconds: 2)

        #expect(cameraManager.captureSession.isRunning == true)
        #expect(cameraManager.cameraView.viewWithTag(.pauseCoverTag) == nil)
        #expect(cameraManager.captureSession.deviceInputs.count == 2)
        #expect(cameraManager.captureSession.outputs.count == outputCount)
    }
    @Test("Resume: Stays Stopped Until Every Pause Reason Is Lifted") func resumeNeedsEveryReasonLifted() async throws {
        try await setupCamera()

        cameraManager.pause(.screenHidden)
        cameraManager.pauseSession()
        cameraManager.resumeSession()
        await waitForSessionQueue()
        #expect(cameraManager.captureSession.isRunning == false)

        cameraManager.resume(.screenHidden)
        await waitForSessionQueue()
        #expect(cameraManager.captureSession.isRunning == true)
    }
    @Test("Setup: Second Call Does Not Rebuild") func setupTwiceDoesNotRebuild() async throws {
        try await setupCamera()
        let outputCount = cameraManager.captureSession.outputs.count
        let subviewCount = cameraManager.cameraView.subviews.count
        try await cameraManager.setup()

        #expect(cameraManager.captureSession.deviceInputs.count == 2)
        #expect(cameraManager.captureSession.outputs.count == outputCount)
        #expect(cameraManager.cameraView.subviews.count == subviewCount)
    }
    @Test("Pause Before Setup: Session Starts Stopped") func pauseBeforeSetup() async throws {
        cameraManager.pauseSession()
        try await setupCamera()

        #expect(cameraManager.captureSession.isRunning == false)
    }
}

// MARK: Set Camera Output
extension CameraManagerTests {
    @Test("Set Camera Output") func setCameraOutput() async throws {
        try await setupCamera()

        cameraManager.setOutputType(.photo)
        #expect(cameraManager.attributes.outputType == .photo)

        cameraManager.setOutputType(.video)
        #expect(cameraManager.attributes.outputType == .video)
    }

    @Test("Set Photo Capture Mode") func setPhotoCaptureMode() async throws {
        try await setupCamera()

        cameraManager.setPhotoCaptureMode(.livePhoto)
        #expect(cameraManager.attributes.photoCaptureMode == .livePhoto)

        cameraManager.setPhotoCaptureMode(.still)
        #expect(cameraManager.attributes.photoCaptureMode == .still)
    }
}

// MARK: Set Camera Position
extension CameraManagerTests {
    @Test("Set Camera Position") func setCameraPosition() async throws {
        try await setupCamera()

        try await cameraManager.setCameraPosition(.front)
        #expect(cameraManager.captureSession.deviceInputs.count == 2)
        #expect(currentDevice.uniqueID == cameraManager.frontCameraInput?.device.uniqueID)
        #expect(cameraManager.attributes.cameraPosition == .front)

        await Task.sleep(seconds: 0.5)

        try await cameraManager.setCameraPosition(.back)
        #expect(cameraManager.captureSession.deviceInputs.count == 2)
        #expect(currentDevice.uniqueID == cameraManager.backCameraInput?.device.uniqueID)
        #expect(cameraManager.attributes.cameraPosition == .back)

        await Task.sleep(seconds: 0.5)

        try cameraManager.setCameraZoomFactor(3.2)
        try await cameraManager.setCameraPosition(.front)
        #expect(currentDevice.videoZoomFactor == 1)
        #expect(cameraManager.attributes.zoomFactor == 1)
    }
}

// MARK: Set Camera Zoom
extension CameraManagerTests {
    @Test("Set Camera Zoom") func setCameraZoom() async throws {
        try await setupCamera()

        try cameraManager.setCameraZoomFactor(2.137)
        #expect(currentDevice.videoZoomFactor == 2.137)
        #expect(cameraManager.attributes.zoomFactor == 2.137)

        try cameraManager.setCameraZoomFactor(0.2137)
        #expect(currentDevice.videoZoomFactor == currentDevice.minAvailableVideoZoomFactor)
        #expect(cameraManager.attributes.zoomFactor == currentDevice.minAvailableVideoZoomFactor)

        try cameraManager.setCameraZoomFactor(213.7)
        #expect(currentDevice.videoZoomFactor == currentDevice.maxAvailableVideoZoomFactor)
        #expect(cameraManager.attributes.zoomFactor == currentDevice.maxAvailableVideoZoomFactor)
    }

    @Test("Ramp Zoom Clamps To Bounds") func rampZoomClampsToBounds() async throws {
        try await setupCamera()

        try cameraManager.rampZoom(to: 213.7)
        #expect(currentDevice.videoZoomFactor == currentDevice.maxAvailableVideoZoomFactor)
        #expect(cameraManager.attributes.zoomFactor == currentDevice.maxAvailableVideoZoomFactor)

        try cameraManager.rampZoom(to: 0.2)
        #expect(currentDevice.videoZoomFactor == currentDevice.minAvailableVideoZoomFactor)
        #expect(cameraManager.attributes.zoomFactor == currentDevice.minAvailableVideoZoomFactor)
    }

    @Test("Ramp Zoom Publishes Clamped Target") func rampZoomPublishesClampedTarget() async throws {
        try await setupCamera()

        try cameraManager.rampZoom(to: 50)
        #expect(cameraManager.attributes.zoomFactor == currentDevice.maxAvailableVideoZoomFactor)
        #expect(cameraManager.attributes.zoomFactor != 50)
    }
}

// MARK: Set Camera Focus
extension CameraManagerTests {
    @Test("Set Camera Focus") func setCameraFocus() async throws {
        try await setupCamera()

        let point = CGPoint(x: 213.7, y: 21.37)
        let expectedPoint = CGPoint(x: point.y / cameraManager.cameraView.frame.height, y: 1 - point.x / cameraManager.cameraView.frame.width)

        try cameraManager.setCameraFocus(at: point)
        #expect(currentDevice.focusPointOfInterest == expectedPoint)
        #expect(currentDevice.exposurePointOfInterest == expectedPoint)
        #expect(currentDevice.focusMode == .autoFocus)
        #expect(currentDevice.exposureMode == .autoExpose)
        #expect(cameraManager.cameraView.subviews.filter { $0.tag == .focusIndicatorTag }.count == 1)
    }
}

// MARK: Focus & Exposure Lock
extension CameraManagerTests {
    @Test("Lock Focus And Exposure") func lockFocusAndExposure() async throws {
        try await setupCamera()

        let point = CGPoint(x: 400, y: 300)
        try cameraManager.lockFocusAndExposure(at: point)
        #expect(cameraManager.attributes.isFocusExposureLocked == true)
        #expect(currentDevice.focusPointOfInterest == cameraManager.convertTouchPointToFocusPoint(point))
        #expect(currentDevice.exposurePointOfInterest == cameraManager.convertTouchPointToFocusPoint(point))
        #expect(currentDevice.focusMode == .autoFocus)
        #expect(currentDevice.exposureMode == .autoExpose)
        #expect(currentDevice.isSubjectAreaChangeMonitoringEnabled == false)
        #expect(cameraManager.cameraMetalView.focusIndicatorView?.isLocked == true)

        // A change of scene does not undo the lock.
        cameraManager.resetCameraFocusToContinuousAutoFocus()
        #expect(currentDevice.focusMode == .autoFocus)
        #expect(cameraManager.attributes.isFocusExposureLocked == true)
    }
    @Test("Letting Go Before The Lock Takes Leaves A Tap To Focus") func holdReleasedEarly() async throws {
        try await setupCamera()

        try cameraManager.beginFocusExposureLock(at: .init(x: 400, y: 300))
        #expect(cameraManager.isFocusExposureLockPending == true)
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
        #expect(currentDevice.isSubjectAreaChangeMonitoringEnabled == false)
        #expect(cameraManager.cameraMetalView.focusIndicatorView?.state == .pendingLock)

        cameraManager.cancelPendingFocusExposureLock()
        #expect(cameraManager.isFocusExposureLockPending == false)
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
        #expect(currentDevice.isSubjectAreaChangeMonitoringEnabled == true)
        #expect(cameraManager.cameraMetalView.focusIndicatorView?.state == .focused)

        // A commit after letting go does nothing.
        cameraManager.commitFocusExposureLock()
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
    }
    @Test("Tap Ends Focus And Exposure Lock") func tapEndsLock() async throws {
        try await setupCamera()

        try cameraManager.lockFocusAndExposure(at: .init(x: 400, y: 300))
        try cameraManager.setCameraFocus(at: .init(x: 100, y: 100))
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
        #expect(currentDevice.isSubjectAreaChangeMonitoringEnabled == true)
        #expect(cameraManager.cameraMetalView.focusIndicatorView?.isLocked == false)
        #expect(cameraManager.cameraView.subviews.filter { $0.tag == .focusIndicatorTag }.count == 1)
    }
    @Test("Release Focus And Exposure Lock") func releaseLock() async throws {
        try await setupCamera()

        try cameraManager.lockFocusAndExposure(at: .init(x: 400, y: 300))
        cameraManager.releaseFocusExposureLock()
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
        #expect(currentDevice.focusMode == .continuousAutoFocus)
        #expect(currentDevice.exposureMode == .continuousAutoExposure)
        #expect(cameraManager.cameraMetalView.isFocusIndicatorVisible == false)
    }
    @Test("Focus And Exposure Lock Respects Disabled Controls") func lockDisabled() async throws {
        try await setupCamera()

        try cameraManager.lockFocusAndExposure(at: .init(x: 400, y: 300))
        cameraManager.setFocusExposureControlsEnabled(false)
        #expect(cameraManager.attributes.isFocusExposureLocked == false)

        try cameraManager.lockFocusAndExposure(at: .init(x: 400, y: 300))
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
    }
    @Test("Camera Flip Ends Focus And Exposure Lock") func flipEndsLock() async throws {
        try await setupCamera()

        try cameraManager.setExposureTargetBias(0.5)
        try cameraManager.lockFocusAndExposure(at: .init(x: 400, y: 300))
        cameraManager.beginExposureAdjustment()
        cameraManager.updateExposureAdjustment(translation: -CameraManager.exposureDragPointsPerEV)
        cameraManager.endExposureAdjustment()
        let backDevice = currentDevice

        try await cameraManager.setCameraPosition(.front)
        #expect(cameraManager.attributes.isFocusExposureLocked == false)
        #expect(cameraManager.cameraMetalView.isFocusIndicatorVisible == false)
        // The back camera is left unlocked, at the host's own bias.
        #expect(backDevice.focusMode == .continuousAutoFocus)
        #expect(backDevice.isSubjectAreaChangeMonitoringEnabled == false)
        #expect(backDevice.exposureTargetBias == 0.5)

        // The flip animation blocks another flip until it has finished.
        await Task.sleep(seconds: 0.6)
        try await cameraManager.setCameraPosition(.back)
        #expect(cameraManager.attributes.cameraPosition == .back)
        #expect(cameraManager.attributes.cameraExposure.targetBias == 0.5)
    }
}

// MARK: Exposure Sun
extension CameraManagerTests {
    @Test("Exposure Sun Adds To The Exposure Bias") func exposureSunAddsToBias() async throws {
        try await setupCamera()
        try cameraManager.setExposureTargetBias(0.5)

        #expect(cameraManager.canAdjustExposureWithSun == false)
        try cameraManager.setCameraFocus(at: .init(x: 400, y: 300))
        #expect(cameraManager.canAdjustExposureWithSun == true)

        // Dragging up brightens; the host's own bias is left as it was.
        cameraManager.beginExposureAdjustment()
        #expect(cameraManager.cameraMetalView.isAdjustingExposure == true)
        cameraManager.updateExposureAdjustment(translation: -CameraManager.exposureDragPointsPerEV)
        #expect(currentDevice.exposureTargetBias == 1.5)
        #expect(cameraManager.attributes.cameraExposure.targetBias == 0.5)
        cameraManager.endExposureAdjustment()
        #expect(cameraManager.cameraMetalView.isAdjustingExposure == false)

        // The change is capped, and a second drag continues from the first.
        cameraManager.beginExposureAdjustment()
        cameraManager.updateExposureAdjustment(translation: -10 * CameraManager.exposureDragPointsPerEV)
        cameraManager.endExposureAdjustment()
        #expect(currentDevice.exposureTargetBias == 0.5 + CameraManager.maxExposureBiasOffset)
        #expect(cameraManager.cameraMetalView.focusIndicatorView?.exposureFraction == 1)

        // Changing the host's bias keeps the sun's change on top.
        try cameraManager.setExposureTargetBias(1)
        #expect(currentDevice.exposureTargetBias == 1 + CameraManager.maxExposureBiasOffset)

        // A new tap starts over from the host's bias.
        try cameraManager.setCameraFocus(at: .init(x: 100, y: 100))
        #expect(currentDevice.exposureTargetBias == 1)
    }
    @Test("Exposure Drag Starts Only Near The Focus Square") func exposureDragArea() async throws {
        try await setupCamera()
        let margin = CameraFocusIndicatorContainer.exposureDragMargin

        // The default square is 90 pt; its sun reaches 34 pt past the trailing
        // edge and the sun's line 33.5 pt above and below the square.
        let area = CameraFocusIndicatorContainer.exposureDragArea(size: 90, sunSide: .trailing)
        #expect(area == CGRect(x: -margin, y: -33.5 - margin, width: 124 + 2 * margin, height: 157 + 2 * margin))
        let mirrored = CameraFocusIndicatorContainer.exposureDragArea(size: 90, sunSide: .leading)
        #expect(mirrored == area.offsetBy(dx: -34, dy: 0))

        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 200, y: 300)) == false)
        try cameraManager.setCameraFocus(at: .init(x: 200, y: 300))

        // On the square, on the sun, and inside the margin.
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 200, y: 300)) == true)
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 268, y: 300)) == true)
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 140, y: 200)) == true)
        // Elsewhere on the preview.
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 120, y: 300)) == false)
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 310, y: 300)) == false)
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 200, y: 190)) == false)
        #expect(cameraManager.canAdjustExposureWithSun(from: .init(x: 200, y: 420)) == false)
    }
    @Test("Exposure Sun Unavailable When Controls Disabled") func exposureSunDisabled() async throws {
        try await setupCamera()
        cameraManager.setFocusExposureControlsEnabled(false)

        try cameraManager.setCameraFocus(at: .init(x: 400, y: 300))
        #expect(cameraManager.canAdjustExposureWithSun == false)
    }
}

// MARK: Photo Aspect Ratio
extension CameraManagerTests {
    @Test("Photo Aspect Ratio: Crop Rect") func photoAspectRatioCropRect() {
        // Portrait 3:4 stills.
        #expect(PhotoAspectRatioCrop.cropRect(width: 3024, height: 4032, longToShortRatio: CameraAspectRatio.square.longToShortRatio) == .init(x: 0, y: 504, width: 3024, height: 3024))
        #expect(PhotoAspectRatioCrop.cropRect(width: 3024, height: 4032, longToShortRatio: CameraAspectRatio.sixteenByNine.longToShortRatio) == .init(x: 378, y: 0, width: 2268, height: 4032))
        #expect(PhotoAspectRatioCrop.cropRect(width: 3024, height: 4032, longToShortRatio: CameraAspectRatio.fourByThree.longToShortRatio) == nil)
        // Landscape sensor pixels.
        #expect(PhotoAspectRatioCrop.cropRect(width: 4032, height: 3024, longToShortRatio: CameraAspectRatio.sixteenByNine.longToShortRatio) == .init(x: 0, y: 378, width: 4032, height: 2268))
        // A 16:9 still asked for 4:3 loses width instead.
        #expect(PhotoAspectRatioCrop.cropRect(width: 1920, height: 1080, longToShortRatio: CameraAspectRatio.fourByThree.longToShortRatio) == .init(x: 240, y: 0, width: 1440, height: 1080))
    }
    @Test("Photo Aspect Ratio: Image And Metadata") func photoAspectRatioImageAndMetadata() throws {
        let image = UIGraphicsImageRenderer(size: .init(width: 400, height: 300), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { _ in }
        let rotated = UIImage(cgImage: try #require(image.cgImage), scale: 1, orientation: .right)
        let metadata: [String: Any] = [
            kCGImagePropertyPixelWidth as String: 400,
            kCGImagePropertyPixelHeight as String: 300,
            kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifPixelXDimension as String: 400, kCGImagePropertyExifPixelYDimension as String: 300]
        ]

        let (cropped, croppedMetadata) = PhotoAspectRatioCrop.apply(.square, to: rotated, metadata: metadata)
        #expect(cropped?.cgImage?.width == 300)
        #expect(cropped?.cgImage?.height == 300)
        #expect(cropped?.imageOrientation == .right)
        #expect(croppedMetadata?[kCGImagePropertyPixelWidth as String] as? Int == 300)
        let exif = croppedMetadata?[kCGImagePropertyExifDictionary as String] as? [String: Any]
        #expect(exif?[kCGImagePropertyExifPixelXDimension as String] as? Int == 300)

        let untouched = PhotoAspectRatioCrop.apply(nil, to: rotated, metadata: metadata)
        #expect(untouched.image === rotated)
    }
    @Test("Photo Aspect Ratio: Captured Photo Is Cropped") func photoAspectRatioCapture() async throws {
        try await setupCamera()

        cameraManager.setPhotoAspectRatio(.square)
        #expect(cameraManager.attributes.photoAspectRatio == .square)
        cameraManager.captureOutput()
        let image = try #require(cameraManager.attributes.capturedMedia?.image)
        #expect(image.size.width == image.size.height)
    }
    @Test("Focus Point Accounts For The Cropped Preview") func focusPointInCroppedPreview() {
        // A portrait 3:4 frame shown in a square view loses its top and bottom.
        let viewSize = CGSize(width: 300, height: 300)
        let frameSize = CGSize(width: 3024, height: 4032)
        let centre = CameraManager.focusPoint(for: .init(x: 150, y: 150), viewSize: viewSize, frameSize: frameSize)
        #expect(centre == .init(x: 0.5, y: 0.5))
        let top = CameraManager.focusPoint(for: .init(x: 150, y: 0), viewSize: viewSize, frameSize: frameSize)
        #expect(abs(top.x - 0.125) < 0.0001)
        // Without a frame, the view is taken to show all of it.
        #expect(CameraManager.focusPoint(for: .init(x: 150, y: 0), viewSize: viewSize, frameSize: nil) == .init(x: 0, y: 0.5))
    }
}

// MARK: Capture Timer
extension CameraManagerTests {
    @Test("Capture Timer Counts Down Then Captures") func captureTimerCountsDown() async throws {
        try await setupCamera()
        cameraManager.captureCountdownTickInterval = 0.2
        cameraManager.setCaptureTimer(.threeSeconds)

        cameraManager.captureOutput()
        #expect(cameraManager.attributes.captureCountdown == 3)
        #expect(cameraManager.attributes.capturedMedia == nil)

        await Task.sleep(seconds: 0.3)
        #expect(cameraManager.attributes.captureCountdown == 2)

        await Task.sleep(seconds: 0.6)
        #expect(cameraManager.attributes.captureCountdown == nil)
        #expect(cameraManager.attributes.capturedMedia != nil)
    }
    @Test("Capture Timer: Shutter Again Cancels") func captureTimerCancels() async throws {
        try await setupCamera()
        cameraManager.captureCountdownTickInterval = 0.2
        cameraManager.setCaptureTimer(.threeSeconds)

        cameraManager.captureOutput()
        cameraManager.captureOutput()
        #expect(cameraManager.attributes.captureCountdown == nil)

        await Task.sleep(seconds: 0.8)
        #expect(cameraManager.attributes.capturedMedia == nil)

        // Pausing the camera cancels one as well.
        cameraManager.captureOutput()
        cameraManager.pause(.host)
        #expect(cameraManager.isCaptureCountdownRunning == false)
        #expect(cameraManager.attributes.captureCountdown == nil)
    }
    @Test("Capture Timer: Start Recording Cancels The Countdown") func captureTimerStartRecording() async throws {
        try await setupCamera()
        cameraManager.captureCountdownTickInterval = 0.2
        cameraManager.setCaptureTimer(.threeSeconds)

        cameraManager.captureOutput()
        cameraManager.startRecording()
        #expect(cameraManager.isCaptureCountdownRunning == false)
        #expect(cameraManager.attributes.captureCountdown == nil)

        // Setting the same output type again leaves a countdown running.
        cameraManager.stopRecording()
        cameraManager.captureOutput()
        cameraManager.setOutputType(cameraManager.attributes.outputType)
        #expect(cameraManager.isCaptureCountdownRunning == true)
        cameraManager.cancelCaptureCountdown()
    }
    @Test("Capture Timer: Off Captures At Once") func captureTimerOff() async throws {
        try await setupCamera()

        cameraManager.captureOutput()
        #expect(cameraManager.attributes.captureCountdown == nil)
        #expect(cameraManager.attributes.capturedMedia != nil)
    }
}

// MARK: Set Flash Mode
extension CameraManagerTests {
    @Test("Set Flash Mode") func setFlashMode() async throws {
        try await setupCamera()

        cameraManager.setFlashMode(.on)
        #expect(cameraManager.attributes.flashMode == .on)

        cameraManager.setFlashMode(.auto)
        #expect(cameraManager.attributes.flashMode == .auto)

        cameraManager.setFlashMode(.off)
        #expect(cameraManager.attributes.flashMode == .off)
    }
}

// MARK: Set Light Mode
extension CameraManagerTests {
    @Test("Set Light Mode") func setLightMode() async throws {
        try await setupCamera()

        try cameraManager.setLightMode(.on)
        #expect(currentDevice.lightMode == .on)
        #expect(cameraManager.attributes.lightMode == .on)

        try cameraManager.setLightMode(.off)
        #expect(currentDevice.lightMode == .off)
        #expect(cameraManager.attributes.lightMode == .off)
    }
}

// MARK: Set Mirror Output
extension CameraManagerTests {
    @Test("Set Mirror Output") func setMirrorOutput() async throws {
        try await setupCamera()

        cameraManager.setMirrorOutput(true)
        #expect(cameraManager.attributes.mirrorOutput == true)

        cameraManager.setMirrorOutput(false)
        #expect(cameraManager.attributes.mirrorOutput == false)
    }
}

// MARK: Set Grid Visibility
extension CameraManagerTests {
    @Test("Set Grid Visibility") func setGridVisibility() async throws {
        try await setupCamera()

        cameraManager.setGridVisibility(true)
        #expect(cameraManager.cameraGridView.alpha == 1)
        #expect(cameraManager.attributes.isGridVisible == true)

        cameraManager.setGridVisibility(false)
        #expect(cameraManager.cameraGridView.alpha == 0)
        #expect(cameraManager.attributes.isGridVisible == false)
    }
}

// MARK: Set Auto Macro Mode
extension CameraManagerTests {
    @Test("Set Auto Macro Mode") func setAutoMacroMode() async throws {
        try await setupCamera()
        #expect(cameraManager.attributes.isAutoMacroModeEnabled == true)

        cameraManager.setAutoMacroMode(false)
        #expect(cameraManager.attributes.isAutoMacroModeEnabled == false)
        #expect(cameraManager.macroStateObserver.isAutoMacroModeEnabled == false)
        #expect(cameraManager.attributes.isMacroMode == false)

        cameraManager.setAutoMacroMode(true)
        #expect(cameraManager.attributes.isAutoMacroModeEnabled == true)
        #expect(cameraManager.macroStateObserver.isAutoMacroModeEnabled == true)
    }
}

// MARK: Set Camera Filters
extension CameraManagerTests {
    @Test("Set Camera Filters") func setCameraFilters() async throws {
        try await setupCamera()

        cameraManager.setCameraFilters([.init(name: "CISepiaTone")!])
        #expect(cameraManager.attributes.cameraFilters.count == 1)
    }
}

// MARK: Set Exposure Mode
extension CameraManagerTests {
    @Test("Set Exposure Mode") func setExposureMode() async throws {
        try await setupCamera()

        try cameraManager.setExposureMode(.continuousAutoExposure)
        #expect(currentDevice.exposureMode == .continuousAutoExposure)
        #expect(cameraManager.attributes.cameraExposure.mode == .continuousAutoExposure)

        try cameraManager.setExposureMode(.autoExpose)
        #expect(currentDevice.exposureMode == .autoExpose)
        #expect(cameraManager.attributes.cameraExposure.mode == .autoExpose)

        try cameraManager.setExposureMode(.custom)
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.mode == .custom)
    }
}

// MARK: Set Exposure Duration
extension CameraManagerTests {
    @Test("Set Exposure Duration") func setExposureDuration() async throws {
        try await setupCamera()

        try cameraManager.setExposureDuration(.init(value: 1, timescale: 33))
        #expect(currentDevice.exposureDuration == .init(value: 1, timescale: 33))
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.duration == .init(value: 1, timescale: 33))

        try cameraManager.setExposureDuration(.init(value: 1, timescale: 100000))
        #expect(currentDevice.exposureDuration == currentDevice.minExposureDuration)
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.duration == currentDevice.minExposureDuration)

        try cameraManager.setExposureDuration(.init(value: 1, timescale: 2))
        #expect(currentDevice.exposureDuration == currentDevice.maxExposureDuration)
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.duration == currentDevice.maxExposureDuration)
    }
}

// MARK: Set ISO
extension CameraManagerTests {
    @Test("Set ISO") func setISO() async throws {
        try await setupCamera()

        try cameraManager.setISO(1)
        #expect(currentDevice.iso == 1)
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.iso == 1)

        try cameraManager.setISO(-2137)
        #expect(currentDevice.iso == currentDevice.minISO)
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.iso == currentDevice.minISO)

        try cameraManager.setISO(2137)
        #expect(currentDevice.iso == currentDevice.maxISO)
        #expect(currentDevice.exposureMode == .custom)
        #expect(cameraManager.attributes.cameraExposure.iso == currentDevice.maxISO)
    }
}

// MARK: Set Exposure Target Bias
extension CameraManagerTests {
    @Test("Set Exposure Target Bias") func setExposureTargetBias() async throws {
        try await setupCamera()

        try cameraManager.setExposureTargetBias(1)
        #expect(currentDevice.exposureTargetBias == 1)
        #expect(cameraManager.attributes.cameraExposure.targetBias == 1)

        try cameraManager.setExposureTargetBias(-2137)
        #expect(currentDevice.exposureTargetBias == currentDevice.minExposureTargetBias)
        #expect(cameraManager.attributes.cameraExposure.targetBias == currentDevice.minExposureTargetBias)

        try cameraManager.setExposureTargetBias(2137)
        #expect(currentDevice.exposureTargetBias == currentDevice.maxExposureTargetBias)
        #expect(cameraManager.attributes.cameraExposure.targetBias == currentDevice.maxExposureTargetBias)
    }
}

// MARK: Set HDR Mode
extension CameraManagerTests {
    @Test("Set HDR Mode") func setHDRMode() async throws {
        try await setupCamera()

        try cameraManager.setHDRMode(.on)
        #expect(currentDevice.hdrMode == .on)
        #expect(cameraManager.attributes.hdrMode == .on)

        try cameraManager.setHDRMode(.off)
        #expect(currentDevice.hdrMode == .off)
        #expect(cameraManager.attributes.hdrMode == .off)

        try cameraManager.setHDRMode(.auto)
        #expect(currentDevice.hdrMode == .auto)
        #expect(cameraManager.attributes.hdrMode == .auto)
    }
}

// MARK: Set Resolution
extension CameraManagerTests {
    @Test("Set Resolution") func setResolution() async throws {
        try await setupCamera()

        try await cameraManager.setResolution(.hd1280x720)
        #expect(cameraManager.captureSession.sessionPreset == .hd1280x720)
        #expect(cameraManager.attributes.resolution == .hd1280x720)

        try await cameraManager.setResolution(.hd1920x1080)
        #expect(cameraManager.captureSession.sessionPreset == .hd1920x1080)
        #expect(cameraManager.attributes.resolution == .hd1920x1080)

        try await cameraManager.setResolution(.cif352x288)
        #expect(cameraManager.captureSession.sessionPreset == .cif352x288)
        #expect(cameraManager.attributes.resolution == .cif352x288)
    }
}

// MARK: Set Frame Rate
extension CameraManagerTests {
    @Test("Set Frame Rate") func setFrameRate() async throws {
        try await setupCamera()

        try cameraManager.setFrameRate(45)
        #expect(currentDevice.activeVideoMinFrameDuration == .init(value: 1, timescale: 45))
        #expect(currentDevice.activeVideoMaxFrameDuration == .init(value: 1, timescale: 45))
        #expect(cameraManager.attributes.frameRate == 45)

        try cameraManager.setFrameRate(10)
        #expect(currentDevice.activeVideoMinFrameDuration.timescale == Int32(currentDevice.minFrameRate!))
        #expect(currentDevice.activeVideoMaxFrameDuration.timescale == Int32(currentDevice.minFrameRate!))
        #expect(cameraManager.attributes.frameRate == Int32(currentDevice.minFrameRate!))

        try cameraManager.setFrameRate(100)
        #expect(currentDevice.activeVideoMinFrameDuration.timescale == Int32(currentDevice.maxFrameRate!))
        #expect(currentDevice.activeVideoMaxFrameDuration.timescale == Int32(currentDevice.maxFrameRate!))
        #expect(cameraManager.attributes.frameRate == Int32(currentDevice.maxFrameRate!))
    }
}

// MARK: QR Codes
extension CameraManagerTests {
    @Test("QR Codes: Off Leaves The Session As It Was") func qrCodesOff() async throws {
        try await setupCamera()
        #expect(cameraManager.qrCodeOutput.output == nil)
        #expect(qrCodeOutputCount == 0)
    }
    @Test("QR Codes: On From The Start") func qrCodesOnFromTheStart() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        try await setupCamera()
        #expect(qrCodeOutputCount == 1)
    }
    @Test("QR Codes: Turned On And Off Later") func qrCodesTurnedOnLater() async throws {
        try await setupCamera()

        cameraManager.setQRCodeScanning(true)
        #expect(cameraManager.attributes.isQRCodeScanningEnabled)
        #expect(qrCodeOutputCount == 1)

        cameraManager.qrCodeOutput.receive([qrCode("a")])
        cameraManager.setQRCodeScanning(false)
        #expect(cameraManager.attributes.detectedQRCode == nil)

        // The output stays and is used again.
        cameraManager.setQRCodeScanning(true)
        #expect(qrCodeOutputCount == 1)
    }
    @Test("QR Codes: Turned On Before Setup") func qrCodesTurnedOnBeforeSetup() async throws {
        cameraManager.setQRCodeScanning(true)
        #expect(cameraManager.captureSession.outputs.isEmpty)
        try await setupCamera()
        #expect(qrCodeOutputCount == 1)
    }
    @Test("QR Codes: Cancel And Set Up Again") func qrCodesAfterCancel() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        try await setupCamera()
        cameraManager.cancel()
        #expect(cameraManager.qrCodeOutput.output == nil)
        try await setupCamera()
        #expect(qrCodeOutputCount == 1)
    }
    @Test("QR Codes: A Pause Or A Flip Clears The Code") func qrCodesClearedByPauseAndFlip() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        cameraManager.qrCodeOutput.lingerDuration = .seconds(60)
        try await setupCamera()

        cameraManager.qrCodeOutput.receive([qrCode("a")])
        cameraManager.pauseSession()
        #expect(cameraManager.attributes.detectedQRCode == nil)
        #expect(cameraManager.canReceiveQRCodes == false)

        cameraManager.resumeSession()
        #expect(cameraManager.canReceiveQRCodes)
        cameraManager.qrCodeOutput.receive([qrCode("a")])
        try await cameraManager.setCameraPosition(.front)
        #expect(cameraManager.attributes.detectedQRCode == nil)
    }
    @Test("QR Codes: Stays While Seen, Then Goes") func qrCodesExpire() async throws {
        let output = cameraManager.qrCodeOutput
        output.lingerDuration = .seconds(2)

        output.receive([qrCode("a")])
        await Task.sleep(seconds: 1.2)
        output.receive([qrCode("a")])
        // No code in this frame: the last one stays for a moment.
        output.receive([])
        await Task.sleep(seconds: 1.2)
        #expect(output.detectedCode?.text == "a")
        await Task.sleep(seconds: 2.5)
        #expect(output.detectedCode == nil)

        // And it is found again afterwards.
        output.receive([qrCode("a")])
        #expect(output.detectedCode?.text == "a")
    }
    @Test("QR Codes: Keeps To The Code Shown, Else The Largest") func qrCodesChoice() {
        let small = qrCode("small", size: 10), large = qrCode("large", size: 50)
        #expect(CameraManagerQRCodeOutput.codeToShow(from: [small, large], current: nil) == large)
        #expect(CameraManagerQRCodeOutput.codeToShow(from: [large, small], current: small) == small)
        #expect(CameraManagerQRCodeOutput.codeToShow(from: [large], current: small) == large)
        #expect(CameraManagerQRCodeOutput.codeToShow(from: [], current: small) == nil)
    }
    @Test("QR Codes: Marks Ignore Jitter") func qrCodesJitter() {
        let corners = qrCode("a").corners
        #expect(CameraQRCodeIndicatorView.haveMoved(qrCode("a", x: 0.2).corners, from: corners) == false)
        #expect(CameraQRCodeIndicatorView.haveMoved(qrCode("a", x: 0.5).corners, from: corners))
    }
    /// A code swept back and forth, read late or not at all: the marks keep to it.
    @Test("QR Codes: Follows A Moving Code") func qrCodesFollow() throws {
        var follower = CameraQRCodeFollower()
        var waiting: [(corners: [CGPoint], moment: CameraQRCodeFollower.Moment)] = []
        for index in 0..<60 {
            let x = 0.4 + 0.2 * sin(Double(index) * 0.45)
            let frame = try #require(qrFrame(text: "a", x: x, y: 0.35))
            follower.advance(to: CameraLumaPyramid(frame))
            // Read three frames late, and every other stretch of ten frames not at all.
            waiting.append((qrCorners(x: x, y: 0.35), follower.moment))
            if index == 0 { follower.place(waiting[0].corners, at: waiting[0].moment) }
            if index >= 3, (index / 10) % 2 == 0 { follower.place(waiting[index - 3].corners, at: waiting[index - 3].moment) }

            let corner = try #require(follower.corners?.first)
            #expect(abs(corner.x - x) < 0.005 && abs(corner.y - 0.35) < 0.005, "frame \(index)")
        }
    }
    @Test("QR Codes: Lets Go Of A Code That Is Gone") func qrCodesFollowerLoses() throws {
        var follower = CameraQRCodeFollower()
        follower.advance(to: CameraLumaPyramid(try #require(qrFrame(text: "a", x: 0.4, y: 0.35))))
        let before = follower.moment
        follower.place(qrCorners(x: 0.4, y: 0.35), at: before)
        follower.advance(to: CameraLumaPyramid(try #require(qrFrame(text: nil, x: 0, y: 0))))
        #expect(follower.corners == nil)
        // A reading from before that says nothing about now.
        follower.place(qrCorners(x: 0.4, y: 0.35), at: before)
        #expect(follower.corners == nil)
        follower.place(qrCorners(x: 0.2, y: 0.35), at: follower.moment)
        #expect(follower.corners?.first?.x == 0.2)
    }
    @Test("QR Codes: Reader Places The Code In The Frame") func qrCodesReader() async throws {
        let frame = CameraQRCodeReader.Frame(buffer: try #require(qrFrame(text: "https://example.com", x: 0.5, y: 0.3)))
        for region in [nil, CGRect(x: 0.4, y: 0.1, width: 0.5, height: 0.8)] {
            let code = try #require(await CameraQRCodeReader().read(frame, in: region).first)
            #expect(code.text == "https://example.com")
            let expected = qrCorners(x: 0.5, y: 0.3)
            #expect(zip(code.corners, expected).allSatisfy { abs($0.x - $1.x) < 0.01 && abs($0.y - $1.y) < 0.01 })
        }
        #expect(await CameraQRCodeReader().read(frame, in: .init(x: 0, y: 0, width: 0.3, height: 1)).isEmpty)
    }
    @Test("QR Codes: Marks The Code In The Frames Drawn") func qrCodesMarkedFromFrames() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        try await setupCamera()
        let output = cameraManager.qrCodeOutput, frame = try #require(qrFrame(text: "a", x: 0.4, y: 0.35))
        // The session's place is wrong, as it is while the phone moves.
        output.receive([.init(text: "a", corners: qrCorners(x: 0.1, y: 0.1))])
        output.previewDidDrawFrame(frame)
        #expect(output.indicator.isShown == false)
        try await markCode(output)
        #expect(output.indicator.isShown)
    }
    @Test("QR Codes: Changing Between Photo And Video Hides The Marks At Once") func qrCodesSuspended() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        try await setupCamera()
        let output = cameraManager.qrCodeOutput
        output.lingerDuration = .milliseconds(200)
        try await markCode(output)
        #expect(output.indicator.isShown)

        output.suspend()
        #expect(output.indicator.isShown == false)
        #expect(output.indicator.alpha == 0)
        output.receive([qrCode("b")])
        output.previewDidDrawFrame(blankFrame)
        #expect(output.indicator.isShown == false)
        // The text waits for the change to end, then goes if the code did.
        await Task.sleep(seconds: 0.5)
        #expect(cameraManager.attributes.detectedQRCode == "a")
        output.resume()
        await Task.sleep(seconds: 0.5)
        #expect(cameraManager.attributes.detectedQRCode == nil)
    }
    @Test("QR Codes: Marks Go Before The Text") func qrCodesMarksExpire() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        try await setupCamera()
        let output = cameraManager.qrCodeOutput
        output.lingerDuration = .seconds(60)
        try await markCode(output)
        #expect(output.indicator.isShown)

        await Task.sleep(seconds: 0.6)
        output.previewDidDrawFrame(blankFrame)
        #expect(output.indicator.isShown == false)
        #expect(cameraManager.attributes.detectedQRCode == "a")
    }
    @Test("QR Codes: Frame Point Is The Touch Point's Inverse") func qrCodesFramePoint() {
        let viewSize = CGSize(width: 300, height: 300), frameSize = CGSize(width: 3000, height: 4000)
        for touch in [CGPoint(x: 150, y: 150), .init(x: 20, y: 250), .init(x: 300, y: 0)] {
            let device = CameraManager.focusPoint(for: touch, viewSize: viewSize, frameSize: frameSize)
            let back = CameraManager.viewPoint(for: device, orientation: .right, viewSize: viewSize, frameSize: frameSize)
            #expect(abs(back.x - touch.x) < 0.001 && abs(back.y - touch.y) < 0.001)
        }
    }
    /// The same turn Core Image makes when the preview draws the frame.
    @Test("QR Codes: Frame Point Follows The Preview's Orientation", arguments: [CGImagePropertyOrientation.up, .upMirrored, .down, .downMirrored, .left, .leftMirrored, .right, .rightMirrored])
    func qrCodesFramePointOrientation(_ orientation: CGImagePropertyOrientation) {
        let sensor = CGSize(width: 400, height: 300), point = CGPoint(x: 0.1, y: 0.3)
        let frame = CIImage(color: .red).cropped(to: .init(origin: .zero, size: sensor))
        let shownSize = frame.oriented(orientation).extent.size
        // Core Image counts from the bottom left.
        let expected = CGPoint(x: point.x * sensor.width, y: (1 - point.y) * sensor.height)
            .applying(frame.orientationTransform(for: orientation))

        let shown = CameraManager.viewPoint(for: point, orientation: orientation, viewSize: shownSize, frameSize: shownSize)
        #expect(abs(shown.x - expected.x) < 0.001)
        #expect(abs(shown.y - (shownSize.height - expected.y)) < 0.001)
    }
    @Test("QR Codes: Marked On The Preview While In View") func qrCodesMarked() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        cameraManager.qrCodeOutput.lingerDuration = .seconds(60)
        try await setupCamera()
        let indicator = cameraManager.qrCodeOutput.indicator
        #expect(indicator.superview == nil)

        try await markCode(cameraManager.qrCodeOutput)
        #expect(indicator.isShown)
        #expect(indicator.superview === cameraManager.cameraView)
        #expect(cameraManager.attributes.detectedQRCode == "a")
        #expect(indicator.isUserInteractionEnabled == false)

        cameraManager.setQRCodeScanning(false)
        #expect(indicator.isShown == false)
    }
    @Test("QR Codes: Marks Stand Outside The Code") func qrCodesMarksPath() {
        let path = CameraQRCodeIndicatorView.marksPath(around: qrCode("a", x: 50, size: 100).corners)
        #expect(path.boundingBox.contains(.init(x: 50, y: 0, width: 100, height: 100)))
        #expect(CameraQRCodeIndicatorView.marksPath(around: [.zero, .zero]).isEmpty)
    }
    @Test("QR Codes: Not During A Countdown Or A Recording") func qrCodesNotWhileCapturing() async throws {
        cameraManager.attributes.isQRCodeScanningEnabled = true
        try await setupCamera()
        #expect(cameraManager.canReceiveQRCodes)

        cameraManager.attributes.captureCountdown = 3
        #expect(cameraManager.canReceiveQRCodes == false)
        cameraManager.attributes.captureCountdown = nil
        cameraManager.attributes.recordingOrientation = .portrait
        #expect(cameraManager.canReceiveQRCodes == false)
    }
    @Test("QR Codes: Bounds") func qrCodesBounds() {
        #expect(qrCode("a", x: 5, size: 20).bounds == .init(x: 5, y: 0, width: 20, height: 20))
        #expect(CameraQRCode(text: "a", corners: []).bounds.isNull)
    }
    /// What the preview gets from the camera: 1600 × 1200, with a code 400 pixels wide on an uneven wall.
    private func qrFrame(text: String?, x: Double, y: Double) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        CVPixelBufferCreate(nil, 1600, 1200, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, attributes, &buffer)
        guard let buffer else { return nil }
        var image = CIImage(color: CIColor(red: 0.6, green: 0.6, blue: 0.6)).cropped(to: .init(x: 0, y: 0, width: 1600, height: 1200))
        let edge = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: .init(x: 0, y: 0, width: 1600, height: 300))
        image = edge.composited(over: image)
        if let text, let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(text.utf8)]), let code = filter.outputImage {
            // The generator leaves a margin of one module.
            let modules = code.cropped(to: code.extent.insetBy(dx: 1, dy: 1)), scale = 400 / modules.extent.width
            let placed = modules.transformed(by: .init(translationX: -1, y: -1)).samplingNearest()
                .transformed(by: .init(scaleX: scale, y: scale)).transformed(by: .init(translationX: x * 1600, y: 1200 - y * 1200 - 400))
            let paper = CIImage(color: .white).cropped(to: placed.extent.insetBy(dx: -60, dy: -60))
            image = placed.composited(over: paper).composited(over: image)
        }
        CIContext().render(image.cropped(to: .init(x: 0, y: 0, width: 1600, height: 1200)), to: buffer)
        return buffer
    }
    /// A code is found, read in the first frame and marked in the next.
    private func markCode(_ output: CameraManagerQRCodeOutput) async throws {
        let frame = try #require(qrFrame(text: "a", x: 0.4, y: 0.35))
        for _ in 0..<60 where !output.indicator.isShown {
            output.receive([qrCode("a")])
            output.previewDidDrawFrame(frame)
            await Task.sleep(seconds: 0.05)
        }
    }
    private var blankFrame: CVPixelBuffer { qrFrame(text: nil, x: 0, y: 0)! }
    private func qrCorners(x: Double, y: Double) -> [CGPoint] {
        [.init(x: x, y: y), .init(x: x + 0.25, y: y), .init(x: x + 0.25, y: y + 1.0 / 3), .init(x: x, y: y + 1.0 / 3)]
    }
    private var qrCodeOutputCount: Int { cameraManager.captureSession.outputs.count { $0 is AVCaptureMetadataOutput } }
    private func qrCode(_ text: String, x: CGFloat = 0, size: CGFloat = 100) -> CameraQRCode {
        .init(text: text, corners: [.init(x: x, y: 0), .init(x: x, y: size), .init(x: x + size, y: size), .init(x: x + size, y: 0)])
    }
}


// MARK: Helpers
private extension CameraManagerTests {
    func setupCamera() async throws {
        let cameraView = UIView(frame: .init(origin: .zero, size: .init(width: 1000, height: 1000)))

        cameraManager.initialize(in: cameraView)
        try await cameraManager.setup()
        await Task.sleep(seconds: 10)
    }
}
private extension CameraManagerTests {
    /// Session starts and stops are queued; give them time to land.
    func waitForSessionQueue() async {
        await Task.sleep(seconds: 1)
    }
}
private extension CameraManagerTests {
    var currentDevice: any CaptureDevice { cameraManager.getCameraInput()!.device }
}
