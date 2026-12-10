import XCTest

#if SWIFT_PACKAGE
@testable import Macaw
#elseif os(OSX)
@testable import MacawOSX
#elseif os(iOS)
@testable import Macaw
#endif

class MacawSVGTests: XCTestCase {
    
    private let testFolderName = "MacawTestOutputData"

    func testFractionalTransformMatchesFixtureAndRoundTrips() {
        let transform = Transform(m11: 2.5, m22: 0.125, dx: -1.75)
        let fixture = "2.5, 0, 0, 0.125, -1.75, 0"
        XCTAssertEqual(transform.toString(), fixture)
        XCTAssertEqual(Transform(string: transform.toString()).dx, transform.dx)
    }

    #if os(macOS)
    func testSnapshotMatchesIdenticalPixelsInGrayscaleAndRGB() throws {
        func image(space: CGColorSpace, channels: Int, bytes: [UInt8]) throws -> NSImage {
            let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
            let image = try XCTUnwrap(CGImage(width: 3, height: 1, bitsPerComponent: 8, bitsPerPixel: channels * 8,
                                             bytesPerRow: 3 * channels, space: space,
                                             bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                             provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            return NSImage(cgImage: image, size: .zero)
        }
        // Opaque white, half-opaque black, then transparent black in both buffers.
        let gray = try image(space: CGColorSpaceCreateDeviceGray(), channels: 2, bytes: [255, 255, 0, 128, 0, 0])
        let rgb = try image(space: CGColorSpace(name: CGColorSpace.sRGB)!, channels: 4,
                            bytes: [255, 255, 255, 255, 0, 0, 0, 128, 0, 0, 0, 0])
        XCTAssertEqual(try SnapshotBitmap(gray), try SnapshotBitmap(rgb))
    }

    func testMaskCoverageUsesBothColorAndOpacity() throws {
        let svg = """
        <svg width="60" height="10" xmlns="http://www.w3.org/2000/svg">
          <defs><mask id="m" maskUnits="userSpaceOnUse">
            <rect width="10" height="10" fill="white"/>
            <rect x="10" width="10" height="10" fill="black"/>
            <rect x="20" width="10" height="10" fill="red"/>
            <rect x="30" width="10" height="10" fill="blue"/>
            <rect x="40" width="10" height="10" fill="white" fill-opacity="0.5"/>
          </mask></defs>
          <rect width="60" height="10" fill="darkblue" mask="url(#m)"/>
        </svg>
        """
        let node = try SVGParser.parse(text: svg)
        let actual = try SnapshotBitmap(node.toNativeImage(size: Size(w: 60, h: 10)))
        for (index, expected) in [255, 0, 54, 18, 128, 0].enumerated() {
            let alpha = actual.rgba[(5 * actual.width + index * 10 + 5) * 4 + 3]
            XCTAssertEqual(Double(alpha), Double(expected), accuracy: 1, "mask band \(index)")
        }
    }

    func testMaskLuminanceUsesItsColorInterpolation() throws {
        for (space, expected) in [("sRGB", 128), ("linearRGB", 55)] {
            let svg = """
            <svg width="8" height="8" xmlns="http://www.w3.org/2000/svg">
              <defs color-interpolation="\(space)"><mask id="m">
                <rect width="8" height="8" fill="#808080"/>
              </mask></defs>
              <rect width="8" height="8" fill="red" mask="url(#m)"/>
            </svg>
            """
            let source = try SVGParser.parse(text: svg)
            let saved = SVGSerializer.serialize(node: source, width: 8, height: 8)
            for node in [source, try SVGParser.parse(text: saved)] {
                let image = node.toNativeImage(size: Size(w: 8, h: 8))
                let alpha = try SnapshotBitmap(image).rgba[(4 * 8 + 4) * 4 + 3]
                XCTAssertEqual(Double(alpha), Double(expected), accuracy: 1, space)
            }
        }
    }

    func testMaskOpacityIsIndependentOfChildCountAndMultipliesTargetOpacity() throws {
        for (extra, targetOpacity, parentOpacity, expected) in [
            ("", 1.0, 1.0, 128), ("<rect x='6' width='1' height='1'/>", 1.0, 1.0, 128),
            ("", 0.5, 1.0, 64), ("", 1.0, 0.5, 64)
        ] {
            let svg = """
            <svg width="8" height="8" xmlns="http://www.w3.org/2000/svg">
              <defs><mask id="m"><rect width="8" height="8" fill="white" opacity="0.5"/>\(extra)</mask></defs>
              <rect id="target" width="8" height="8" fill="red" mask="url(#m)"/>
            </svg>
            """
            let node = try SVGParser.parse(text: svg)
            let target = try XCTUnwrap(node.nodeBy(tag: "target"))
            target.opacity = targetOpacity
            let parent = Group(contents: [target], opacity: parentOpacity)
            let image = parent.toNativeImage(size: Size(w: 8, h: 8))
            let alpha = try SnapshotBitmap(image).rgba[(4 * 8 + 4) * 4 + 3]
            XCTAssertEqual(Double(alpha), Double(expected), accuracy: 1,
                           "target \(targetOpacity), parent \(parentOpacity), extra child \(extra)")
        }
    }

    func testMaskedRootOpacityIsAppliedOnce() throws {
        let target = Shape(form: Rect(x: 0, y: 0, w: 8, h: 8), fill: Color.red)
        target.mask = Shape(form: Rect(x: 0, y: 0, w: 8, h: 8), fill: Color.white)
        target.opacity = 0.5
        let image = target.toNativeImage(size: Size(w: 8, h: 8))
        let alpha = try SnapshotBitmap(image).rgba[(4 * 8 + 4) * 4 + 3]
        XCTAssertEqual(Double(alpha), 128, accuracy: 1)
    }

    func testHiddenDefinitionsStillSupplyVisibleMasks() throws {
        for (definition, child, expected) in [("none", "", 255), ("inline", "display='none'", 0)] {
            let svg = """
            <svg width="8" height="8" xmlns="http://www.w3.org/2000/svg">
              <defs display="\(definition)"><mask id="m"><rect width="8" height="8" fill="white" \(child)/></mask></defs>
              <rect width="8" height="8" fill="red" mask="url(#m)"/>
            </svg>
            """
            let image = try SVGParser.parse(text: svg).toNativeImage(size: Size(w: 8, h: 8))
            let alpha = try SnapshotBitmap(image).rgba[(4 * 8 + 4) * 4 + 3]
            XCTAssertEqual(Int(alpha), expected, svg)
        }
    }

    func testSnapshotDetectsColorOpacityAndDimensionChanges() throws {
        func sample(_ color: CGColor, width: Int = 1, height: Int = 2) throws -> SnapshotBitmap {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let image = try XCTUnwrap(context.makeImage())
            return try SnapshotBitmap(NSImage(cgImage: image, size: .zero))
        }
        let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        let translucent = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5)
        let reference = try sample(red)
        XCTAssertNotEqual(reference, try sample(blue))
        XCTAssertNotEqual(reference, try sample(translucent))
        XCTAssertNotEqual(reference, try sample(red, width: 2, height: 1))
    }
    #endif

    func compareResults(nodeContent: String?, referenceContent: String?) {
        guard let nodeContent = nodeContent else {
            XCTFail("nodeContent is empty")
            return
        }
        guard let referenceContent = referenceContent else {
            XCTFail("referenceContent is empty")
            return
        }

        if nodeContent != referenceContent {
            XCTFail("nodeContent is not equal to referenceContent" + TestUtils.prettyFirstDifferenceBetweenStrings(s1: nodeContent, s2: referenceContent))
        }
    }

    func validate(node: Node, referenceFile: String) {
        let bundle = TestUtils.resources
        
        do {
            if let path = bundle.path(forResource: referenceFile, ofType: "reference") {
                let clipReferenceContent = try String.init(contentsOfFile: path).trimmingCharacters(in: .newlines)
                let result = SVGSerializer.serialize(node: node)
                compareResults(nodeContent: result, referenceContent: clipReferenceContent)
            } else {
                XCTFail("No file \(referenceFile)")
            }
        } catch {
            XCTFail(error.localizedDescription)
        }
    }
    
    func validate(_ testResource: String) {
        let bundle = TestUtils.resources
        do {
            let node = try SVGParser.parse(resource: testResource, fromBundle: bundle)
            validate(node: node, referenceFile: testResource)
        } catch {
            XCTFail(error.localizedDescription)
        }
    }

    func createWithPath(_ testResourcePath: String) {
        do {
            let node = try SVGParser.parse(fullPath: testResourcePath)
            let result = SVGSerializer.serialize(node: node)
            let path = testResourcePath.replacingOccurrences(of: ".svg", with: ".reference")
            try result.write(to: URL(fileURLWithPath: path), atomically: true, encoding: String.Encoding.utf8)
        } catch {
            XCTFail(error.localizedDescription)
        }
    }

    func createReference(node: Node, name: String) {
        let bundle = TestUtils.resources
        do {
            let result = SVGSerializer.serialize(node: node)
            let path = bundle.bundlePath + "/" + name + ".reference"
            try result.write(to: URL(fileURLWithPath: path), atomically: true, encoding: String.Encoding.utf8)
        } catch {
            XCTFail(error.localizedDescription)
        }
    }
    
    func testTextBasicTransform() {
        let text1 = Text(text: "Point")
        text1.place = Transform(m11: cos(.pi/4.0), m12: -sin(.pi/4.0), m21: sin(.pi/4.0), m22: cos(.pi/4.0), dx: 0, dy: 0)
        let group1 = Group(contents: [text1])
        group1.place = Transform(dx: 100, dy: 100)
        let node = Group(contents: [group1])
        
        validate(node: node, referenceFile: "textBasicTransform")
    }

    func testClipManual() {
        let path1 = Rect(x: 10, y: 10, w: 90, h: 90)
        let circle1 = Circle(cx: 20, cy: 20, r: 20).fill(with: Color.red)
        circle1.clip = path1
        let path2 = Rect(x: 110, y: 110, w: 190, h: 190)
        let circle2 = Circle(cx: 120, cy: 120, r: 20).fill(with: Color.green)
        circle2.clip = path2
        let node = Group(contents:[circle1, circle2])

        validate(node: node, referenceFile: "clipManual")
    }

    func testSVGClearColor() {
        let node = Ellipse(cx: 20, cy: 20, rx: 20, ry:20).arc(shift: 0, extent: 6.28318500518799).fill(with: Color.clear)
        node.stroke = Stroke(fill: Color.clear)

        validate(node: node, referenceFile: "clearColor")
    }

    func testSVGArcsGroup() {
        let g1 = Group(contents:[Ellipse(cx: 20, cy: 20, rx: 20, ry:20).arc(shift: 0, extent: 6.28318500518799).stroke(fill: Color.green)], place: Transform(dx:10, dy: 10))
        let g2 = Group(contents:[Ellipse(cx: 20, cy: 20, rx: 20, ry:20).arc(shift: 1.570796251297, extent: 1.57079637050629).stroke(fill: Color.green)], place: Transform(dx:10, dy: 140))
        let g3 = Group(contents:[Ellipse(cx: 20, cy: 20, rx: 20, ry:20).arc(shift: 3.14159250259399, extent: 2.67794513702393).stroke(fill: Color.green)], place: Transform(dx:110, dy: 140) )
        let group = Group(contents:[g1, g2, g3])

        validate(node: group, referenceFile: "arcsgroup")
    }
    
    func testSVGImage() {
        let bundle = TestUtils.resources
        if let path = bundle.path(forResource: "small-logo", ofType: "png") {
            if let mImage = MImage(contentsOfFile: path), let base64Content = MImagePNGRepresentation(mImage)?.base64EncodedString() {
                let imageSize = mImage.size
                let imageReferenceContent = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" version=\"1.1\"  ><image    xlink:href=\"data:image/png;base64,\(String(base64Content))\" width=\"\(imageSize.width)\" height=\"\(imageSize.height)\" /></svg>"
                
                let node = Image(image: mImage)
                let imageSerialization = SVGSerializer.serialize(node: node)
                XCTAssertEqual(imageSerialization, imageReferenceContent)
            }
        }
    }
    
    func testViewBox() {
        validate("viewBox")
    }
 
    func testClipWithParser() {
        validate("clip")
    }
    
    func testCSSStyleReference() {
        validate("style")
    }
    
    func testSVGTransformSkew() {
        validate("transform")
    }
    
    func testSVGEllipse() {
        validate("ellipse")
    }
    
    func testSVGCircle() {
        validate("circle")
    }
    
    func testSVGGroup() {
        validate("group")
    }
    
    func testSVGLine() {
        validate("line")
    }
    
    func testSVGPolygon() {
        validate("polygon")
    }
    
    func testSVGPolyline() {
        validate("polyline")
    }
    
    func testSVGRect() {
        validate("rect")
    }
    
    func testSVGRoundRect() {
        validate("roundRect")
    }
    
    func testSVGTriangle() {
        validate("triangle")
    }
    
    func validateJSON(node: Node, referenceFile: String) {
        let bundle = TestUtils.resources
        do {
            if let path = bundle.path(forResource: referenceFile, ofType: "reference") {

                let referenceContent = try String(contentsOfFile: path)
                let nodeContent = String(data: getJSONData(node: node), encoding: String.Encoding.utf8)
                compareResults(nodeContent: nodeContent, referenceContent: referenceContent)
                
                #if os(macOS)
                try validateImage(node: node, referenceFile: referenceFile)
                #endif
            } else {
                XCTFail("No file \(referenceFile)")
            }
        } catch {
            XCTFail(error.localizedDescription)
        }
    }
    
    func validateJSON(_ testResource: String) {
        let bundle = TestUtils.resources
        do {
            let node = try SVGParser.parse(resource: testResource, fromBundle: bundle)
            validateJSON(node: node, referenceFile: testResource)
        } catch {
            XCTFail(error.localizedDescription)
        }
    }
    
    #if os(macOS)
    private func validateImage(node: Node, referenceFile: String) throws {
        let bundle = TestUtils.resources
        let url = try XCTUnwrap(bundle.url(forResource: referenceFile, withExtension: "png"))
        let referenceImage = try XCTUnwrap(NSImage(contentsOf: url))
        let expected = try SnapshotBitmap(referenceImage)
        // The reference supplies the viewport for percentage-sized SVGs. Content bounds
        // can extend beyond it and depend on the display scale used to measure a stroke.
        let nodeImage = node.toNativeImage(size: Size(w: Double(expected.width), h: Double(expected.height)))
        let actual = try SnapshotBitmap(nodeImage)
        guard actual != expected else { return }

        XCTContext.runActivity(named: referenceFile) { activity in
            for (name, image) in [("Expected", referenceImage), ("Actual", nodeImage),
                                  ("Changed pixels", expected.difference(from: actual))] {
                let attachment = XCTAttachment(image: image)
                attachment.name = name
                attachment.lifetime = .keepAlways
                activity.add(attachment)
            }
        }
        XCTFail("\(referenceFile) differs. Expected \(expected.width)×\(expected.height), rendered \(actual.width)×\(actual.height). See the attached images.")
    }
    #endif

    func createJSON(_ testResourcePath: String) {
        do {
            let bundle = TestUtils.resources
            let node = try SVGParser.parse(resource: testResourcePath, fromBundle: bundle)
            let fileName = testResourcePath + ".reference"
            let jsonData = getJSONData(node: node)
            print("New reference file in \(String(writeToFile(data: jsonData, fileName: fileName)!.path))")
        } catch {
            XCTFail(error.localizedDescription)
        }
    }

    func getJSONData(node: Node) -> Data {
        guard let serializableNode = node as? Serializable else {
            XCTFail()
            return Data()
        }
        do {
            #if os(OSX)
            if #available(OSX 10.13, *) {
                return try JSONSerialization.data(withJSONObject: serializableNode.toDictionary(), options: [.prettyPrinted, .sortedKeys])
            } else {
                return try JSONSerialization.data(withJSONObject: serializableNode.toDictionary(), options: .prettyPrinted)
            }
            #endif
            
            #if os(iOS)
            if #available(iOS 11.0, *) {
                return try JSONSerialization.data(withJSONObject: serializableNode.toDictionary(), options: [.prettyPrinted, .sortedKeys])
            } else {
                return try JSONSerialization.data(withJSONObject: serializableNode.toDictionary(), options: .prettyPrinted)
            }
            #endif
        } catch {
            XCTFail(error.localizedDescription)
            return Data()
        }
    }
    
    func writeToFile(string: String, fileName: String) -> URL? {
        guard let directory = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true) as NSURL else {
            return .none
        }
        do {
            let path = directory.appendingPathComponent("\(fileName)")!
            try string.write(to: path, atomically: true, encoding: String.Encoding.utf8)
            return path
        } catch {
            print(error.localizedDescription)
            return .none
        }
    }

    func writeToFile(data: Data, fileName: String) -> URL? {
        guard let documentDirectory = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false) as NSURL,
            let testDirectory = documentDirectory.appendingPathComponent(testFolderName) else {
                return .none
        }
        do {
            let path = testDirectory.appendingPathComponent("\(fileName)")
            try data.write(to: path)
            return path
        } catch {
            XCTFail(error.localizedDescription)
            return .none
        }
    }
    
    func testTextAlign01() {
        validateJSON("text-align-01-b-manual")
    }
    
    func testPathsData07() {
        validateJSON("paths-data-07-t-manual")
    }
    
    func testColorProp01() {
        validateJSON("color-prop-01-b-manual")
    }
    
    func testColorProp05() {
        validateJSON("color-prop-05-t-manual")
    }
    
    func testShapesEllipse01() {
        validateJSON("shapes-ellipse-01-t-manual")
    }
    
    func testPathsData15() {
        validateJSON("paths-data-15-t-manual")
    }
    
    func testPathsData12() {
        validateJSON("paths-data-12-t-manual")
    }
    
    func testCoordsTrans01() {
        validateJSON("coords-trans-01-b-manual")
    }
    
    func testCoordsTrans02() {
        validateJSON("coords-trans-02-t-manual")
    }
    
    func testCoordsTrans03() {
        validateJSON("coords-trans-03-t-manual")
    }
    
    func testCoordsTrans04() {
        validateJSON("coords-trans-04-t-manual")
    }
    
    func testCoordsTrans05() {
        validateJSON("coords-trans-05-t-manual")
    }
    
    func testCoordsTrans06() {
        validateJSON("coords-trans-06-t-manual")
    }
    
    func testCoordsTrans07() {
        validateJSON("coords-trans-07-t-manual")
    }
    
    func testCoordsTrans08() {
        validateJSON("coords-trans-08-t-manual")
    }
    
    func testCoordsTrans09() {
        validateJSON("coords-trans-09-t-manual")
    }
    
    func testCoordsTrans10() {
        validateJSON("coords-trans-10-f-manual")
    }
    
    func testCoordsTrans11() {
        validateJSON("coords-trans-11-f-manual")
    }
    
    func testCoordsTrans12() {
        validateJSON("coords-trans-12-f-manual")
    }
    
    func testCoordsTrans13() {
        validateJSON("coords-trans-13-f-manual")
    }
    
    func testCoordsTrans14() {
        validateJSON("coords-trans-14-f-manual")
    }
    
    func testCoordsCoord01() {
        validateJSON("coords-coord-01-t-manual")
    }
    
    func testPaintingControl06() {
        validateJSON("painting-control-06-f-manual")
    }
    
    func testShapesLine02() {
        validateJSON("shapes-line-02-f-manual")
    }
    
    func testPathsData13() {
        validateJSON("paths-data-13-t-manual")
    }
    
    func testPaintingStroke02() {
        validateJSON("painting-stroke-02-t-manual")
    }
    
    func testPaintingStroke07() {
        validateJSON("painting-stroke-07-t-manual")
    }
    
    func testPathsData18() {
        validateJSON("paths-data-18-f-manual")
    }

    func testPathsData01() {
        validateJSON("paths-data-01-t-manual")
    }
    
    func testPathsData06() {
        validateJSON("paths-data-06-t-manual")
    }
    
    func testPaintingStroke01() {
        validateJSON("painting-stroke-01-t-manual")
    }
    
    func testShapesIntro01() {
        validateJSON("shapes-intro-01-t-manual")
    }
    
    func testCoordsTransformattr05() {
        validateJSON("coords-transformattr-05-f-manual")
    }
    
    func testCoordsTransformattr02() {
        validateJSON("coords-transformattr-02-f-manual")
    }
    
    func testPaintingFill03() {
        validateJSON("painting-fill-03-t-manual")
    }
    
    func testShapesRect02() {
        validateJSON("shapes-rect-02-t-manual")
    }
    
    func testShapesRect03() {
        validateJSON("shapes-rect-03-t-manual")
    }
    
    func testShapesRect04() {
        validateJSON("shapes-rect-04-f-manual")
    }
    
    func testShapesRect05() {
        validateJSON("shapes-rect-05-f-manual")
    }
    
    func testShapesRect06() {
        validateJSON("shapes-rect-06-f-manual")
    }
    
    func testShapesRect07() {
        validateJSON("shapes-rect-07-f-manual")
    }
    
    func testPaintingFill04() {
        validateJSON("painting-fill-04-t-manual")
    }
    
    func testShapesPolyline01() {
        validateJSON("shapes-polyline-01-t-manual")
    }
    
    func testShapesPolyline02() {
        validateJSON("shapes-polyline-02-t-manual")
    }
    
    func testShapesPolygon02() {
        validateJSON("shapes-polygon-02-t-manual")
    }
    
    func testPaintingFill05() {
        validateJSON("painting-fill-05-b-manual")
    }
    
    func testStructFrag01() {
        validateJSON("struct-frag-01-t-manual")
    }
    
    func testShapesLine01() {
        validateJSON("shapes-line-01-t-manual")
    }
    
    func testPathsData17() {
        validateJSON("paths-data-17-f-manual")
    }
    
    func testRenderElems02() {
        validateJSON("render-elems-02-t-manual")
    }
    
    func testPaintingFill02() {
        validateJSON("painting-fill-02-t-manual")
    }
    
    func testCoordsTransformattr03() {
        validateJSON("coords-transformattr-03-f-manual")
    }
    
    func testCoordsTransformattr04() {
        validateJSON("coords-transformattr-04-f-manual")
    }
    
    func testRenderElems03() {
        validateJSON("render-elems-03-t-manual")
    }
    
    func testTextFonts02() {
        validateJSON("text-fonts-02-t-manual")
    }
    
    func testShapesPolygon01() {
        validateJSON("shapes-polygon-01-t-manual")
    }
    
    func testPaintingStroke08() {
        validateJSON("painting-stroke-08-t-manual")
    }
    
    func testCoordsTransformattr01() {
        validateJSON("coords-transformattr-01-f-manual")
    }
    
    func testShapesCircle01() {
        validateJSON("shapes-circle-01-t-manual")
    }
    
    func testShapesCircle02() {
        validateJSON("shapes-circle-02-t-manual")
    }
    
    func testRenderElems01() {
        validateJSON("render-elems-01-t-manual")
    }
    
    func testPserversGradStops01() {
        validateJSON("pservers-grad-stops-01-f-manual")
    }
    
    func testStructFrag02() {
        validateJSON("struct-frag-02-t-manual")
    }
    
    func testPaintingStroke03() {
        validateJSON("painting-stroke-03-t-manual")
    }
    
    func testPaintingStroke09() {
        validateJSON("painting-stroke-09-t-manual")
    }
    
    func testPaintingFill01() {
        validateJSON("painting-fill-01-t-manual")
    }
    
    func testTextFonts01() {
        validateJSON("text-fonts-01-t-manual")
    }
    
    func testStructFrag04() {
        validateJSON("struct-frag-04-t-manual")
    }
    
    func testStructFrag03() {
        validateJSON("struct-frag-03-t-manual")
    }
    
    func testStructUse01() {
        validateJSON("struct-use-01-t-manual")
    }
    
    func testStructUse03() {
        validateJSON("struct-use-03-t-manual")
    }
    
    func testStructUse12() {
        validateJSON("struct-use-12-f-manual")
    }
    
    func testColorProp03() {
        validateJSON("color-prop-03-t-manual")
    }
    
    func testColorProp04() {
        #if os(iOS)
        validateJSON("color-prop-04-t-manual")
        #elseif os(OSX)
        validateJSON("color-prop-04-t-manual-osx")
        #endif
    }
    
    func testTypesBasic01() {
        validateJSON("types-basic-01-f-manual")
    }
    
    func testShapesEllipse02() {
        validateJSON("shapes-ellipse-02-t-manual")
    }
    
    func testPaintingControl02() {
        validateJSON("painting-control-02-f-manual")
    }
    
    func testCoordsCoord02() {
        validateJSON("coords-coord-02-t-manual")
    }
    
    func testPathsData02() {
        validateJSON("paths-data-02-t-manual")
    }
    
    func testPathsData19() {
        validateJSON("paths-data-19-f-manual")
    }
    
    func testPathsData20() {
        validateJSON("paths-data-20-f-manual")
    }
    
    func testStructGroup01() {
        validateJSON("struct-group-01-t-manual")
    }
    
    func testPaintingStroke05() {
        validateJSON("painting-stroke-05-t-manual")
    }
    
    func testMetadataExample01() {
        validateJSON("metadata-example-01-t-manual")
    }
    
    func testStructDefs01() {
        validateJSON("struct-defs-01-t-manual")
    }
    
    func testPaintingControl03() {
        validateJSON("painting-control-03-f-manual")
    }
    
    func testPaintingControl01() {
        validateJSON("painting-control-01-f-manual")
    }
    
    func testPathsData14() {
        validateJSON("paths-data-14-t-manual")
    }
    
    func testPaintingStroke06() {
        validateJSON("painting-stroke-06-t-manual")
    }
    
    func testShapesEllipse03() {
        validateJSON("shapes-ellipse-03-f-manual")
    }
    
    func testStructFrag06() {
        validateJSON("struct-frag-06-t-manual")
    }
    
    func testShapesPolygon03() {
        validateJSON("shapes-polygon-03-t-manual")
    }
    
    func testPathsData03() {
        validateJSON("paths-data-03-f-manual")
    }
    
    func testPathsData08() {
        validateJSON("paths-data-08-t-manual")
    }
    
    func testPathsData09() {
        validateJSON("paths-data-09-t-manual")
    }
    
    func testPathsData16() {
        validateJSON("paths-data-16-t-manual")
    }
    
    func testPathsData04() {
        validateJSON("paths-data-04-t-manual")
    }
    
    func testPaintingStroke04() {
        validateJSON("painting-stroke-04-t-manual")
    }
    
    func testPathsData05() {
        validateJSON("paths-data-05-t-manual")
    }
    
    func testPathsData10() {
        validateJSON("paths-data-10-t-manual")
    }

    func testShapesGrammar01() {
        validateJSON("shapes-grammar-01-f-manual")
    }
    
    func testPserversGrad01() {
        validateJSON("pservers-grad-01-b-manual")
    }
    
    func testPserversGrad02() {
        validateJSON("pservers-grad-02-b-manual")
    }
    
    func testPserversGrad03() {
        validateJSON("pservers-grad-03-b-manual")
    }
    
    func testPserversGrad07() {
        validateJSON("pservers-grad-07-b-manual")
    }
    
    func testPserversGrad09() {
        validateJSON("pservers-grad-09-b-manual")
    }
    
    func testPserversGrad12() {
        validateJSON("pservers-grad-12-b-manual")
    }
    
    func testPserversGrad13() {
        validateJSON("pservers-grad-13-b-manual")
    }
    
    func testPserversGrad15() {
        validateJSON("pservers-grad-15-b-manual")
    }
    
    func testPserversGrad22() {
        validateJSON("pservers-grad-22-b-manual")
    }
    
    func testPserversGrad23() {
        validateJSON("pservers-grad-23-f-manual")
    }
    
    func testPserversGrad24() {
        validateJSON("pservers-grad-24-f-manual")
    }
    
    func testMaskingIntro01() {
        validateJSON("masking-intro-01-f-manual")
    }
    
    func testMaskingFilter01() {
        validateJSON("masking-filter-01-f-manual")
    }
    
    func testMaskingPath02() {
        validateJSON("masking-path-02-b-manual")
    }
    
    func testMaskingPath13() {
        validateJSON("masking-path-13-f-manual")
    }
    
    func testMaskingMask02() {
        validateJSON("masking-mask-02-f-manual")
    }
}
