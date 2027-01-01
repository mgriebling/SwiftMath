import XCTest
@testable import SwiftMath

// Regression tests for GitHub issue #98:
// "Superscripts and subscripts on \left…\right, fractions and radicals sit at the height for a letter"
// https://github.com/mgriebling/SwiftMath/issues/98
//
// Root cause: MTDisplayGenerator.renderGroup took the script shifts from the base's own height only when
// the base display was an MTGlyphDisplay. A \left…\right group, a fraction and a radical are other kinds
// of display, so their scripts were placed as for a letter: the n of \left(\frac{x}{y}\right)^n sat about
// halfway up the bracket. TeX (Appendix G, rule 18a) and MTTypesetter.makeScripts use the base's height
// for every base that is not a plain run of text.
final class ScriptsOnTallBasesTests: XCTestCase {

    private func scripts(_ latex: String) throws -> (base: MTDisplay, up: MTMathListDisplay?, down: MTMathListDisplay?) {
        let list = try XCTUnwrap(MTMathListBuilder.build(fromString: latex))
        let font = try XCTUnwrap(MTFontManager.manager.latinModernFont(withSize: 20))
        let line = try XCTUnwrap(MTTypesetter.createLineForMathList(list, font: font, style: .display))
        let lists = line.subDisplays.compactMap { $0 as? MTMathListDisplay }
        return (try XCTUnwrap(line.subDisplays.first), lists.first { $0.type == .superscript }, lists.first { $0.type == .ssubscript })
    }

    func testSuperscriptOnLeftRightSitsNearTheTopOfTheDelimiter() throws {
        let (bracket, up, _) = try scripts(#"\left(\frac{x}{y}\right)^n"#)
        let n = try XCTUnwrap(up)
        // The baseline of the n is in the top part of the bracket (it was near the middle).
        XCTAssertGreaterThan(n.position.y, bracket.ascent * 0.6)
        XCTAssertLessThan(n.position.y, bracket.ascent)
    }

    func testSubscriptOnLeftRightSitsNearTheFootOfTheDelimiter() throws {
        let (bracket, up, down) = try scripts(#"\left[\frac{x^3}{3}\right]_0^1"#)
        XCTAssertGreaterThan(try XCTUnwrap(up).position.y, bracket.ascent * 0.6)
        XCTAssertLessThan(try XCTUnwrap(down).position.y, -bracket.descent * 0.6)
    }

    func testSuperscriptOnFractionAndRadicalUsesTheirHeight() throws {
        for latex in [#"\frac{x}{y}^n"#, #"\sqrt{\frac{x}{y}}^n"#] {
            let (base, up, _) = try scripts(latex)
            XCTAssertGreaterThan(try XCTUnwrap(up).position.y, base.ascent * 0.6, latex)
        }
    }

    func testSuperscriptOnPlainTextIsUnchanged() throws {
        let font = try XCTUnwrap(MTFontManager.manager.latinModernFont(withSize: 20))
        let table = try XCTUnwrap(font.mathTable)
        for latex in [#"x^2"#, #"f(x)^2"#, #"e^{x}"#] {
            let (_, up, _) = try scripts(latex)
            XCTAssertEqual(try XCTUnwrap(up).position.y, table.superscriptShiftUp, accuracy: 0.01, latex)
        }
    }
}
