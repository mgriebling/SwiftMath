import XCTest
@testable import SwiftMath

/// \underrightarrow, \underleftarrow, \underleftrightarrow, \overlinesegment, \underlinesegment,
/// \overgroup and \undergroup
final class UnderArrowSegmentGroupTests: XCTestCase {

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
        try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: .display), latex)
    }

    private func decoration(_ atom: MTMathAtom?) -> MTOverUnderDecoration? {
        (atom as? MTOverLine)?.decoration ?? (atom as? MTUnderLine)?.decoration
    }

    // MARK: - Parsing

    func testCommandsParseAndRoundTrip() throws {
        let cases: [(String, Bool, MTOverUnderDecoration)] = [
            ("\\underrightarrow{AB}", false, .stretchedArrow(.right)),
            ("\\underleftarrow{AB}", false, .stretchedArrow(.left)),
            ("\\underleftrightarrow{AB}", false, .stretchedArrow(.leftRight)),
            ("\\overlinesegment{AB}", true, .segment),
            ("\\underlinesegment{AB}", false, .segment),
            ("\\overgroup{AB}", true, .group),
            ("\\undergroup{AB}", false, .group),
        ]
        for (latex, over, expected) in cases {
            let list = try build(latex)
            let atom = try XCTUnwrap(list.atoms.first, latex)
            XCTAssertEqual(atom.type, over ? .overline : .underline, latex)
            XCTAssertEqual(decoration(atom), expected, latex)
            XCTAssertEqual(((atom as? MTOverLine)?.innerList ?? (atom as? MTUnderLine)?.innerList)?.atoms.count, 2, latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(list), latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(list.finalized), latex)
            XCTAssertEqual(decoration(atom.copy()), expected, latex)
            XCTAssertEqual(decoration(list.finalized.atoms.first), expected, latex)
        }
    }

    func testArrowsWithoutAnUnderCommandAreWrittenAsAStack() throws {
        // Only three arrows have an \under command; another one set through the API keeps its kind
        let under = MTUnderLine()
        under.decoration = .stretchedArrow(.doubleRight)
        under.innerList = try build("AB")
        let list = MTMathList()
        list.add(under)
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "\\underset{\\xRightarrow{}}{AB}")
        XCTAssertNotNil(try build(MTMathListBuilder.mathListToString(list)))
    }

    func testOverArrowIsWrittenAsTheAccent() throws {
        // An MTOverLine with a stretched arrow is not made by the parser; it is written as the accent
        let over = MTOverLine()
        over.decoration = .stretchedArrow(.left)
        over.innerList = try build("AB")
        let list = MTMathList()
        list.add(over)
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "\\overleftarrow{AB}")
        XCTAssertTrue(try build("\\overleftarrow{AB}").atoms.first is MTAccent)
    }

    func testScriptsRoundTrip() throws {
        for latex in ["\\underrightarrow{AB}_{n}", "\\overgroup{AB}^{2}", "\\underlinesegment{PQ}_{1}"] {
            XCTAssertEqual(MTMathListBuilder.mathListToString(try build(latex)), latex)
        }
    }

    func testUnderlineIsUnchanged() throws {
        XCTAssertEqual(decoration(try build("\\underline{a}").atoms.first), .line)
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\underline{a}")), "\\underline{a}")
    }

    // MARK: - Arrows

    func testUnderArrowIsAsWideAsItsArgumentAndBelowIt() throws {
        for latex in ["\\underrightarrow{ABCDEF}", "\\underleftarrow{ABCDEF}", "\\underleftrightarrow{A+B+C+D+E+F+G+H}"] {
            let arrow = try XCTUnwrap(try line(latex).subDisplays.first as? MTStretchedGlyphDisplay, latex)
            let inner = try XCTUnwrap(arrow.inner, latex)
            XCTAssertNotEqual(arrow.glyph, 0, latex)
            XCTAssertEqual(arrow.width, inner.width, accuracy: 0.01, latex)
            XCTAssertLessThan(arrow.glyphShiftUp, -inner.descent, "the arrow is below the content: \(latex)")
            XCTAssertGreaterThan(arrow.descent, inner.descent, latex)
            XCTAssertEqual(arrow.ascent, inner.ascent, accuracy: 0.01, latex)
        }
    }

    func testUnderArrowUnderAShortArgumentKeepsItsShape() throws {
        // At least 0.888em, so that the arrowhead is not squeezed; the argument is centered over it
        let arrow = try XCTUnwrap(try line("\\underrightarrow{x}").subDisplays.first as? MTStretchedGlyphDisplay)
        let inner = try XCTUnwrap(arrow.inner)
        XCTAssertEqual(arrow.width, 0.888 * font.fontSize, accuracy: 0.01)
        XCTAssertEqual(inner.position.x + inner.width / 2, arrow.position.x + arrow.width / 2, accuracy: 0.01)
    }

    func testUnderArrowSubscriptIsSetBelowTheArrow() throws {
        // MathLive sets the scripts of these commands over and under them (supsubPlacement 'over-under')
        let display = try XCTUnwrap(try line("\\underrightarrow{ABCDEF}_{n}").subDisplays.first as? MTLargeOpLimitsDisplay)
        let arrow = try XCTUnwrap(display.nucleus as? MTStretchedGlyphDisplay)
        let label = try XCTUnwrap(display.lowerLimit)
        XCTAssertEqual(label.position.x + label.width / 2, display.position.x + display.width / 2, accuracy: 0.01)
        XCTAssertLessThan(label.position.y + label.ascent, display.position.y - arrow.descent + 0.01)
    }

    // MARK: - Segments

    func testOverlinesegmentIsAsWideAsItsArgumentAndAboveIt() throws {
        let segment = try XCTUnwrap(try line("\\overlinesegment{AB}").subDisplays.first as? MTLineSegmentDisplay)
        let inner = try XCTUnwrap(segment.inner)
        XCTAssertEqual(segment.width, inner.width, accuracy: 0.01)
        XCTAssertGreaterThan(segment.tickHeight, 0)
        XCTAssertGreaterThan(segment.lineShiftUp - segment.tickHeight / 2, inner.ascent, "the ticks clear the content")
        XCTAssertGreaterThanOrEqual(segment.ascent, segment.lineShiftUp + segment.tickHeight / 2)
        XCTAssertEqual(segment.descent, inner.descent, accuracy: 0.01)
    }

    func testUnderlinesegmentIsAsWideAsItsArgumentAndBelowIt() throws {
        let segment = try XCTUnwrap(try line("\\underlinesegment{AB}").subDisplays.first as? MTLineSegmentDisplay)
        let inner = try XCTUnwrap(segment.inner)
        XCTAssertEqual(segment.width, inner.width, accuracy: 0.01)
        XCTAssertLessThan(segment.lineShiftUp + segment.tickHeight / 2, -inner.descent, "the ticks clear the content")
        XCTAssertGreaterThanOrEqual(segment.descent, -(segment.lineShiftUp - segment.tickHeight / 2))
        XCTAssertEqual(segment.ascent, inner.ascent, accuracy: 0.01)
    }

    // MARK: - Groups

    func testGroupsAreAsWideAsTheirArgumentAtAnyWidth() throws {
        // From narrower than the smallest arc to far wider than the widest one in the font
        for latex in ["\\overgroup{a}", "\\overgroup{AB}", "\\undergroup{a+b+c+d+e+f+g+h+i+j+k+l+m+n}"] {
            let group = try XCTUnwrap(try line(latex).subDisplays.first as? MTStretchedGlyphDisplay, latex)
            XCTAssertNotEqual(group.glyph, 0, latex)
            XCTAssertEqual(group.width, try XCTUnwrap(group.inner).width, accuracy: 0.01, latex)
        }
    }

    func testOvergroupIsAboveAndUndergroupBelow() throws {
        let over = try XCTUnwrap(try line("\\overgroup{AB}").subDisplays.first as? MTStretchedGlyphDisplay)
        let overInner = try XCTUnwrap(over.inner)
        XCTAssertGreaterThan(over.glyphShiftUp, 0)
        XCTAssertGreaterThan(over.ascent, overInner.ascent)
        XCTAssertEqual(over.descent, overInner.descent, accuracy: 0.01)

        let under = try XCTUnwrap(try line("\\undergroup{AB}").subDisplays.first as? MTStretchedGlyphDisplay)
        let underInner = try XCTUnwrap(under.inner)
        XCTAssertLessThan(under.glyphShiftUp, 0)
        XCTAssertGreaterThan(under.descent, underInner.descent)
        XCTAssertEqual(under.ascent, underInner.ascent, accuracy: 0.01)
    }

    // MARK: - Rendering

    func testInAFormulaAndRenderToAnImage() throws {
        let display = try line("x=\\underrightarrow{AB}+\\overgroup{CD}-\\overlinesegment{EF}")
        XCTAssertEqual(display.subDisplays.filter { $0 is MTStretchedGlyphDisplay }.count, 2)
        XCTAssertEqual(display.subDisplays.filter { $0 is MTLineSegmentDisplay }.count, 1)
        for latex in ["\\underleftrightarrow{AB}", "\\underlinesegment{PQ}", "\\undergroup{x+y}", "\\overgroup{AB}^{n}"] {
            let (error, image) = MTMathImage(latex: latex, fontSize: 20, textColor: .black, labelMode: .display).asImage()
            XCTAssertNil(error, latex)
            XCTAssertNotNil(image, latex)
        }
    }
}
