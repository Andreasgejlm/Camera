//
//  CameraQRCodeReader.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import CoreImage

/// Reads the QR codes in one camera frame, off the main thread.
///
/// The capture session finds codes too, but only a few times a second, and
/// moves them along by guesswork in between: good for what a code says, too
/// far off for where it is while the phone moves. This says where a code is in
/// a frame that is known.
final class CameraQRCodeReader: Sendable {
    private let queue = DispatchQueue(label: "com.mijick.camera.qrcode", qos: .userInitiated)
    private let detector = Detector()

    /// - Parameter region: Where to look, 0 to 1 from the frame's top left. The whole frame when nil.
    /// - Returns: Codes with their corners in the same units.
    func read(_ frame: Frame, in region: CGRect?) async -> [CameraQRCode] {
        await withCheckedContinuation { continuation in
            queue.async { [detector] in continuation.resume(returning: detector.codes(in: frame.buffer, region: region)) }
        }
    }
}

extension CameraQRCodeReader {
    /// Carries a frame to the reader's queue, which only reads it.
    struct Frame: @unchecked Sendable {
        let buffer: CVPixelBuffer
    }
}

private extension CameraQRCodeReader {
    /// Used on the reader's queue alone.
    final class Detector: @unchecked Sendable {
        private lazy var detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])

        func codes(in buffer: CVPixelBuffer, region: CGRect?) -> [CameraQRCode] {
            let frame = CIImage(cvPixelBuffer: buffer)
            let size = frame.extent.size
            guard size.width > 0, size.height > 0 else { return [] }

            var image = frame
            if let region {
                // Core Image counts from the bottom left.
                let area = CGRect(x: region.minX * size.width, y: (1 - region.maxY) * size.height, width: region.width * size.width, height: region.height * size.height)
                image = frame.cropped(to: area.integral)
                guard !image.extent.isEmpty else { return [] }
            }
            // The detector counts from the corner of what it is given.
            let origin = image.extent.origin
            return (detector?.features(in: image) ?? []).compactMap { feature in
                guard let code = feature as? CIQRCodeFeature, let text = code.messageString, !text.isEmpty else { return nil }
                return CameraQRCode(text: text, corners: [code.topLeft, code.topRight, code.bottomRight, code.bottomLeft].map {
                    CGPoint(x: ($0.x + origin.x) / size.width, y: 1 - ($0.y + origin.y) / size.height)
                })
            }
        }
    }
}
