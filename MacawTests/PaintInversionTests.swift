import XCTest
#if os(macOS)
import AppKit
import PDFKit
@testable import Macaw

final class PaintInversionTests: XCTestCase {
    func testInversionUsesTheOutputOfIntrinsicEffectsAndPreservesMaskCoverageAndTileColors() throws {
        let cases: [(String, String)] = [
            ("half opacity", ##"<rect width="100" height="100" fill="#4080c0" fill-opacity="0.5"/>"##),
            ("color matrix", """
             <defs><filter id="f"><feColorMatrix type="matrix"
               values="0 0 0 0 1  0 0 0 0 0  0 0 0 0 0  0 0 0 1 0"/></filter></defs>
             <g filter="url(#f)"><rect width="100" height="100" fill="blue"/></g>
             """),
            ("mask", """
             <defs><mask id="m" maskUnits="userSpaceOnUse"><rect width="100" height="100" fill="#888"/></mask></defs>
             <rect width="100" height="100" fill="#4080c0" mask="url(#m)"/>
             """),
            ("pattern", """
             <defs><pattern id="p" patternUnits="userSpaceOnUse" width="10" height="10">
               <rect width="10" height="10" fill="#4080c0"/></pattern></defs>
             <rect width="100" height="100" fill="url(#p)"/>
             """)
        ]
        for (name, body) in cases {
            let node = try SVGParser.parse(text: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">\(body)</svg>
                """)
            let view = MacawView(node: node, frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            let original = try pixel(in: view)
            view.invertsColors = true
            let inverted = try pixel(in: view)
            XCTAssertGreaterThan(original.alphaComponent, 0.1, name)
            XCTAssertEqual(inverted.alphaComponent, original.alphaComponent, accuracy: 0.01, name)
            XCTAssertEqual(inverted.redComponent, 1 - original.redComponent, accuracy: 0.04, name)
            XCTAssertEqual(inverted.greenComponent, 1 - original.greenComponent, accuracy: 0.04, name)
            XCTAssertEqual(inverted.blueComponent, 1 - original.blueComponent, accuracy: 0.04, name)
            view.invertsColors = false
            XCTAssertEqual(try pixel(in: view), original, name)
        }
    }

    func testOrdinaryGlyphsInAColorFontRemainSearchableInTheInvertedPDF() throws {
        let node = try SVGParser.parse(text: """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
              <text x="5" y="55" font-family="Apple Color Emoji" font-size="18" fill="magenta">123#🍎</text>
            </svg>
            """)
        let view = MacawView(node: node, frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let original = try pdfDrawing(of: view)
        XCTAssertTrue(original.text.filter { !$0.isWhitespace }.contains("123#"), original.text)
        view.invertsColors = true
        let inverted = try pdfDrawing(of: view)
        XCTAssertTrue(inverted.text.filter { !$0.isWhitespace }.contains("123#"), inverted.text)
    }

    func testEmojiKeepsItsOwnColorsBesideInvertedNativeText() throws {
        let node = try SVGParser.parse(text: """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
              <text x="5" y="55" font-family="Helvetica" font-size="24" fill="#204060">Ab🍎Cd</text>
            </svg>
            """)
        let view = MacawView(node: node, frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let original = try pdfDrawing(of: view).image
        view.invertsColors = true
        let inverted = try pdfDrawing(of: view)
        XCTAssertTrue(inverted.text.contains("Ab") && inverted.text.contains("Cd"))
        var applePixels = 0
        var unchangedApplePixels = 0
        for y in 0..<100 {
            for x in 0..<100 {
                let before = original.color(x, y)
                guard before.alphaComponent > 0.9, before.redComponent > 0.6,
                      before.greenComponent < 0.35, before.blueComponent < 0.35 else { continue }
                applePixels += 1
                let after = inverted.image.color(x, y)
                if abs(after.redComponent - before.redComponent) < 0.02,
                   abs(after.greenComponent - before.greenComponent) < 0.02,
                   abs(after.blueComponent - before.blueComponent) < 0.02,
                   abs(after.alphaComponent - before.alphaComponent) < 0.02 {
                    unchangedApplePixels += 1
                }
            }
        }
        XCTAssertGreaterThan(applePixels, 20)
        XCTAssertGreaterThan(Double(unchangedApplePixels) / Double(max(1, applePixels)), 0.95)
    }

    func testInversionIncludesImplicitTextStrokePaint() throws {
        let node = try SVGParser.parse(text: """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
              <defs><linearGradient id="g"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient></defs>
              <text x="5" y="65" font-family="Helvetica" font-size="44"
                    fill="none" stroke="url(#g)" stroke-width="8">AB</text>
            </svg>
            """)
        let view = MacawView(node: node, frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let original = try pdfDrawing(of: view).image
        view.invertsColors = true
        let inverted = try pdfDrawing(of: view).image
        var opaquePixels = 0
        for y in 0..<100 {
            for x in 0..<100 where original.color(x, y).alphaComponent > 0.95 {
                opaquePixels += 1
                let color = inverted.color(x, y)
                if color.alphaComponent < 0.95 || color.redComponent < 0.95 || color.greenComponent < 0.95 ||
                    color.blueComponent < 0.95 {
                    XCTFail("Expected an opaque white stroke at (\(x), \(y))")
                    return
                }
            }
        }
        XCTAssertGreaterThan(opaquePixels, 20)
    }

    func testMixedColorFontTextKeepsItsLineBreaksAndPositionsInPDF() throws {
        for label in ["Ab🍎\nCd", "  Ab🍎Cd", "אב🍎גד"] {
            let node = Text(text: label, font: Font(name: "Helvetica", size: 20), fill: Color.fuchsia,
                            place: Transform.move(dx: 5, dy: 20))
            let view = MacawView(node: node, frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            let original = try pdfDrawing(of: view)
            view.invertsColors = true
            let inverted = try pdfDrawing(of: view)
            let word = label.contains("Cd") ? "Cd" : "גד"
            XCTAssertTrue(original.text.contains(word), label)
            XCTAssertTrue(inverted.text.contains(word), label)

            // PDFKit's typographic selection bounds can include an adjacent fallback font's
            // ascent. Sample actual painted letters to verify both their baseline and their advance.
            var letterPixels = 0
            var matchingPixels = 0
            for y in 0..<100 {
                for x in 0..<100 {
                    let before = original.image.color(x, y)
                    guard before.alphaComponent > 0.9, before.redComponent > 0.9,
                          before.greenComponent < 0.1, before.blueComponent > 0.9 else { continue }
                    letterPixels += 1
                    let after = inverted.image.color(x, y)
                    if after.alphaComponent > 0.8, after.redComponent < 0.1, after.greenComponent > 0.9,
                       after.blueComponent < 0.1 { matchingPixels += 1 }
                }
            }
            XCTAssertGreaterThan(letterPixels, 20, label)
            XCTAssertGreaterThan(Double(matchingPixels) / Double(max(1, letterPixels)), 0.95, label)
        }
    }

    private struct Pixels {
        let bytes: Data

        func color(_ x: Int, _ y: Int) -> NSColor {
            let start = 4 * (y * 100 + x)
            let alpha = CGFloat(bytes[start + 3])
            let divisor = max(alpha, 1)
            return NSColor(srgbRed: CGFloat(bytes[start]) / divisor, green: CGFloat(bytes[start + 1]) / divisor,
                           blue: CGFloat(bytes[start + 2]) / divisor, alpha: alpha / 255)
        }
    }

    private func pixel(in view: MacawView) throws -> NSColor {
        let image = try pdfDrawing(of: view).image
        return image.color(45, 45)
    }

    private func pdfDrawing(of view: MacawView) throws -> (text: String, image: Pixels) {
        view.layoutSubtreeIfNeeded()
        let document = try XCTUnwrap(PDFDocument(data: view.dataWithPDF(inside: view.bounds)))
        let page = try XCTUnwrap(document.page(at: 0))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.drawPDFPage(try XCTUnwrap(page.pageRef))
        return (page.string ?? "", Pixels(bytes: Data(bytes: try XCTUnwrap(ctx.data), count: ctx.bytesPerRow * ctx.height)))
    }
}
#endif
