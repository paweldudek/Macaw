#if os(macOS)
import AppKit
import CoreText
import XCTest
@testable import Macaw

final class ProcessFontTests: XCTestCase {
    func testTextUsesAFontRegisteredAfterTheFirstLayout() throws {
        // This synthetic font has a single visible glyph. Its M is a solid box one em wide.
        let url = URL(fileURLWithPath: #file).deletingLastPathComponent().appendingPathComponent("MacawBox.ttf")
        let provider = try XCTUnwrap(CGDataProvider(url: url as CFURL))
        let font = try XCTUnwrap(CGFont(provider))

        func label(_ name: String) -> Text {
            Text(text: "MM", font: Font(name: name, size: 40))
        }
        let fallback = label("Courier New").bounds.w
        XCTAssertEqual(label("Macaw Box, Courier New").bounds.w, fallback)
        guard CTFontManagerRegisterGraphicsFont(font, nil) else {
            return XCTFail("Could not register the test font")
        }
        defer { CTFontManagerUnregisterGraphicsFont(font, nil) }

        for name in ["Macaw Box", "MacawBox-Regular", "Missing Font, 'Macaw Box', Courier New"] {
            XCTAssertEqual(label(name).bounds.w, 80, accuracy: 0.01, name)
        }
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="100" height="60">
          <text x="10" y="48" font-family="Macaw Box" font-size="40">MM</text>
        </svg>
        """
        let node = try SVGParser.parse(text: svg)
        let image = node.toNativeImage(size: Size(w: 100, h: 60))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        // Both boxes have 2pt side bearings. Their centers are solid and the gap is transparent.
        for x in [30, 70] {
            XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: x, y: 34)).alphaComponent, 1)
        }
        XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: 50, y: 34)).alphaComponent, 0)
        XCTAssertEqual(label("Missing Font, Courier New").bounds.w, fallback)
        XCTAssertEqual(label("Courier New, Macaw Box").bounds.w, fallback)
    }
}
#endif
