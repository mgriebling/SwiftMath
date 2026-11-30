import XCTest
@testable import SwiftMath

/// \cancel, \bcancel, \xcancel, \enclose and \bbox
final class EncloseTests: XCTestCase {

    private var font: MTFont!

    override func setUp() {
        super.setUp()
        font = MTFontManager.fontManager.latinModernFont(withSize: 20)
    }

    private func build(_ latex: String) throws -> MTMathList {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        XCTAssertNil(error, latex)
        return try XCTUnwrap(list, latex)
    }

    private func line(_ latex: String, style: MTLineStyle = .text) throws -> MTMathListDisplay {
        try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: style), latex)
    }

    private func box(_ latex: String) throws -> MTBoxDisplay {
        try XCTUnwrap(try line(latex).subDisplays.first as? MTBoxDisplay, latex)
    }

    private func roundTrip(_ latex: String) throws -> String {
        MTMathListBuilder.mathListToString(try build(latex))
    }

    /// Draws the display on white and returns the color at a point given in its own coordinates
    private func pixel(of display: MTDisplay, at point: CGPoint) throws -> (red: UInt8, green: UInt8, blue: UInt8) {
        let margin: CGFloat = 4
        let width = Int(ceil(display.width + 2 * margin))
        let height = Int(ceil(display.ascent + display.descent + 2 * margin))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 4 * width,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let origin = CGPoint(x: margin - display.position.x, y: margin + display.descent - display.position.y)
        context.translateBy(x: origin.x, y: origin.y)
        display.draw(context)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // The bitmap's first row is the top of the image
        let x = Int(point.x + origin.x)
        let y = height - 1 - Int(point.y + origin.y)
        let offset = 4 * (y * width + x)
        return (data[offset], data[offset + 1], data[offset + 2])
    }

    // MARK: - Parsing

    func testCancelCommandsParseAndRoundTrip() throws {
        let expected: [String: MTEncloseNotation] = [
            "cancel": .upDiagonalStrike, "bcancel": .downDiagonalStrike, "xcancel": [.upDiagonalStrike, .downDiagonalStrike],
        ]
        for (command, notation) in expected {
            let latex = "\\\(command){x+1}"
            let list = try build(latex)
            let enclose = try XCTUnwrap(list.atoms.first as? MTEnclose, latex)
            XCTAssertEqual(enclose.type, .enclose)
            XCTAssertEqual(enclose.notation, notation, latex)
            XCTAssertEqual(enclose.innerList?.atoms.count, 3)
            XCTAssertEqual(MTMathListBuilder.mathListToString(list), latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(list.finalized), latex)
            let copied: MTMathAtom = enclose.copy()
            XCTAssertEqual((copied as? MTEnclose)?.command.rawValue, command)
            XCTAssertEqual((copied as? MTEnclose)?.notation, notation)
        }
    }

    func testEncloseParsesNotationsAndStyle() throws {
        let enclose = try XCTUnwrap(try build("\\enclose{circle,updiagonalstrike}[mathbackground=\"#ffff00\",2px dashed #ff0000,padding=\"1pt\"]{x}").atoms.first as? MTEnclose)
        XCTAssertEqual(enclose.command, .enclose)
        XCTAssertEqual(enclose.notation, [.circle, .upDiagonalStrike])
        XCTAssertEqual(enclose.backgroundColorString, "#ffff00")
        XCTAssertEqual(enclose.lineWidth, MTDimension(2, .px))
        XCTAssertEqual(enclose.lineStyle, .dashed)
        XCTAssertEqual(enclose.colorString, "#ff0000")
        XCTAssertEqual(enclose.padding, MTDimension(1, .pt))

        let colored = try XCTUnwrap(try build("\\enclose{box}[mathcolor=\"#0000ff\"]{x}").atoms.first as? MTEnclose)
        XCTAssertEqual(colored.colorString, "#0000ff")
        XCTAssertNil(colored.lineWidth)

        // Two sides of a box, and names that are not drawn
        XCTAssertEqual((try build("\\enclose{madruwb}{x}").atoms.first as? MTEnclose)?.notation, [.bottom, .right])
        XCTAssertEqual((try build("\\enclose{actuarial}{x}").atoms.first as? MTEnclose)?.notation, [.top, .right])
        XCTAssertEqual((try build("\\enclose{longdiv box}{x}").atoms.first as? MTEnclose)?.notation, .box)
    }

    func testEncloseRoundTrips() throws {
        for latex in [
            "\\enclose{circle}{x}",
            "\\enclose{box updiagonalstrike}{a+b}",
            "\\enclose{roundedbox}[mathbackground=\"#ffff00\",2px dashed #ff0000]{x}",
            "\\enclose{top bottom left right}[mathcolor=\"#0000ff\",padding=\"1pt\"]{x}",
            "\\enclose{horizontalstrike verticalstrike downdiagonalstrike}{x}",
        ] {
            XCTAssertEqual(try roundTrip(latex), latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(try build(try roundTrip(latex))), latex)
        }
    }

    func testBBoxParsesOptionsAndRoundTrips() throws {
        let enclose = try XCTUnwrap(try build("\\bbox[5px,border: 2px solid #ff0000,#ffff00]{x}").atoms.first as? MTEnclose)
        XCTAssertEqual(enclose.command, .bbox)
        XCTAssertEqual(enclose.notation, .box)
        XCTAssertEqual(enclose.padding, MTDimension(5, .px))
        XCTAssertEqual(enclose.lineWidth, MTDimension(2, .px))
        XCTAssertEqual(enclose.colorString, "#ff0000")
        XCTAssertEqual(enclose.backgroundColorString, "#ffff00")

        let background = try XCTUnwrap(try build("\\bbox[#ffff00]{x}").atoms.first as? MTEnclose)
        XCTAssertEqual(background.notation, [], "no border unless one is given")
        XCTAssertEqual(background.backgroundColorString, "#ffff00")
        XCTAssertNil(background.padding)

        for latex in ["\\bbox{x}", "\\bbox[#ffff00]{x}", "\\bbox[5px,border: 2px solid #ff0000,#ffff00]{x}", "\\bbox[0.5em]{x}",
                      "\\bbox[border: 1px dotted #00ff00]{x}"] {
            XCTAssertEqual(try roundTrip(latex), latex)
        }
        // As MathLive writes it, with named colors, which are kept though they are not drawn
        XCTAssertEqual(try roundTrip("\\bbox[2pt,border: 1px solid red,yellow]{x}"), "\\bbox[2pt,border: 1px solid red,yellow]{x}")
        XCTAssertEqual(try roundTrip("\\bbox[border:2px solid #ff0000]{x}"), "\\bbox[border: 2px solid #ff0000]{x}")
    }

    func testRoundTripKeepsTheLineWidthAndSmallDimensions() throws {
        // A style without a width does not get one
        XCTAssertEqual(try roundTrip("\\enclose{box}[dashed]{x}"), "\\enclose{box}[dashed currentColor]{x}")
        XCTAssertNil((try build(try roundTrip("\\enclose{box}[dashed]{x}")).atoms.first as? MTEnclose)?.lineWidth)
        // Written as plain decimals, which read back
        XCTAssertEqual(MTDimension(0.0000123, .em).string, "0.0000123em")
        XCTAssertEqual(MTDimension(-0.0, .pt).string, "0pt")
        XCTAssertEqual(MTDimension(1234567.5, .px).string, "1234567.5px")
        XCTAssertEqual(try roundTrip("\\bbox[0.0000123em]{x}"), "\\bbox[0.0000123em]{x}")
        XCTAssertEqual((try build(try roundTrip("\\bbox[0.0000123em]{x}")).atoms.first as? MTEnclose)?.padding, MTDimension(0.0000123, .em))
    }

    func testBBoxNamedOptions() throws {
        let enclose = try XCTUnwrap(try build("\\bbox[padding: 3px, border:1px solid #ff0000]{x}").atoms.first as? MTEnclose)
        XCTAssertEqual(enclose.padding, MTDimension(3, .px))
        XCTAssertEqual(enclose.notation, .box)
        XCTAssertEqual(try roundTrip("\\bbox[padding:3px]{x}"), "\\bbox[3px]{x}")
    }

    func testScriptsAfterAnEnclosureBelongToIt() throws {
        let list = try build("\\cancel{x}^2")
        XCTAssertEqual(list.atoms.count, 1)
        XCTAssertEqual(list.atoms.first?.superScript?.atoms.first?.nucleus, "2")
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "\\cancel{x}^{2}")
        XCTAssertEqual(try build("\\bbox{x}_1").atoms.count, 1)
        XCTAssertGreaterThan(try line("\\cancel{x}^2").width, try line("\\cancel{x}").width)
    }

    func testZeroLineWidthDrawsNoLine() throws {
        let display = try line("\\enclose{box}[0px dashed #ff0000]{\\quad}")
        let box = try XCTUnwrap(display.subDisplays.first as? MTBoxDisplay)
        XCTAssertEqual(box.ruleThickness, 0)
        let corner = try pixel(of: display, at: CGPoint(x: box.position.x, y: box.position.y - box.descent))
        XCTAssertEqual(corner.red, 255)
        XCTAssertEqual(corner.green, 255)
    }

    func testMalformedArgumentsAreErrors() {
        for latex in ["\\enclose x", "\\enclose{box", "\\bbox[5px{x}", "\\bbox[style:color:red]{x}", "\\bbox[padding:red]{x}",
                      "\\enclose{box}[padding=\"red\"]{x}", "\\cancel", "x\\bcancel ", "{\\xcancel}", "\\enclose{box}", "\\bbox[2px]"] {
            var error: NSError?
            XCTAssertNil(MTMathListBuilder.build(fromString: latex, error: &error), latex)
            XCTAssertNotNil(error, latex)
        }
    }

    func testDimensions() {
        XCTAssertEqual(MTDimension(string: "-0.5em"), MTDimension(-0.5, .em))
        XCTAssertEqual(MTDimension(string: ".1 em"), MTDimension(0.1, .em))
        XCTAssertEqual(MTDimension(string: "3"), MTDimension(3, .pt), "a number alone is in points, as in TeX")
        XCTAssertEqual(MTDimension(string: "2PX"), MTDimension(2, .px))
        XCTAssertNil(MTDimension(string: "red"))
        XCTAssertNil(MTDimension(string: "2zz"))
        XCTAssertNil(MTDimension(string: "#ff0000"))
        XCTAssertEqual(MTDimension(0.5, .em).string, "0.5em")
        XCTAssertEqual(MTDimension(3, .pt).string, "3pt")

        // A point is a tenth of an em, as in a 10pt font
        XCTAssertEqual(MTDimension(1, .em).length(fontSize: 20, xHeight: 9), 20, accuracy: 0.001)
        XCTAssertEqual(MTDimension(1, .ex).length(fontSize: 20, xHeight: 9), 9, accuracy: 0.001)
        XCTAssertEqual(MTDimension(18, .mu).length(fontSize: 20, xHeight: 9), 20, accuracy: 0.001)
        XCTAssertEqual(MTDimension(10, .pt).length(fontSize: 20, xHeight: 9), 20, accuracy: 0.001)
        XCTAssertEqual(MTDimension(4, .px).length(fontSize: 20, xHeight: 9), 6, accuracy: 0.001)
        XCTAssertEqual(MTDimension(1, .in).length(fontSize: 10, xHeight: 4), 72.27, accuracy: 0.001)
    }

    // MARK: - Typesetting

    func testCancelAddsNoSpace() throws {
        let plain = try line("x+1")
        for command in ["cancel", "bcancel", "xcancel"] {
            let box = try box("\\\(command){x+1}")
            let inner = try XCTUnwrap(box.inner)
            XCTAssertEqual(box.padding, 0, command)
            XCTAssertEqual(box.width, inner.width, accuracy: 0.01, command)
            XCTAssertEqual(box.ascent, inner.ascent, accuracy: 0.01, command)
            XCTAssertEqual(box.descent, inner.descent, accuracy: 0.01, command)
            XCTAssertEqual(box.width, plain.width, accuracy: 0.01, "set in the current style, \(command)")
            XCTAssertEqual(box.ruleThickness, font.mathTable!.fractionRuleThickness, accuracy: 0.01)
        }
    }

    func testCancelDrawsItsDiagonal() throws {
        // Large enough for the line to cover whole pixels
        font = MTFontManager.fontManager.latinModernFont(withSize: 60)
        let display = try line("\\cancel{\\square}")
        let box = try XCTUnwrap(display.subDisplays.first as? MTBoxDisplay)
        XCTAssertGreaterThan(box.ascent + box.descent, 0)
        // Inside the square the only ink is the line, from the bottom left to the top right
        let quarter = CGPoint(x: box.position.x + box.width / 4, y: box.position.y - box.descent + (box.ascent + box.descent) / 4)
        let otherQuarter = CGPoint(x: box.position.x + box.width / 4, y: box.position.y - box.descent + 3 * (box.ascent + box.descent) / 4)
        XCTAssertLessThan(try pixel(of: display, at: quarter).red, 128, "on the line")
        XCTAssertGreaterThan(try pixel(of: display, at: otherQuarter).red, 200, "off the line")

        let back = try line("\\bcancel{\\square}")
        XCTAssertGreaterThan(try pixel(of: back, at: quarter).red, 200)
        XCTAssertLessThan(try pixel(of: back, at: otherQuarter).red, 128)
    }

    func testEncloseBoxIsPaddedLikeBoxed() throws {
        let box = try box("\\enclose{box}{x+1}")
        let inner = try XCTUnwrap(box.inner)
        let margin = 0.3 * font.fontSize + font.mathTable!.fractionRuleThickness
        XCTAssertEqual(box.width, inner.width + 2 * margin, accuracy: 0.01)
        XCTAssertEqual(box.ascent, inner.ascent + margin, accuracy: 0.01)
        XCTAssertEqual(box.descent, inner.descent + margin, accuracy: 0.01)
        XCTAssertEqual(inner.position.x, box.position.x + margin, accuracy: 0.01)

        // A strike alone is padded but takes no room for a frame
        let strike = try self.box("\\enclose{horizontalstrike}{x+1}")
        XCTAssertEqual(strike.width, try XCTUnwrap(strike.inner).width + 0.6 * font.fontSize, accuracy: 0.01)
    }

    func testCircleIsAnEllipseAroundThePaddedList() throws {
        let circle = try box("\\enclose{circle}{x+1}")
        let square = try box("\\enclose{box}{x+1}")
        XCTAssertGreaterThan(circle.width, square.width)
        XCTAssertGreaterThan(circle.ascent, square.ascent)
        // The corners of the padded list are on the ellipse inside the frame
        let inner = try XCTUnwrap(circle.inner)
        let halfWidth = inner.width / 2 + circle.padding
        let halfHeight = (inner.ascent + inner.descent) / 2 + circle.padding
        let a = circle.width / 2 - circle.ruleThickness
        let b = (circle.ascent + circle.descent) / 2 - circle.ruleThickness
        XCTAssertEqual(pow(halfWidth / a, 2) + pow(halfHeight / b, 2), 1, accuracy: 0.01)
    }

    func testBBoxPaddingBorderAndBackground() throws {
        let fontSize = font.fontSize
        let plain = try box("\\bbox{x}")
        XCTAssertEqual(plain.notation, [])
        XCTAssertEqual(plain.width, try XCTUnwrap(plain.inner).width + 0.6 * fontSize, accuracy: 0.01, "0.3em by default, as MathLive")

        // 5px is 3.75pt, 0.375em
        let bordered = try box("\\bbox[5px,border: 2pt solid #ff0000,#ffff00]{x}")
        XCTAssertEqual(bordered.padding, 0.375 * fontSize, accuracy: 0.01)
        XCTAssertEqual(bordered.ruleThickness, 0.2 * fontSize, accuracy: 0.01)
        XCTAssertEqual(bordered.width, try XCTUnwrap(bordered.inner).width + 2 * (0.375 + 0.2) * fontSize, accuracy: 0.01)

        let ex = try box("\\bbox[1ex]{x}")
        XCTAssertEqual(ex.padding, font.mathTable!.accentBaseHeight, accuracy: 0.01)
        let mu = try box("\\bbox[9mu]{x}")
        XCTAssertEqual(mu.padding, 0.5 * fontSize, accuracy: 0.01)

        // The border in red, the background in yellow
        let display = try line("\\bbox[5px,border: 2pt solid #ff0000,#ffff00]{x}")
        let box = try XCTUnwrap(display.subDisplays.first as? MTBoxDisplay)
        let border = try pixel(of: display, at: CGPoint(x: box.position.x + 1, y: box.position.y))
        XCTAssertEqual(border.red, 255)
        XCTAssertLessThan(border.green, 30)
        let background = try pixel(of: display, at: CGPoint(x: box.position.x + box.ruleThickness + 2, y: box.position.y))
        XCTAssertEqual(background.red, 255)
        XCTAssertEqual(background.green, 255)
        XCTAssertLessThan(background.blue, 30)
    }

    func testEncloseInAScriptIsMeasuredInTheScriptFont() throws {
        let display = try line("x^{\\bbox[1em]{y}}")
        let boxes = display.subDisplays.flatMap { ($0 as? MTMathListDisplay)?.subDisplays ?? [$0] }.compactMap { $0 as? MTBoxDisplay }
        let scriptSize = font.fontSize * font.mathTable!.scriptScaleDown
        XCTAssertEqual(try XCTUnwrap(boxes.first).padding, scriptSize, accuracy: 0.01)
    }

    func testEncloseTakesPartInSpacingAsAnOrdinaryAtom() throws {
        let parts = try line("1+\\cancel{2}").subDisplays.sorted { $0.position.x < $1.position.x }
        XCTAssertEqual(parts.count, 3)
        let gap = parts[2].position.x - (parts[1].position.x + parts[1].width)
        XCTAssertEqual(gap, 4 * font.mathTable!.muUnit, accuracy: 0.01)
    }

    func testEncloseIsInTheCurrentStyle() throws {
        // Unlike \boxed, which sets its list in display style
        let latex = "\\sum_{k=1}^n k"
        XCTAssertEqual(try box("\\cancel{\(latex)}").width, try line(latex).width, accuracy: 0.01)
        let fraction = "\\frac{1}{2}"
        XCTAssertEqual(try box("\\cancel{\(fraction)}").ascent, try line(fraction).ascent, accuracy: 0.01)
        XCTAssertLessThan(try box("\\cancel{\(fraction)}").ascent, try line(fraction, style: .display).ascent)
    }

    func testEnclosuresRenderToAnImage() throws {
        for latex in ["\\cancel{x}", "\\bcancel{x}", "\\xcancel{x^2}", "\\enclose{circle}{x}", "\\enclose{roundedbox}[mathbackground=\"#eeeeee\"]{x}",
                      "\\enclose{box}[2px dotted #ff0000]{\\frac{1}{2}}", "\\bbox[border: 1px dashed #0000ff]{a+b}", "\\frac{\\cancel{2}x}{\\cancel{2}}"] {
            let (error, image) = MTMathImage(latex: latex, fontSize: 20, textColor: .black, labelMode: .display).asImage()
            XCTAssertNil(error, latex)
            XCTAssertNotNil(image, latex)
        }
    }
}
