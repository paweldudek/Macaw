#if os(macOS)
import AppKit
import XCTest

struct SnapshotBitmap: Equatable {
    let width: Int
    let height: Int
    let rgba: Data

    init(_ image: NSImage) throws {
        let first = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        width = first.width
        height = first.height
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                                 CGBitmapInfo.byteOrder32Big.rawValue))
        context.setBlendMode(.copy)
        context.draw(first, in: CGRect(x: 0, y: 0, width: width, height: height))
        rgba = Data(bytes: try XCTUnwrap(context.data), count: width * height * 4)
    }

    /// Marks changed pixels and any area present in only one image.
    func difference(from other: Self) -> NSImage {
        let w = max(width, other.width)
        let h = max(height, other.height)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: w * 4, bitsPerPixel: 32)!
        let pixels = rep.bitmapData!
        for y in 0..<h {
            for x in 0..<w {
                let lhs = (y * width + x) * 4
                let rhs = (y * other.width + x) * 4
                let overlaps = x < min(width, other.width) && y < min(height, other.height)
                let differs = overlaps ? (0..<4).contains { rgba[lhs + $0] != other.rgba[rhs + $0] }
                    : (x < width && y < height) || (x < other.width && y < other.height)
                let index = (y * w + x) * 4
                pixels[index] = differs ? 255 : 0
                pixels[index + 1] = 0
                pixels[index + 2] = differs ? 255 : 0
                pixels[index + 3] = differs ? 255 : 0
            }
        }
        let image = NSImage(size: NSSize(width: w, height: h))
        image.addRepresentation(rep)
        return image
    }
}
#endif
