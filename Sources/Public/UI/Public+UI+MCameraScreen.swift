//
//  Public+UI+MCameraScreen.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.


import SwiftUI
import AVFoundation
import MijickTimer

/**
 Screen that displays the camera view and manages camera actions.

 - important: A view conforming to **MCameraScreen** has to be passed directly to ``MCamera``. See ``MCamera/setCameraScreen(_:)`` for more details.

 ## Usage
 ```swift
 struct ContentView: View {
    var body: some View {
        MCamera()
            .setCameraScreen(CustomCameraErrorScreen.init)

            // MUST BE CALLED!
            .startSession()
    }
 }

 // MARK: Custom Camera Screen
 struct CustomCameraScreen: MCameraScreen {
    @ObservedObject var cameraManager: CameraManager
    let namespace: Namespace.ID
    let closeMCameraAction: () -> ()


    var body: some View {
        VStack(spacing: 0) {
            createNavigationBar()
            createCameraOutputView()
            createCaptureButton()
        }
    }
 }
 private extension CustomCameraScreen {
    func createNavigationBar() -> some View {
        Text("This is a Custom Camera View")
            .padding(.top, 12)
            .padding(.bottom, 12)
    }
    func createCaptureButton() -> some View {
        Button(action: captureOutput) { Text("Click to capture") }
            .padding(.top, 12)
            .padding(.bottom, 12)
    }
 }
 ```
 */
public protocol MCameraScreen: View {
    var cameraManager: CameraManager { get }
    var namespace: Namespace.ID { get }
    var closeMCameraAction: () -> () { get }
}

// MARK: Methods
public extension MCameraScreen {
    /**
     View that displays the camera output.

     ## Usage
     ```swift
     struct CustomCameraScreen: MCameraScreen {
        @ObservedObject var cameraManager: CameraManager
        let namespace: Namespace.ID
        let closeMCameraAction: () -> ()


        var body: some View {
            (...)
            createCameraOutputView()
            (...)
        }
     }
     ```
     */
    func createCameraOutputView() -> some View { CameraBridgeView(cameraManager: cameraManager).equatable() }
}
public extension MCameraScreen {
    /**
     Capture the current camera output.

     The output type depends on what ``cameraOutputType`` is set to.
     */
    func captureOutput() { cameraManager.captureOutput() }
    
    func startRecording() { cameraManager.startRecording() }
    
    func stopRecording() { cameraManager.stopRecording() }

    /**
     Ask for microphone access if the person has not answered yet.

     The camera does not ask for the microphone when it starts. Call this when the person first goes to record a video, for example on switching to video output. Once access is granted the microphone is attached and recordings have sound. Until then, and after a refusal, videos are recorded without sound and the camera works as usual.

     - Returns: Whether the next recording will have sound.
     */
    func requestMicrophoneAccess() async -> Bool { await cameraManager.requestMicrophoneAccess() }

    /**
     Set the output type of the camera.

     For available options, please refer to the ``CameraOutputType`` documentation.
     */
    func setOutputType(_ outputType: CameraOutputType) { cameraManager.setOutputType(outputType) }

    /**
     Set the photo capture mode.
     */
    func setPhotoCaptureMode(_ mode: PhotoCaptureMode) { cameraManager.setPhotoCaptureMode(mode) }

    /**
     Set the shape photos are cropped to: 4:3, 16:9 or 1:1, as the Format option in the Camera app. Pass `nil` to keep the sensor's own shape.

     Photos are cropped from the centre right after capture, and the pixel sizes in their metadata are updated to match. Videos are never cropped.

     - tip: Size the view from ``createCameraOutputView()`` to the same ratio (for example 3:4 in portrait for `.fourByThree`). The preview fills its frame from the centre, so it then shows exactly what the photo keeps.
     */
    func setPhotoAspectRatio(_ aspectRatio: CameraAspectRatio?) { cameraManager.setPhotoAspectRatio(aspectRatio) }

    /**
     Set the camera position.

     For available options, please refer to the ``CameraPosition`` documentation.

     - note: If the selected camera position is not available, the camera will not be changed.
     */
    func setCameraPosition(_ cameraPosition: CameraPosition) async throws { try await cameraManager.setCameraPosition(cameraPosition) }

    /**
     Set the zoom factor of the camera.

     - note: If the zoom factor is out of bounds, it will be set to the closest available value.
     */
    func setZoomFactor(_ zoomFactor: CGFloat) throws { try cameraManager.setCameraZoomFactor(zoomFactor) }
    
    func rampZoom(to zoomFactor: CGFloat) throws { try cameraManager.rampZoom(to: zoomFactor) }

    /**
     Set the flash mode of the camera.

     For available options, please refer to the ``CameraFlashMode`` documentation.

     - note: If the selected flash mode is not available, the flash mode will not be changed.
     */
    func setFlashMode(_ flashMode: CameraFlashMode) { cameraManager.setFlashMode(flashMode) }

    /**
     Set the light mode of the camera.

     For available options, please refer to the ``CameraLightMode`` documentation.

     - note: If the selected light mode is not available, the light mode will not be changed.
     */
    func setLightMode(_ lightMode: CameraLightMode) throws { try cameraManager.setLightMode(lightMode) }
    
    
    func setLevelVisibility(_ shouldShowLevel: Bool) { }

    /**
     Set the camera resolution.

     - important: Changing the resolution may affect the maximum frame rate that can be set.
     */
    func setResolution(_ resolution: AVCaptureSession.Preset) { Task { try await cameraManager.setResolution(resolution) } }

    /**
     Set the camera frame rate.

     - important: Changing the resolution may affect the maximum frame rate that can be set.
     - note: If the frame rate is out of bounds, it will be set to the closest available value.
     */
    func setFrameRate(_ frameRate: Int32) throws { try cameraManager.setFrameRate(frameRate) }

    /**
     Set the camera exposure duration.

     - note: If the exposure duration is out of bounds, it will be set to the closest available value.
     */
    func setExposureDuration(_ exposureDuration: CMTime) throws { try cameraManager.setExposureDuration(exposureDuration) }

    /**
     Set the camera exposure target bias.

     - note: If the target bias is out of bounds, it will be set to the closest available value.
     */
    func setExposureTargetBias(_ exposureTargetBias: Float) throws { try cameraManager.setExposureTargetBias(exposureTargetBias) }

    /**
     Set the camera ISO.

     - note: If the ISO is out of bounds, it will be set to the closest available value.
     */
    func setISO(_ iso: Float) throws { try cameraManager.setISO(iso) }

    /**
     Set the camera exposure mode.

     - note: If the exposure mode is not supported, the exposure mode will not be changed.
     */
    func setExposureMode(_ exposureMode: AVCaptureDevice.ExposureMode) throws { try cameraManager.setExposureMode(exposureMode) }

    /**
     Set the camera HDR mode.

     For available options, please refer to the ``CameraHDRMode`` documentation.
     */
    func setHDRMode(_ hdrMode: CameraHDRMode) throws { try cameraManager.setHDRMode(hdrMode) }

    /**
     Set the camera filters to be applied to the camera output.

     - important: Setting multiple filters simultaneously can affect the performance of the camera.
     */
    func setCameraFilters(_ filters: [CIFilter]) { cameraManager.setCameraFilters(filters) }

    /**
     Set whether the camera output should be mirrored.
     */
    func setMirrorOutput(_ shouldMirror: Bool) { cameraManager.setMirrorOutput(shouldMirror) }

    /**
     Set whether the camera grid should be visible.
     */
    func setGridVisibility(_ shouldShowGrid: Bool) { cameraManager.setGridVisibility(shouldShowGrid) }

    /**
     Set whether the camera is allowed to automatically switch to the ultra-wide lens for close-up (macro) subjects.

     Enabled by default. When disabled, the camera keeps the lens selected by the current zoom level, and ``isMacroMode`` always reports `false`.

     - note: Only applies to the back camera of devices with an ultra-wide lens; on other devices the setting has no effect.
     */
    func setAutoMacroMode(_ isEnabled: Bool) { cameraManager.setAutoMacroMode(isEnabled) }

    /**
     Set the video stabilization mode applied to recorded video.

     - note: The active format must support stabilization; unsupported modes are ignored. Use `.off` to disable.
     */
    func setVideoStabilizationMode(_ mode: AVCaptureVideoStabilizationMode) { cameraManager.setVideoStabilizationMode(mode) }

    /**
     Ends a focus & exposure lock (AE/AF Lock) and returns to continuous autofocus and autoexposure.

     A lock starts when the user long-presses the camera preview, and also ends on the next tap or a camera flip. Does nothing when nothing is locked.
     */
    func releaseFocusExposureLock() { cameraManager.releaseFocusExposureLock() }

    /**
     Set whether the user can long-press the preview to lock focus and exposure, and drag the sun next to the focus square to change the exposure.

     Enabled by default. Turning it off also ends a lock that is in place. Tap to focus is not affected.
     */
    func setFocusExposureControlsEnabled(_ isEnabled: Bool) { cameraManager.setFocusExposureControlsEnabled(isEnabled) }

    /**
     Turns reading QR codes in the camera's view on or off. Off by default.

     The preview marks the corners of the code in view, in the focus indicator's color. What it says is in ``detectedQRCode``; showing that, and opening it, is up to your screen. Codes are read in photo and in video mode, but not during a recording or a self-timer countdown.
     */
    func setQRCodeScanning(_ isEnabled: Bool) { cameraManager.setQRCodeScanning(isEnabled) }

    /**
     Set the self-timer: ``captureOutput()`` then counts down before it takes the photo, or before it starts a recording in video mode.

     While it counts, ``captureCountdown`` holds the seconds left. Calling ``captureOutput()`` again, ``cancelCaptureCountdown()``, changing the output type or pausing the camera stops the countdown without capturing. ``startRecording()`` is not delayed, so a long-press video starts at once.
     */
    func setCaptureTimer(_ timer: CameraTimer) { cameraManager.setCaptureTimer(timer) }

    /// Stops a running self-timer countdown without capturing.
    func cancelCaptureCountdown() { cameraManager.cancelCaptureCountdown() }
}

// MARK: Attributes
public extension MCameraScreen {
    var cameraOutputType: CameraOutputType { cameraManager.attributes.outputType }
    var photoCaptureMode: PhotoCaptureMode { cameraManager.attributes.photoCaptureMode }
    var photoAspectRatio: CameraAspectRatio? { cameraManager.attributes.photoAspectRatio }
    var isLivePhotoCaptureSupported: Bool { cameraManager.attributes.isLivePhotoCaptureSupported }
    var cameraPosition: CameraPosition { cameraManager.attributes.cameraPosition }
    var zoomFactor: CGFloat { cameraManager.attributes.zoomFactor }
    var flashMode: CameraFlashMode { cameraManager.attributes.flashMode }
    var lightMode: CameraLightMode { cameraManager.attributes.lightMode }
    var resolution: AVCaptureSession.Preset { cameraManager.attributes.resolution }
    var frameRate: Int32 { cameraManager.attributes.frameRate }
    var exposureDuration: CMTime { cameraManager.attributes.cameraExposure.duration }
    var exposureTargetBias: Float { cameraManager.attributes.cameraExposure.targetBias }
    var iso: Float { cameraManager.attributes.cameraExposure.iso }
    var exposureMode: AVCaptureDevice.ExposureMode { cameraManager.attributes.cameraExposure.mode }
    var hdrMode: CameraHDRMode { cameraManager.attributes.hdrMode }
    var cameraFilters: [CIFilter] { cameraManager.attributes.cameraFilters }
    var isOutputMirrored: Bool { cameraManager.attributes.mirrorOutput }
    var isGridVisible: Bool { cameraManager.attributes.isGridVisible }
    var activeDevice: AVCaptureDevice? {
        switch cameraManager.attributes.cameraPosition {
        case .back:
            return cameraManager.backCameraInput?.device as? AVCaptureDevice
        case .front:
            return cameraManager.frontCameraInput?.device as? AVCaptureDevice
        }
    }
    var isMacroMode: Bool { cameraManager.attributes.isMacroMode }
    var isAutoMacroModeEnabled: Bool { cameraManager.attributes.isAutoMacroModeEnabled }
    /// True while focus and exposure are locked after a long press on the preview (AE/AF Lock), for showing a lock label.
    var isFocusExposureLocked: Bool { cameraManager.attributes.isFocusExposureLocked }
    var isFocusExposureControlsEnabled: Bool { cameraManager.attributes.isFocusExposureControlsEnabled }
    var isQRCodeScanningEnabled: Bool { cameraManager.attributes.isQRCodeScanningEnabled }
    /// The text of the QR code in view, exactly as it was read, while ``setQRCodeScanning(_:)`` is on; nil without one. It stays for a moment after the code was last seen, so a frame in which it could not be read does not make it flicker. It comes from whoever made the code, so treat it as untrusted.
    var detectedQRCode: String? { cameraManager.attributes.detectedQRCode }
    var captureTimer: CameraTimer { cameraManager.attributes.captureTimer }
    /// Seconds left before the shutter fires while the self-timer counts down, from the timer's length down to 1; nil otherwise.
    var captureCountdown: Int? { cameraManager.attributes.captureCountdown }

}
public extension MCameraScreen {
    var hasFlash: Bool { cameraManager.hasFlash }
    var hasLight: Bool { cameraManager.hasLight }
    var recordingTime: MTime { cameraManager.videoOutput.recordingTime }
    var isRecording: Bool { cameraManager.videoOutput.timer.timerStatus == .running }
    var isOrientationLocked: Bool { cameraManager.attributes.orientationLocked || cameraManager.attributes.userBlockedScreenRotation }
    var deviceOrientation: AVCaptureVideoOrientation { cameraManager.attributes.deviceOrientation }
    /// Orientation the next photo, or the video being recorded, is saved in.
    /// Unlike `UIDevice.current.orientation`, this ignores the system rotation lock,
    /// holds its last value while the device lies flat, and stays fixed for the
    /// whole recording.
    var captureOrientation: AVCaptureVideoOrientation { cameraManager.attributes.recordingOrientation ?? cameraManager.attributes.deviceOrientation }
}
