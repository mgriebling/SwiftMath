import XCTest
@testable import SwiftMath

/// \mathord, \mathop, \mathbin, \mathrel, \mathopen, \mathclose, \mathpunct and \mathinner
/// (they used to fail with "Invalid command")
final class AtomClassCommandTests: XCTestCase {

    private var font: MTFont!
    private var mu: CGFloat { font.mathTable!.muUnit }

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

    func testOneSymbolTakesTheClass() throws {
        let cases: [(String, MTMathAtomType, String)] = [
            ("\\mathord{+}", .ordinary, "+"),
            ("\\mathbin{|}", .binaryOperator, "|"),
            ("\\mathbin\\star", .binaryOperator, "\u{22C6}"),
            ("\\mathrel{\\star}", .relation, "\u{22C6}"),
            ("\\mathrel{=}", .relation, "="),
            ("\\mathopen{]}", .open, "]"),
            ("\\mathclose{[}", .close, "["),
            ("\\mathpunct{!}", .punctuation, "!"),
        ]
        for (latex, type, nucleus) in cases {
            let atoms = try build(latex).atoms
            XCTAssertEqual(atoms.count, 1, latex)
            XCTAssertEqual(atoms.first?.type, type, latex)
            XCTAssertEqual(atoms.first?.nucleus, nucleus, latex)
        }
    }

    func testLongerArgumentIsAGroupOfTheClass() throws {
        let cases: [(String, MTMathAtomType, Int)] = [
            ("\\mathrel{:=}", .relation, 2),
            ("\\mathbin{\\text{and}}", .binaryOperator, 3),
            ("\\mathord{x}", .ordinary, 1),
            ("\\mathrel{\\mathbf{=}}", .relation, 1),
            ("\\mathinner{\\langle x \\rangle}", .inner, 3),
            ("\\mathinner{x}", .inner, 1),
            ("\\mathop{\\frac{1}{2}}", .largeOperator, 1),
        ]
        for (latex, atomClass, count) in cases {
            let group = try XCTUnwrap(try build(latex).atoms.first as? MTInner, latex)
            XCTAssertNil(group.leftBoundary, latex)
            XCTAssertNil(group.rightBoundary, latex)
            XCTAssertEqual(group.atomClass, atomClass, latex)
            XCTAssertEqual(group.innerList?.atoms.count, count, latex)
            let copied: MTMathAtom = group.copy()
            XCTAssertEqual((copied as? MTInner)?.atomClass, atomClass, latex)
        }
    }

    func testMathopMakesAnOperatorWithLimits() throws {
        let op = try XCTUnwrap(try build("\\mathop{\\mathrm{argmax}}_x f").atoms.first as? MTLargeOperator)
        XCTAssertEqual(op.nucleus, "argmax")
        XCTAssertTrue(op.limits)
        XCTAssertNotNil(op.subScript)
        let spaced = try XCTUnwrap(try build("\\mathop{\\mathrm{arg\\,max}}_x").atoms.first as? MTLargeOperator)
        XCTAssertEqual(spaced.nucleus, "argmax")
        XCTAssertTrue(spaced.limits)
        // A name in another style stays a group, which keeps the style
        let bold = try XCTUnwrap(try build("\\mathop{\\mathbf{X}}").atoms.first as? MTInner)
        XCTAssertEqual(bold.atomClass, .largeOperator)
        XCTAssertEqual(bold.innerList?.atoms.first?.fontStyle, .bold)
        XCTAssertEqual(try build("\\mathop{\\sum}").atoms.first?.nucleus, "\u{2211}")
        XCTAssertEqual(try build("\\mathop{\\sum}").atoms.first?.type, .largeOperator)
    }

    func testRoundTrip() throws {
        let cases: [(String, String)] = [
            ("\\mathbin{|}", "\\mathbin{\\vert}"),
            ("a\\mathrel{\\star}b", "a\\mathrel{\\star}b"),
            ("\\mathclose{[}", "\\mathclose{[}"),
            ("\\mathrel{:=}", "\\mathrel{:=}"),
            ("\\mathinner{x}", "\\mathinner{x}"),
            ("\\mathop{\\mathrm{argmax}}_x", "\\operatorname*{argmax}_{x}"),
            ("\\mathrel{=}", "="),
            ("\\mathord{-}", "\\mathord{-}"),
            ("\\mathpunct{:}", "\\mathpunct{:}"),
            ("\\mathord{:}", "\\mathord{:}"),
            ("\\mathopen{|}", "\\lvert "),
            ("\\lvert x\\rvert ", "\\lvert x\\rvert "),
        ]
        for (latex, expected) in cases {
            let list = try build(latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(list), expected, latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(try build(expected)), expected, latex)
        }
    }

    func testGroupIsSpacedAsItsClass() throws {
        // a \mathrel{xy} b: thick spaces on both sides of the group, as for a relation
        let parts = try line("a\\mathrel{xy}b").subDisplays.sorted { $0.position.x < $1.position.x }
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[1].position.x - (parts[0].position.x + parts[0].width), 5 * mu, accuracy: 0.6)
        XCTAssertEqual(parts[2].position.x - (parts[1].position.x + parts[1].width), 5 * mu, accuracy: 0.6)
    }

    func testGroupKeepsNoBoundariesWhenCopied() throws {
        // A copy (and so a finalized list, which the typesetter lays out) must not invent empty
        // boundaries: the group is laid out as its list, not by makeLeftRight, which needs a boundary
        let list = try build("\\mathrel{xy}")
        let copied: MTMathAtom = list.atoms[0].copy()
        for atom in [copied, list.finalized.atoms[0]] {
            let group = try XCTUnwrap(atom as? MTInner)
            XCTAssertNil(group.leftBoundary)
            XCTAssertNil(group.rightBoundary)
            XCTAssertEqual(group.atomClass, .relation)
        }
        XCTAssertEqual(try line("\\mathrel{xy}").width, try line("xy").width, accuracy: 0.01)
        // Boundaries that are there are still copied
        let delimited = try XCTUnwrap(try build("\\left( x \\right]").finalized.atoms.first as? MTInner)
        XCTAssertEqual(delimited.leftBoundary?.nucleus, "(")
        XCTAssertEqual(delimited.rightBoundary?.nucleus, "]")
    }

    func testEveryFormTypesets() throws {
        for latex in ["\\mathbin{}", "\\mathinner{x}^2", "\\mathop{\\frac{1}{2}}_n", "\\mathrel{\\mathbf{=}}", "x\\mathpunct{;}y"] {
            let display = try line(latex)
            XCTAssertGreaterThanOrEqual(display.width, 0, latex)
        }
        XCTAssertGreaterThan(try line("\\mathinner{xy}").width, try line("x").width)
    }

    func testSymbolIsSpacedAsItsClass() throws {
        // \mathord{+} has no space around it, \mathbin{|} a medium space on each side
        let ordinary = try line("a\\mathord{+}b")
        let binary = try line("a\\mathbin{|}b")
        let plain = try line("a|b")
        XCTAssertLessThan(ordinary.width, try line("a+b").width - 7 * mu)
        XCTAssertEqual(binary.width - plain.width, 8 * mu, accuracy: 1)
    }
}
