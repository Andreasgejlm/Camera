//
//  CameraQRCode.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import CoreGraphics

/// A QR code in view: what it says, and its four corners, 0 to 1 in the
/// sensor's frame. The preview places them anew for every frame it draws (see
/// `CameraManager.convertFramePointToViewPoint(_:)`).
struct CameraQRCode: Equatable, Sendable {
    let text: String
    let corners: [CGPoint]
}

// MARK: Bounds
extension CameraQRCode {
    /// The smallest upright rectangle around the corners.
    var bounds: CGRect {
        guard let first = corners.first else { return .null }
        return corners.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(.init(origin: $1, size: .zero)) }
    }
}
