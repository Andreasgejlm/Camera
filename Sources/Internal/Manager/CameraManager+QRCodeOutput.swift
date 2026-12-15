//
//  CameraManager+QRCodeOutput.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import AVKit

/// Reads QR codes from the running session, marks the one in view on the
/// preview and keeps what it says in `attributes.detectedQRCode`.
///
/// Its output joins the session only once scanning has been turned on, so a
/// camera that never scans has the same session as before. Turning scanning
/// off later leaves the output in place and stops it looking for codes, which
/// does not rebuild the pipeline.
@MainActor class CameraManagerQRCodeOutput: NSObject {
    private(set) var parent: CameraManager!
    private(set) var output: AVCaptureMetadataOutput?
    let indicator: CameraQRCodeIndicatorView = .init()

    /// The code read last. Kept out of `attributes`, because its corners move
    /// at frame rate and would re-render the host each time.
    private(set) var detectedCode: CameraQRCode?
    private var motion: CameraQRCodeMotion = .init()

    /// How long what the code says stays after it was last read; shortened in tests.
    var lingerDuration: Duration = .milliseconds(700)
    /// The marks go sooner: where the code was is soon not where it is.
    var marksLingerDuration: Duration = .milliseconds(250)
    private var lastSeen: ContinuousClock.Instant = .now
    private var expiryTask: Task<Void, Never>?
    /// The picture is changing shape (see `suspend`).
    private(set) var isSuspended: Bool = false
}

// MARK: Setup
extension CameraManagerQRCodeOutput {
    /// Called while the session is set up, and when scanning is turned on
    /// after that. Does nothing while scanning is off.
    func setup(parent: CameraManager) throws(MCameraError) {
        self.parent = parent
        guard parent.attributes.isQRCodeScanningEnabled, output == nil else { return }

        let output = AVCaptureMetadataOutput()
        output.setMetadataObjectsDelegate(self, queue: .main)
        try parent.captureSession.add(output: output)
        self.output = output
        updateScannedTypes()
    }
    /// Sets what the output looks for. A type can only be set while the
    /// session's camera offers it (anything else raises an exception), so this
    /// runs again after the camera is switched.
    func updateScannedTypes() {
        guard let output else { return }
        let isScanning = parent.attributes.isQRCodeScanningEnabled && output.availableMetadataObjectTypes.contains(.qr)
        let types: [AVMetadataObject.ObjectType] = isScanning ? [.qr] : []
        if output.metadataObjectTypes != types { output.metadataObjectTypes = types }
    }
}

// MARK: Reset
extension CameraManagerQRCodeOutput {
    /// Forgets the code in view: scanning was turned off, the camera was
    /// switched or the session stopped, after which no callback clears it.
    func clear() {
        expiryTask?.cancel()
        expiryTask = nil
        forgetCode()
    }
    /// The session is gone; the next setup makes a new output.
    func reset() {
        clear()
        output?.setMetadataObjectsDelegate(nil, queue: nil)
        output = nil
    }
    /// Between photo and video the preview shows a blurred picture of itself
    /// while it changes shape. The marks go at once, before that picture is
    /// taken, or they would be in it, out of place. What the code says stays,
    /// so the host's label does not blink if the code is still there after.
    func suspend() {
        isSuspended = true
        motion = .init()
        indicator.hide(animated: false)
    }
    func resume() {
        isSuspended = false
        lastSeen = .now
    }
}
private extension CameraManagerQRCodeOutput {
    func forgetCode(animated: Bool = false) {
        indicator.hide(animated: animated)
        motion = .init()
        detectedCode = nil
        if let parent, parent.attributes.detectedQRCode != nil { parent.attributes.detectedQRCode = nil }
    }
}

// MARK: Receive Codes
extension CameraManagerQRCodeOutput: @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        // Callbacks can still be queued when scanning was turned off, the
        // camera was switched or the session was paused.
        guard parent.canReceiveQRCodes, let time = metadataObjects.first?.time.seconds else { return }

        let codes = metadataObjects.compactMap { object -> CameraQRCode? in
            guard let object = object as? AVMetadataMachineReadableCodeObject, object.type == .qr, let text = object.stringValue, !text.isEmpty else { return nil }
            return .init(text: text, corners: object.corners)
        }
        receive(codes, at: time)
    }
}
extension CameraManagerQRCodeOutput {
    /// - Parameter time: When the frame the codes were read in was captured, on the session's clock.
    func receive(_ codes: [CameraQRCode], at time: TimeInterval) {
        guard !isSuspended, let code = Self.codeToShow(from: codes, current: detectedCode) else { return }

        if detectedCode?.text != code.text { motion = .init() }
        motion.add(code.corners, at: time)
        detectedCode = code
        lastSeen = .now
        if let parent, parent.attributes.detectedQRCode != code.text { parent.attributes.detectedQRCode = code.text }
        if expiryTask == nil { startExpiry() }
    }
    /// Keeps to the code already shown while it is in view, so two codes side
    /// by side don't take turns; otherwise the largest.
    nonisolated static func codeToShow(from codes: [CameraQRCode], current: CameraQRCode?) -> CameraQRCode? {
        if let current, let same = codes.first(where: { $0.text == current.text }) { return same }
        return codes.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
}

// MARK: Draw Marks
extension CameraManagerQRCodeOutput {
    /// Called with every frame the preview draws, so the marks move with the
    /// picture and not only when a code is read.
    ///
    /// - Parameter time: When the frame was captured, on the session's clock.
    func previewDidDrawFrame(capturedAt time: TimeInterval) {
        guard detectedCode != nil, !isSuspended, parent.canReceiveQRCodes, let cameraView = parent.cameraView else { return }
        guard lastSeen.duration(to: .now) < marksLingerDuration else { return indicator.hide(animated: true) }

        let corners = motion.corners(at: time).map(parent.convertFramePointToViewPoint)
        indicator.show(around: corners, in: cameraView, color: parent.cameraMetalView.focusIndicator.tintColor)
    }
}
private extension CameraManagerQRCodeOutput {
    func startExpiry() {
        expiryTask = Task { [weak self] in
            while let remaining = self?.timeUntilExpiry, remaining > .zero {
                do { try await Task.sleep(for: remaining) } catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.expiryTask = nil
            self?.forgetCode(animated: true)
        }
    }
    var timeUntilExpiry: Duration { isSuspended ? lingerDuration : lingerDuration - lastSeen.duration(to: .now) }
}
