//
//  CameraQRCodeFollower.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import CoreGraphics

/// Where a QR code is in the frame being drawn: its place in an earlier frame
/// it was read in, moved on by how the picture has moved since.
///
/// Reading a frame takes a few milliseconds, by when newer ones have been
/// drawn, and a blurred frame can't be read at all. How the code's surroundings
/// moved from frame to frame can be told at once and from blurred frames too,
/// so the two together keep to the code where either alone would not. All
/// places are 0 to 1 from the frame's top left.
struct CameraQRCodeFollower {
    /// What a reading has to be told when it comes back, to be placed right.
    struct Moment: Equatable {
        fileprivate let path: CGVector
        fileprivate let run: Int
    }

    /// The code's corners in the frame it was read in, and how far the picture had moved by then.
    private var anchor: (corners: [CGPoint], path: CGVector)?
    /// How far the picture around the code has moved since this run began.
    private var path: CGVector = .zero
    /// A new run starts when the code could not be followed. Readings from before are of no use then.
    private var run: Int = 0
    private var lastStep: CGVector = .zero
    private var previous: CameraLumaPyramid?
}

// MARK: Follow
extension CameraQRCodeFollower {
    /// Nil until the code has been read, and after it was lost.
    var corners: [CGPoint]? {
        guard let anchor else { return nil }
        return anchor.corners.map { .init(x: $0.x + path.dx - anchor.path.dx, y: $0.y + path.dy - anchor.path.dy) }
    }
    var moment: Moment { .init(path: path, run: run) }

    /// Takes the next frame. Without its brightness (nil) the code stays where it was read.
    mutating func advance(to frame: CameraLumaPyramid?) {
        defer { previous = frame }
        guard let corners, let previous, let frame else { return }

        let bounds = CameraQRCode(text: "", corners: corners).bounds
        // With a little of what surrounds it, which does not move by itself.
        let region = bounds.insetBy(dx: -bounds.width * 0.1, dy: -bounds.height * 0.1)
        guard region.intersects(.init(x: 0, y: 0, width: 1, height: 1)),
              let match = CameraPatchTracker.follow(region, from: previous, to: frame, expecting: lastStep), match.score > 0.5
        else { return lose() }
        path.dx += match.offset.dx
        path.dy += match.offset.dy
        lastStep = match.offset
    }
    /// Takes a reading of the frame that was current at `moment`.
    mutating func place(_ corners: [CGPoint], at moment: Moment) {
        guard moment.run == run, !corners.isEmpty else { return }

        var corners = corners
        if let anchor, anchor.corners.count == corners.count {
            let size = CameraQRCode(text: "", corners: corners).bounds.width
            let expected = anchor.corners.map { CGPoint(x: $0.x + moment.path.dx - anchor.path.dx, y: $0.y + moment.path.dy - anchor.path.dy) }
            // Readings of a code lying still differ by a hair each time, which would make the marks tremble. The smaller
            // the difference, the less of it is taken over.
            let difference = zip(corners, expected).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
            let share = size > 0 ? min(1, 0.2 + difference / size * 20) : 1
            corners = zip(corners, expected).map { .init(x: $1.x + ($0.x - $1.x) * share, y: $1.y + ($0.y - $1.y) * share) }
        }
        anchor = (corners, moment.path)
    }
    mutating func lose() {
        anchor = nil
        path = .zero
        lastStep = .zero
        run += 1
    }
}
