import XCTest
@testable import SwiftMath

/// \rule, \raisebox, \raise and \lower
final class RuleAndRaiseTests: XCTestCase {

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

    private func line(_ latex: String) throws -> MTMathListDisplay {
        try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: .text), latex)
    }

    private func roundTrip(_ latex: String) throws -> String {
        MTMathListBuilder.mathListToString(try build(latex))
    }

    // MARK: - \rule

    func testRuleParsesAndRoundTrips() throws {
        let list = try build("\\rule[-0.5ex]{2em}{1pt}")
        let rule = try XCTUnwrap(list.atoms.first as? MTRule)
        XCTAssertEqual(rule.type, .rule)
        XCTAssertEqual(rule.raise, MTDimension(-0.5, .ex))
        XCTAssertEqual(rule.width, MTDimension(2, .em))
        XCTAssertEqual(rule.height, MTDimension(1, .pt))
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "\\rule[-0.5ex]{2em}{1pt}")
        XCTAssertEqual(MTMathListBuilder.mathListToString(list.finalized), "\\rule[-0.5ex]{2em}{1pt}")
        let copied: MTMathAtom = rule.copy()
        XCTAssertEqual((copied as? MTRule)?.width, MTDimension(2, .em))

        XCTAssertNil((try build("\\rule{1em}{1em}").atoms.first as? MTRule)?.raise)
        XCTAssertEqual(try roundTrip("\\rule{1em}{0.4pt}"), "\\rule{1em}{0.4pt}")
        // As in TeX, a number alone is in points
        XCTAssertEqual(try roundTrip("\\rule{0}{0}"), "\\rule{0pt}{0pt}")
    }

    func testRuleGeometry() throws {
        let rule = try XCTUnwrap(try line("\\rule{2em}{0.5em}").subDisplays.first as? MTRuleDisplay)
        XCTAssertEqual(rule.width, 40, accuracy: 0.01)
        XCTAssertEqual(rule.ascent, 10, accuracy: 0.01)
        XCTAssertEqual(rule.descent, 0, accuracy: 0.01)

        // 10pt is an em in a 10pt font; raised and lowered
        let raised = try XCTUnwrap(try line("\\rule[5pt]{1em}{10pt}").subDisplays.first as? MTRuleDisplay)
        XCTAssertEqual(raised.ascent, 30, accuracy: 0.01)
        XCTAssertEqual(raised.descent, 0, accuracy: 0.01)
        XCTAssertEqual(raised.raise, 10, accuracy: 0.01)
        let lowered = try XCTUnwrap(try line("\\rule[-1em]{1em}{0.25em}").subDisplays.first as? MTRuleDisplay)
        XCTAssertEqual(lowered.ascent, 0, accuracy: 0.01, "no negative height")
        XCTAssertEqual(lowered.descent, 20, accuracy: 0.01)
    }

    func testRuleIsScaledInScripts() throws {
        // Like the text around it, in the em of the script font
        let display = try line("x^{\\rule{1em}{1em}}")
        let rules = display.subDisplays.flatMap { ($0 as? MTMathListDisplay)?.subDisplays ?? [$0] }.compactMap { $0 as? MTRuleDisplay }
        let scriptSize = font.fontSize * font.mathTable!.scriptScaleDown
        XCTAssertEqual(try XCTUnwrap(rules.first).width, scriptSize, accuracy: 0.01)
    }

    func testRuleIsFilled() throws {
        let display = try line("\\rule{1em}{1em}")
        let rule = try XCTUnwrap(display.subDisplays.first as? MTRuleDisplay)
        let size = 24
        let context = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 4 * size,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 2 - rule.position.x, y: 2 - rule.position.y)
        display.draw(context)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // Opaque in the middle, transparent outside
        XCTAssertEqual(data[4 * (12 * size + 12) + 3], 255)
        XCTAssertEqual(data[4 * (0 * size + 0) + 3], 0)
    }

    // MARK: - \raisebox, \raise, \lower

    func testRaiseCommandsParseAndRoundTrip() throws {
        let raisebox = try XCTUnwrap(try build("\\raisebox{0.5em}{a b}").atoms.first as? MTRaiseBox)
        XCTAssertEqual(raisebox.type, .raiseBox)
        XCTAssertEqual(raisebox.command, .raisebox)
        XCTAssertEqual(raisebox.distance, MTDimension(0.5, .em))
        XCTAssertEqual(raisebox.innerList?.atoms.first?.fontStyle, .roman, "the argument of \\raisebox is text")
        XCTAssertEqual(raisebox.innerList?.atoms.count, 3, "spaces are kept in text")

        // As MathLive writes them
        for latex in ["\\raise{0.1em}{x}", "\\lower{2mu}{x+1}", "\\raise{-0.2em}{\\frac{1}{2}}"] {
            XCTAssertEqual(try roundTrip(latex), latex)
            let copied: MTMathAtom = try XCTUnwrap(try build(latex).atoms.first).copy()
            XCTAssertEqual(MTMathListBuilder.mathListToString(MTMathList(atom: copied)), latex)
        }
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\lower{2mu}{x}").finalized), "\\lower{2mu}{x}")
        XCTAssertEqual((try build("\\lower{2mu}{x}").atoms.first as? MTRaiseBox)?.shiftUp, MTDimension(-2, .mu))
    }

    func testTeXSyntaxWithoutBraces() throws {
        // TeX's \raise<dimen>\hbox{...} and the forms mhchem writes
        let hbox = try XCTUnwrap(try build("\\raise 2pt\\hbox{a}").atoms.first as? MTRaiseBox)
        XCTAssertEqual(hbox.distance, MTDimension(2, .pt))
        XCTAssertEqual(hbox.innerList?.atoms.first?.fontStyle, .roman)
        XCTAssertEqual((try build("\\lower.1em{-}").atoms.first as? MTRaiseBox)?.distance, MTDimension(0.1, .em))
        XCTAssertEqual((try build("\\raise.2em\\mbox{x}").atoms.first as? MTRaiseBox)?.distance, MTDimension(0.2, .em))
        let list = try build("\\raise-1ex{x}y")
        XCTAssertEqual((list.atoms.first as? MTRaiseBox)?.distance, MTDimension(-1, .ex))
        XCTAssertEqual(list.atoms.count, 2)
    }

    func testRaiseboxHeightAndDepth() throws {
        let box = try XCTUnwrap(try build("\\raisebox{1em}[0pt]{x}").atoms.first as? MTRaiseBox)
        XCTAssertEqual(box.height, MTDimension(0, .pt))
        XCTAssertNil(box.depth)
        XCTAssertEqual(box.innerList?.atoms.count, 1, "the brackets are not part of the text")
        XCTAssertEqual(try roundTrip("\\raisebox{1em}[0pt]{x}"), "\\raisebox{1em}[0pt]{\\mathrm{x}}")
        XCTAssertEqual(try roundTrip("\\raisebox{1em}[1pt][2pt]{x}"), "\\raisebox{1em}[1pt][2pt]{\\mathrm{x}}")

        // The box takes the size it is given, and the text is still raised
        let display = try XCTUnwrap(try line("\\raisebox{1em}[0pt][2pt]{x}").subDisplays.first as? MTBoxDisplay)
        XCTAssertEqual(display.ascent, 0, accuracy: 0.01)
        XCTAssertEqual(display.descent, 4, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(display.inner).position.y, display.position.y + 20, accuracy: 0.01)
    }

    func testScriptsAfterARuleOrARaisedBoxBelongToIt() throws {
        let rule = try build("\\rule{1em}{1em}^2")
        XCTAssertEqual(rule.atoms.count, 1)
        XCTAssertEqual(MTMathListBuilder.mathListToString(rule), "\\rule{1em}{1em}^{2}")
        let raised = try build("\\raise{1em}{x}_1")
        XCTAssertEqual(raised.atoms.count, 1)
        XCTAssertEqual(MTMathListBuilder.mathListToString(raised), "\\raise{1em}{x}_{1}")
    }

    func testInvalidDimensionsAreErrors() {
        for latex in ["\\rule{1zz}{1em}", "\\rule{1em}", "\\raise\\hbox{x}", "\\raisebox{red}{x}", "\\rule[x]{1em}{1em}",
                      "\\rule1em2em", "\\raisebox1em{x}", "\\raisebox{1em}[red]{x}", "\\raisebox{1em}[1pt", "\\raisebox{1em}",
                      "\\raise2", "\\lower{1em}", "\\raise 2pt\\hbox", "{\\raise{1em}}"] {
            var error: NSError?
            XCTAssertNil(MTMathListBuilder.build(fromString: latex, error: &error), latex)
            XCTAssertNotNil(error, latex)
        }
    }

    func testRaisedListMovesWithItsBox() throws {
        let plain = try line("x")
        let raised = try XCTUnwrap(try line("\\raise{0.5em}{x}").subDisplays.first as? MTBoxDisplay)
        let inner = try XCTUnwrap(raised.inner)
        XCTAssertEqual(raised.width, plain.width, accuracy: 0.01, "nothing is added around the list")
        XCTAssertEqual(raised.shiftUp, 10, accuracy: 0.01)
        XCTAssertEqual(raised.ascent, inner.ascent + 10, accuracy: 0.01)
        XCTAssertEqual(raised.descent, max(inner.descent - 10, 0), accuracy: 0.01)
        XCTAssertEqual(inner.position.y, raised.position.y + 10, accuracy: 0.01)

        let lowered = try XCTUnwrap(try line("a\\lower{0.5em}{x}").subDisplays.last as? MTBoxDisplay)
        XCTAssertEqual(try XCTUnwrap(lowered.inner).position.y, lowered.position.y - 10, accuracy: 0.01)
        XCTAssertEqual(lowered.descent, try XCTUnwrap(lowered.inner).descent + 10, accuracy: 0.01)
        XCTAssertEqual(lowered.ascent, max(try XCTUnwrap(lowered.inner).ascent - 10, 0), accuracy: 0.01)

        // \raisebox moves the same way; raising by nothing changes nothing
        let raisebox = try XCTUnwrap(try line("\\raisebox{10pt}{x}").subDisplays.first as? MTBoxDisplay)
        XCTAssertEqual(raisebox.shiftUp, 20, accuracy: 0.01)
        let still = try XCTUnwrap(try line("\\raise{0pt}{x}").subDisplays.first as? MTBoxDisplay)
        XCTAssertEqual(still.ascent, plain.ascent, accuracy: 0.01)
        XCTAssertEqual(still.descent, plain.descent, accuracy: 0.01)
    }

    func testRulesAndRaisedBoxesRenderToAnImage() throws {
        for latex in ["a\\rule{1em}{0.4pt}b", "\\rule[-2pt]{0.5em}{1em}", "x\\raisebox{0.5ex}{up}", "C\\lower{0.2em}{x}D",
                      "\\raise{4mu}{\\rule{2mu}{1.5mu}\\,\\rule{2mu}{1.5mu}}"] {
            let (error, image) = MTMathImage(latex: latex, fontSize: 20, textColor: .black, labelMode: .display).asImage()
            XCTAssertNil(error, latex)
            XCTAssertNotNil(image, latex)
        }
    }
}
