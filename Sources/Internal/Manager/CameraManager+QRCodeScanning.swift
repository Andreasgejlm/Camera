//
//  CameraManager+QRCodeScanning.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import AVKit

// MARK: Turn On & Off
extension CameraManager {
    func setQRCodeScanning(_ isEnabled: Bool) {
        guard isEnabled != attributes.isQRCodeScanningEnabled else { return }

        attributes.isQRCodeScanningEnabled = isEnabled
        if !isEnabled { qrCodeOutput.clear() }
        // Not built yet: setup attaches the output.
        guard isSessionBuilt else { return }
        // Without the output the camera works as before, only without codes.
        try? qrCodeOutput.setup(parent: self)
        qrCodeOutput.updateScannedTypes()
    }
}

// MARK: Frame Point Conversion
extension CameraManager {
    /// Where a point of the camera's own frame is drawn in the preview.
    func convertFramePointToViewPoint(_ framePoint: CGPoint) -> CGPoint {
        Self.viewPoint(for: framePoint, orientation: attributes.frameOrientation, viewSize: cameraView.bounds.size, frameSize: cameraMetalView.currentFrame?.extent.size)
    }
    /// - Parameters:
    ///   - framePoint: 0 to 1 from the top left of the frame as the sensor delivers it, which is landscape.
    ///   - orientation: How the preview turns and mirrors that frame before drawing it.
    ///   - frameSize: The size of the turned frame. The preview fills its view with it from the centre and cuts off what doesn't fit. Nil takes the view to show all of it.
    nonisolated static func viewPoint(for framePoint: CGPoint, orientation: CGImagePropertyOrientation, viewSize: CGSize, frameSize: CGSize?) -> CGPoint {
        let (x, y) = (framePoint.x, framePoint.y)
        let shown: CGPoint = switch orientation {
            case .up: .init(x: x, y: y)
            case .upMirrored: .init(x: 1 - x, y: y)
            case .down: .init(x: 1 - x, y: 1 - y)
            case .downMirrored: .init(x: x, y: 1 - y)
            case .leftMirrored: .init(x: y, y: x)
            case .right: .init(x: 1 - y, y: x)
            case .rightMirrored: .init(x: 1 - y, y: 1 - x)
            case .left: .init(x: y, y: 1 - x)
        }
        let displayed = displayedFrameRect(viewSize: viewSize, frameSize: frameSize)
        return .init(x: displayed.minX + shown.x * displayed.width, y: displayed.minY + shown.y * displayed.height)
    }
}
