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
    /// The code marked on the preview. Kept out of `attributes`, because its
    /// corners move at frame rate and would re-render the host each time.
    private(set) var detectedCode: CameraQRCode?
    let indicator: CameraQRCodeIndicatorView = .init()

    /// How long a code stays after it was last seen; shortened in tests.
    var lingerDuration: Duration = .milliseconds(700)
    private var lastSeen: ContinuousClock.Instant = .now
    private var expiryTask: Task<Void, Never>?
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
        indicator.hide()
        detectedCode = nil
        if let parent, parent.attributes.detectedQRCode != nil { parent.attributes.detectedQRCode = nil }
    }
    /// The session is gone; the next setup makes a new output.
    func reset() {
        clear()
        output?.setMetadataObjectsDelegate(nil, queue: nil)
        output = nil
    }
}

// MARK: Receive Codes
extension CameraManagerQRCodeOutput: @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        // Callbacks can still be queued when scanning was turned off, the
        // camera was switched or the session was paused.
        guard parent.canReceiveQRCodes else { return }

        let codes = metadataObjects.compactMap { object -> CameraQRCode? in
            guard let object = object as? AVMetadataMachineReadableCodeObject, object.type == .qr, let text = object.stringValue, !text.isEmpty else { return nil }
            return .init(text: text, corners: object.corners.map(parent.convertFramePointToViewPoint))
        }
        receive(codes)
    }
}
extension CameraManagerQRCodeOutput {
    /// Codes with their corners already in the preview's coordinates.
    func receive(_ codes: [CameraQRCode]) {
        guard let code = Self.codeToShow(from: codes, current: detectedCode) else { return }

        lastSeen = .now
        if detectedCode.map({ Self.hasMoved(code, from: $0) }) ?? true { show(code) }
        if expiryTask == nil { startExpiry() }
    }
    /// Keeps to the code already shown while it is in view, so two codes side
    /// by side don't take turns; otherwise the largest.
    nonisolated static func codeToShow(from codes: [CameraQRCode], current: CameraQRCode?) -> CameraQRCode? {
        if let current, let same = codes.first(where: { $0.text == current.text }) { return same }
        return codes.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
    /// Ignores the jitter of a code that lies still, which would otherwise
    /// redraw its marks for every frame.
    nonisolated static func hasMoved(_ code: CameraQRCode, from previous: CameraQRCode) -> Bool {
        guard code.text == previous.text, code.corners.count == previous.corners.count else { return true }
        return zip(code.corners, previous.corners).contains { abs($0.x - $1.x) > 1.5 || abs($0.y - $1.y) > 1.5 }
    }
}
private extension CameraManagerQRCodeOutput {
    func show(_ code: CameraQRCode) {
        detectedCode = code
        guard let parent, let cameraView = parent.cameraView else { return }
        if parent.attributes.detectedQRCode != code.text { parent.attributes.detectedQRCode = code.text }
        indicator.show(code, in: cameraView, color: parent.cameraMetalView.focusIndicator.tintColor)
    }
    func startExpiry() {
        expiryTask = Task { [weak self] in
            while let remaining = self?.timeUntilExpiry, remaining > .zero {
                do { try await Task.sleep(for: remaining) } catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.clear()
        }
    }
    var timeUntilExpiry: Duration { lingerDuration - lastSeen.duration(to: .now) }
}
