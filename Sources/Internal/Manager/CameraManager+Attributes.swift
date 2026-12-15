//
//  CameraManager+Attributes.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.


import AVKit

struct CameraManagerAttributes {
    var capturedMedia: MCameraMedia? = nil
    var error: MCameraError? = nil

    var outputType: CameraOutputType = .photo
    var photoCaptureMode: PhotoCaptureMode = .still
    /// Shape photos are cropped to. Nil keeps the sensor's own shape. Videos are never cropped.
    var photoAspectRatio: CameraAspectRatio? = nil
    var isLivePhotoCaptureSupported: Bool = false
    var cameraPosition: CameraPosition = .back
    var isAudioSourceAvailable: Bool = true
    var zoomFactor: CGFloat = 1.0
    var flashMode: CameraFlashMode = .off
    var lightMode: CameraLightMode = .off
    var resolution: AVCaptureSession.Preset = .hd1920x1080
    var frameRate: Int32 = 30
    var cameraExposure: CameraExposure = .init()
    var hdrMode: CameraHDRMode = .auto
    var cameraFilters: [CIFilter] = []
    var mirrorOutput: Bool = false
    var isGridVisible: Bool = true
    var videoStabilizationMode: AVCaptureVideoStabilizationMode = .off

    var deviceOrientation: AVCaptureVideoOrientation = .portrait
    /// Orientation the in-progress recording is being written in, captured when
    /// recording starts. Nil while not recording.
    var recordingOrientation: AVCaptureVideoOrientation? = nil
    var frameOrientation: CGImagePropertyOrientation = .right
    var orientationLocked: Bool = false
    var userBlockedScreenRotation: Bool = false
    var isMacroMode: Bool = false
    var isAutoMacroModeEnabled: Bool = true
    /// True while focus and exposure are held at a point the user long-pressed
    /// (AE/AF Lock). A tap, a camera flip or `releaseFocusExposureLock()` ends it.
    var isFocusExposureLocked: Bool = false
    /// Whether long-press to lock focus and exposure, and dragging the exposure
    /// sun next to the focus square, are available.
    var isFocusExposureControlsEnabled: Bool = true
    /// Whether QR codes in view are read (see `CameraManagerQRCodeOutput`).
    var isQRCodeScanningEnabled: Bool = false
    /// What the QR code in view says. Nil without one.
    var detectedQRCode: String? = nil
    var captureTimer: CameraTimer = .off
    /// Seconds left before the shutter fires, while a self-timer counts down.
    var captureCountdown: Int? = nil
}
