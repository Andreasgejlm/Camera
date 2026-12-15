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
    /// Where the code is. The session's own idea of that lags and jumps while
    /// the phone moves, so it is used only where nothing better is known.
    private var follower: CameraQRCodeFollower = .init()
    private let reader: CameraQRCodeReader = .init()
    private var isReading: Bool = false
    private var lastPlaced: ContinuousClock.Instant?
    private var firstSeen: ContinuousClock.Instant = .now

    /// How long what the code says stays after it was last read; shortened in tests.
    var lingerDuration: Duration = .milliseconds(700)
    /// The marks go sooner: what is followed may no longer be the code.
    var marksLingerDuration: Duration = .milliseconds(400)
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
        forgetPlace()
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
        forgetPlace()
        detectedCode = nil
        if let parent, parent.attributes.detectedQRCode != nil { parent.attributes.detectedQRCode = nil }
    }
    func forgetPlace() {
        follower.lose()
        follower.advance(to: nil)
        lastPlaced = nil
    }
}

// MARK: Receive Codes
extension CameraManagerQRCodeOutput: @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        // Callbacks can still be queued when scanning was turned off, the
        // camera was switched or the session was paused.
        guard parent.canReceiveQRCodes, !metadataObjects.isEmpty else { return }

        let codes = metadataObjects.compactMap { object -> CameraQRCode? in
            guard let object = object as? AVMetadataMachineReadableCodeObject, object.type == .qr, let text = object.stringValue, !text.isEmpty else { return nil }
            return .init(text: text, corners: object.corners)
        }
        receive(codes)
    }
}
extension CameraManagerQRCodeOutput {
    func receive(_ codes: [CameraQRCode]) {
        guard !isSuspended, let code = Self.codeToShow(from: codes, current: detectedCode) else { return }

        if detectedCode?.text != code.text {
            forgetPlace()
            firstSeen = .now
        }
        detectedCode = code
        noteSeen()
        if let parent, parent.attributes.detectedQRCode != code.text { parent.attributes.detectedQRCode = code.text }
        // The reader can't make out every code the session can.
        if (lastPlaced ?? firstSeen).duration(to: .now) > .milliseconds(300) { follower.place(code.corners, at: follower.moment) }
    }
    private func noteSeen() {
        lastSeen = .now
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
    /// A code is in view, so its marks move with the preview's frames.
    var isMarking: Bool { detectedCode != nil && !isSuspended }

    /// Called with every frame the preview draws, so the marks move with the
    /// picture and not only when a code is read.
    func previewDidDrawFrame(_ frame: CVPixelBuffer) {
        guard let code = detectedCode, isMarking, parent.canReceiveQRCodes, let cameraView = parent.cameraView else { return }

        follower.advance(to: CameraLumaPyramid(frame))
        read(frame, for: code)

        guard lastSeen.duration(to: .now) < marksLingerDuration, let corners = follower.corners else { return indicator.hide(animated: true) }
        indicator.show(around: corners.map(parent.convertFramePointToViewPoint), in: cameraView, color: parent.cameraMetalView.focusIndicator.tintColor)
    }
}
private extension CameraManagerQRCodeOutput {
    /// Reads the frame unless an earlier one is still being read.
    func read(_ frame: CVPixelBuffer, for code: CameraQRCode) {
        guard !isReading else { return }
        isReading = true

        let moment = follower.moment
        // Around the code where its place is known, which is several times faster.
        let region = follower.corners.map {
            let bounds = CameraQRCode(text: "", corners: $0).bounds
            return bounds.insetBy(dx: -bounds.width * 0.6, dy: -bounds.height * 0.6).intersection(.init(x: 0, y: 0, width: 1, height: 1))
        }
        let frame = CameraQRCodeReader.Frame(buffer: frame)
        Task {
            let codes = await reader.read(frame, in: region)
            isReading = false
            guard !isSuspended, detectedCode?.text == code.text, let same = codes.first(where: { $0.text == code.text }) else { return }
            follower.place(same.corners, at: moment)
            lastPlaced = .now
            noteSeen()
        }
    }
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
