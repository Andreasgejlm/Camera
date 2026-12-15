//
//  CameraPatchTracker.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import Accelerate
import CoreGraphics

/// Follows a part of the picture from one frame to the next.
enum CameraPatchTracker {
    struct Match {
        /// In fractions of the frame's width and height.
        let offset: CGVector
        /// 1 is the same picture, 0 one that has nothing to do with it.
        let score: Float
    }

    /// The furthest a patch is looked for, as a share of the frame's long side: a hard shake moves about a seventh.
    static let reach = 0.18

    static func follow(_ region: CGRect, from previous: CameraLumaPyramid, to current: CameraLumaPyramid, expecting guess: CGVector) -> Match? {
        guard previous.levels.count == current.levels.count else { return nil }
        var offset = (x: 0.0, y: 0.0)
        var score: Float = 0
        for index in previous.levels.indices.reversed() {
            let from = previous.levels[index], to = current.levels[index]
            guard from.width == to.width, from.height == to.height else { return nil }
            let width = Double(from.width), height = Double(from.height)
            let half = (x: max(Int(region.width * width / 2), 4), y: max(Int(region.height * height / 2), 4))
            let center = (x: Int((region.midX * width).rounded()), y: Int((region.midY * height).rounded()))
            let isCoarsest = index == previous.levels.count - 1
            let start: (x: Int, y: Int)
            let range: Int
            if isCoarsest {
                start = (Int((guess.dx * width).rounded()), Int((guess.dy * height).rounded()))
                range = Int((reach * max(width, height)).rounded())
            } else {
                start = (Int((offset.x * 2).rounded()), Int((offset.y * 2).rounded()))
                range = 3
            }
            let template = from.patch(centerX: center.x, centerY: center.y, halfWidth: half.x, halfHeight: half.y)
            let window = to.patch(centerX: center.x + start.x, centerY: center.y + start.y, halfWidth: half.x + range, halfHeight: half.y + range)
            guard let best = bestMatch(of: template, halfWidth: half.x, halfHeight: half.y, in: window, range: range) else { return nil }
            offset = (Double(start.x) + best.x, Double(start.y) + best.y)
            score = best.score
        }
        let finest = previous.levels[0]
        return Match(offset: CGVector(dx: offset.x / Double(finest.width), dy: offset.y / Double(finest.height)), score: score)
    }

    /// Normalised cross-correlation, which a change of exposure leaves alone.
    static func bestMatch(of template: [Float], halfWidth: Int, halfHeight: Int, in window: [Float], range: Int) -> (x: Double, y: Double, score: Float)? {
        let columns = halfWidth * 2 + 1, rows = halfHeight * 2 + 1, count = Float(columns * rows)
        let wide = columns + range * 2, high = rows + range * 2
        let kernel = vDSP.add(-vDSP.mean(template), template)
        let templateEnergy = vDSP.sumOfSquares(kernel)
        guard templateEnergy > count * 4 else { return nil }

        // `vDSP_imgfir` correlates: it doesn't turn the kernel around, as a convolution would.
        let products = filtered(window, rows: high, columns: wide, kernel: kernel, kernelRows: rows, kernelColumns: columns)
        let ones = [Float](repeating: 1, count: kernel.count)
        let sums = filtered(window, rows: high, columns: wide, kernel: ones, kernelRows: rows, kernelColumns: columns)
        let squares = filtered(vDSP.square(window), rows: high, columns: wide, kernel: ones, kernelRows: rows, kernelColumns: columns)

        let side = range * 2 + 1
        var scores = [Float](repeating: 0, count: side * side)
        for row in 0..<side {
            for column in 0..<side {
                let index = (row + halfHeight) * wide + column + halfWidth
                let energy = squares[index] - sums[index] * sums[index] / count
                scores[row * side + column] = energy > count ? products[index] / (templateEnergy * energy).squareRoot() : 0
            }
        }
        let (index, score) = vDSP.indexOfMaximum(scores)
        let row = Int(index) / side, column = Int(index) % side
        func peak(_ before: Float, _ after: Float) -> Double {
            let curve = before - 2 * score + after
            return curve < 0 ? Double(max(-0.5, min(0.5, 0.5 * (before - after) / curve))) : 0
        }
        let x = column > 0 && column < side - 1 ? peak(scores[Int(index) - 1], scores[Int(index) + 1]) : 0
        let y = row > 0 && row < side - 1 ? peak(scores[Int(index) - side], scores[Int(index) + side]) : 0
        return (Double(column - range) + x, Double(row - range) + y, score)
    }

    private static func filtered(_ image: [Float], rows: Int, columns: Int, kernel: [Float], kernelRows: Int, kernelColumns: Int) -> [Float] {
        var result = [Float](repeating: 0, count: image.count)
        vDSP_imgfir(image, vDSP_Length(rows), vDSP_Length(columns), kernel, &result, vDSP_Length(kernelRows), vDSP_Length(kernelColumns))
        return result
    }
}
