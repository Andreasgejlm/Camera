//
//  CameraLumaPyramid.swift of MijickCamera
//
//  Copyright ©2024 Mijick. All rights reserved.


import Accelerate
import CoreGraphics
import CoreVideo

/// A gray picture in three sizes, each half the one before.
struct CameraLumaPyramid {
    struct Level {
        let width: Int
        let height: Int
        let pixels: [Float]
    }

    /// Long side of the largest level. A code a tenth as wide as the picture is 48 pixels here, enough to place it to a
    /// fraction of a point.
    static let longSide = 480
    let levels: [Level]

    init?(luma: UnsafeMutableRawPointer, width: Int, height: Int, rowBytes: Int) {
        guard width > 0, height > 0 else { return nil }
        // Rows can be skipped for free; a 4K frame has more than enough of them.
        let skip = max(1, min(width, height) / 1080)
        var source = vImage_Buffer(data: luma, height: vImagePixelCount(height / skip), width: vImagePixelCount(width), rowBytes: rowBytes * skip)
        let scale = Double(Self.longSide) / Double(max(width, height))
        var size = (width: Int((Double(width) * scale).rounded()), height: Int((Double(height) * scale).rounded()))

        var levels: [Level] = []
        var bytes: [UInt8] = []
        for _ in 0..<3 {
            var smaller = [UInt8](repeating: 0, count: size.width * size.height)
            let error = smaller.withUnsafeMutableBytes { target -> vImage_Error in
                var destination = vImage_Buffer(data: target.baseAddress, height: vImagePixelCount(size.height), width: vImagePixelCount(size.width), rowBytes: size.width)
                if let last = levels.last {
                    return bytes.withUnsafeMutableBytes { from in
                        var larger = vImage_Buffer(data: from.baseAddress, height: vImagePixelCount(last.height), width: vImagePixelCount(last.width), rowBytes: last.width)
                        return vImageScale_Planar8(&larger, &destination, nil, vImage_Flags(kvImageNoFlags))
                    }
                }
                return vImageScale_Planar8(&source, &destination, nil, vImage_Flags(kvImageNoFlags))
            }
            guard error == kvImageNoError else { return nil }
            levels.append(Level(width: size.width, height: size.height, pixels: vDSP.integerToFloatingPoint(smaller, floatingPointType: Float.self)))
            bytes = smaller
            size = (size.width / 2, size.height / 2)
        }
        self.levels = levels
    }
}

// MARK: From A Camera Frame
extension CameraLumaPyramid {
    /// The brightness plane of a frame. Nil for a format without an 8-bit one.
    init?(_ pixelBuffer: CVPixelBuffer) {
        let formats = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        guard formats.contains(CVPixelBufferGetPixelFormatType(pixelBuffer)), CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let luma = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
        self.init(luma: luma, width: CVPixelBufferGetWidthOfPlane(pixelBuffer, 0), height: CVPixelBufferGetHeightOfPlane(pixelBuffer, 0), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0))
    }
}

// MARK: Patches
extension CameraLumaPyramid.Level {
    /// The pixels around a centre; past the picture's edge, its edge repeated.
    func patch(centerX: Int, centerY: Int, halfWidth: Int, halfHeight: Int) -> [Float] {
        let columns = halfWidth * 2 + 1, rows = halfHeight * 2 + 1
        var result = [Float](repeating: 0, count: columns * rows)
        result.withUnsafeMutableBufferPointer { target in
            pixels.withUnsafeBufferPointer { source in
                for row in 0..<rows {
                    let y = min(max(centerY - halfHeight + row, 0), height - 1)
                    let left = centerX - halfWidth
                    let start = min(max(left, 0), width - 1), end = max(min(left + columns, width), start + 1)
                    let out = target.baseAddress! + row * columns
                    let before = min(max(start - left, 0), columns - 1), count = min(end - start, columns - before)
                    vDSP_vfill(source.baseAddress! + y * width, out, 1, vDSP_Length(columns))
                    (out + before).update(from: source.baseAddress! + y * width + start, count: count)
                    let after = columns - before - count
                    if after > 0 { vDSP_vfill(source.baseAddress! + y * width + end - 1, out + before + count, 1, vDSP_Length(after)) }
                }
            }
        }
        return result
    }
}
