//
//  CameraQRCodeMotion.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import CoreGraphics
import Foundation

/// Where a QR code is in the preview frame being drawn, worked out from where
/// it was read.
///
/// The system reports a code some frames after the frame it was read in (about
/// 65 ms on an iPhone 17 Pro), and skips it in frames it can't read. Marks
/// drawn at the reported place trail a moving code, so they are moved on by
/// the speed between the last two readings. All points are 0 to 1 in the
/// sensor's frame; all times are the capture session's, in seconds.
struct CameraQRCodeMotion {
    /// The furthest ahead of a reading a place is worked out for. Further on,
    /// a hand that turned around makes the guess worse than none.
    static let maxPrediction: TimeInterval = 0.08
    /// Slower than this, in frame widths a second, is a code lying still, read
    /// with a little noise.
    static let minSpeed: CGFloat = 0.06

    private var corners: [CGPoint] = []
    private var time: TimeInterval = 0
    private var velocity: CGVector = .zero
}

// MARK: Add
extension CameraQRCodeMotion {
    mutating func add(_ corners: [CGPoint], at time: TimeInterval) {
        defer { self.corners = corners; self.time = time }
        let elapsed = time - self.time
        guard !self.corners.isEmpty, !corners.isEmpty, elapsed > 0, elapsed < 0.25 else { return velocity = .zero }

        let from = Self.middle(of: self.corners), to = Self.middle(of: corners)
        // Mostly the latest speed; the rest of the earlier one evens out noise.
        velocity = .init(dx: 0.8 * (to.x - from.x) / elapsed + 0.2 * velocity.dx, dy: 0.8 * (to.y - from.y) / elapsed + 0.2 * velocity.dy)
    }
}

// MARK: Predict
extension CameraQRCodeMotion {
    func corners(at time: TimeInterval) -> [CGPoint] {
        let ahead = min(max(time - self.time, 0), Self.maxPrediction)
        guard hypot(velocity.dx, velocity.dy) > Self.minSpeed else { return corners }
        return corners.map { .init(x: $0.x + velocity.dx * ahead, y: $0.y + velocity.dy * ahead) }
    }
}
private extension CameraQRCodeMotion {
    static func middle(of points: [CGPoint]) -> CGPoint {
        let count = CGFloat(points.count)
        return .init(x: points.map(\.x).reduce(0, +) / count, y: points.map(\.y).reduce(0, +) / count)
    }
}
