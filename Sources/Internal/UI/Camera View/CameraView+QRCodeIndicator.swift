//
//  CameraView+QRCodeIndicator.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import UIKit

/// The marks at the corners of the QR code in view, in the focus square's
/// color. They follow the code and lean with it.
@MainActor final class CameraQRCodeIndicatorView: UIView {
    private let marks: CAShapeLayer = .init()
    private var corners: [CGPoint] = []
    private(set) var isShown: Bool = false

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        alpha = 0
        marks.fillColor = nil
        marks.lineWidth = 3
        marks.lineCap = .round
        marks.lineJoin = .round
        layer.addSublayer(marks)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

// MARK: Show & Hide
extension CameraQRCodeIndicatorView {
    /// Called for every preview frame while a code is in view, so the marks
    /// are set in place without an animation, which would make them trail.
    func show(around corners: [CGPoint], in cameraView: UIView, color: UIColor) {
        if superview !== cameraView {
            frame = cameraView.bounds
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cameraView.addSubview(self)
        }
        if !isShown || Self.haveMoved(corners, from: self.corners) {
            self.corners = corners
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            marks.strokeColor = color.cgColor
            marks.path = Self.marksPath(around: corners)
            CATransaction.commit()
        }

        guard !isShown else { return }
        isShown = true
        UIView.animate(withDuration: 0.12, delay: 0, options: .beginFromCurrentState) { self.alpha = 1 }
    }
    func hide(animated: Bool) {
        isShown = false
        guard animated else {
            layer.removeAllAnimations()
            return alpha = 0
        }
        guard alpha > 0 else { return }
        UIView.animate(withDuration: 0.15, delay: 0, options: .beginFromCurrentState) { self.alpha = 0 }
    }
    /// Ignores the jitter of a code that lies still.
    static func haveMoved(_ corners: [CGPoint], from previous: [CGPoint]) -> Bool {
        guard corners.count == previous.count else { return true }
        return zip(corners, previous).contains { abs($0.x - $1.x) > 0.3 || abs($0.y - $1.y) > 0.3 }
    }
}

// MARK: Path
extension CameraQRCodeIndicatorView {
    /// A rounded angle at each corner, a little outside the code. Empty for
    /// anything but four corners.
    static func marksPath(around corners: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard corners.count == 4 else { return path }

        let outer = outset(corners, by: 10)
        for index in outer.indices {
            let corner = outer[index], previous = outer[(index + 3) % 4], next = outer[(index + 1) % 4]
            let arm = min(distance(corner, previous), distance(corner, next)) * 0.22
            let radius = arm * 0.3
            path.move(to: point(from: corner, toward: previous, by: arm))
            path.addLine(to: point(from: corner, toward: previous, by: radius))
            path.addQuadCurve(to: point(from: corner, toward: next, by: radius), control: corner)
            path.addLine(to: point(from: corner, toward: next, by: arm))
        }
        return path
    }
}
private extension CameraQRCodeIndicatorView {
    /// Moves each corner away from the middle of the code.
    static func outset(_ corners: [CGPoint], by margin: CGFloat) -> [CGPoint] {
        let middle = CGPoint(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4)
        return corners.map { point(from: $0, toward: middle, by: -margin) }
    }
    static func point(from start: CGPoint, toward end: CGPoint, by length: CGFloat) -> CGPoint {
        let total = distance(start, end)
        guard total > 0 else { return start }
        return .init(x: start.x + (end.x - start.x) * length / total, y: start.y + (end.y - start.y) * length / total)
    }
    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }
}
