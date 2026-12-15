//
//  CameraView+QRCodeIndicator.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import UIKit

/// The marks at the corners of the QR code in view, in the focus square's
/// color. They follow the code and lean with it.
@MainActor final class CameraQRCodeIndicatorView: UIView {
    private let marks: CAShapeLayer = .init()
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
    func show(_ code: CameraQRCode, in cameraView: UIView, color: UIColor) {
        if superview !== cameraView {
            frame = cameraView.bounds
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cameraView.addSubview(self)
        }
        marks.strokeColor = color.cgColor

        let path = Self.marksPath(around: code.corners)
        if isShown { slideMarks(to: path) } else { marks.removeAnimation(forKey: Self.slideKey) }
        // The slide above carries the move; the layer's own animation would fight it.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        marks.path = path
        CATransaction.commit()

        guard !isShown else { return }
        isShown = true
        UIView.animate(withDuration: 0.2, delay: 0, options: .beginFromCurrentState) { self.alpha = 1 }
    }
    func hide() {
        guard isShown else { return }
        isShown = false
        UIView.animate(withDuration: 0.2, delay: 0, options: .beginFromCurrentState) { self.alpha = 0 }
    }
}
private extension CameraQRCodeIndicatorView {
    static let slideKey = "slide"

    /// Codes are read less often than the preview draws frames; a short slide
    /// between two readings keeps the marks from stepping.
    func slideMarks(to path: CGPath) {
        let slide = CABasicAnimation(keyPath: "path")
        slide.fromValue = marks.presentation()?.path ?? marks.path
        slide.toValue = path
        slide.duration = 0.1
        slide.timingFunction = .init(name: .linear)
        marks.add(slide, forKey: Self.slideKey)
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
