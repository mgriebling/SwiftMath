import XCTest
@testable import SwiftMath

/// Commands that MathLive writes into its LaTeX output (they used to fail with "Invalid command")
final class MathLiveCommandsTests: XCTestCase {

    private func build(_ latex: String) throws -> MTMathList {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        XCTAssertNil(error, latex)
        return try XCTUnwrap(list, latex)
    }

    func testBrackets() throws {
        for (latex, type, nucleus) in [("\\lbrack", MTMathAtomType.open, "["), ("\\rbrack", .close, "]")] {
            let atom = try XCTUnwrap(try build(latex).atoms.first, latex)
            XCTAssertEqual(atom.type, type, latex)
            XCTAssertEqual(atom.nucleus, nucleus, latex)
        }
    }

    func testBracketsAsDelimiters() throws {
        let inner = try XCTUnwrap(try build("\\left\\lbrack x \\right\\rbrack").atoms.first as? MTInner)
        XCTAssertEqual(inner.leftBoundary?.nucleus, "[")
        XCTAssertEqual(inner.rightBoundary?.nucleus, "]")
    }

    func testLessAndGreaterThanAsDelimiters() throws {
        let inner = try XCTUnwrap(try build("\\left\\lt x \\right\\gt").atoms.first as? MTInner)
        XCTAssertEqual(inner.leftBoundary?.nucleus, "\u{2329}")
        XCTAssertEqual(inner.rightBoundary?.nucleus, "\u{232A}")
    }

    func testUprightLettersKeepAnExplicitFontStyle() throws {
        let atom = try XCTUnwrap(try build("\\mathbf{\\Alpha}").atoms.first)
        XCTAssertEqual(atom.nucleus, "A")
        XCTAssertEqual(atom.fontStyle, .bold)
    }

    func testLessAndGreaterThan() throws {
        for (latex, nucleus) in [("a\\lt b", "<"), ("a\\gt b", ">")] {
            let atoms = try build(latex).atoms
            XCTAssertEqual(atoms.count, 3, latex)
            XCTAssertEqual(atoms[1].type, .relation, latex)
            XCTAssertEqual(atoms[1].nucleus, nucleus, latex)
        }
    }

    func testCharacterCommandsDoNotChangeHowCharactersSerialize() throws {
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("a\\lt b\\gt c")), "a<b>c")
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\lbrack x\\rbrack")), "[x]")
    }

    func testUprightLetters() throws {
        let cases = [
            ("\\differentialD", "d"),
            ("\\capitalDifferentialD", "D"),
            ("\\exponentialE", "e"),
            ("\\imaginaryI", "i"),
            ("\\imaginaryJ", "j"),
        ]
        for (latex, letter) in cases {
            let atom = try XCTUnwrap(try build(latex).atoms.first, latex)
            XCTAssertEqual(atom.type, .variable, latex)
            XCTAssertEqual(atom.nucleus, letter, latex)
            XCTAssertEqual(atom.fontStyle, .roman, latex)
        }
    }

    func testUprightLettersInAnIntegral() throws {
        let atoms = try build("\\int_0^1 \\exponentialE^x \\differentialD x").atoms
        XCTAssertEqual(atoms.count, 4)
        XCTAssertEqual(atoms[1].nucleus, "e")
        XCTAssertEqual(atoms[1].fontStyle, .roman)
        XCTAssertEqual(atoms[1].superScript?.atoms.first?.nucleus, "x")
        XCTAssertEqual(atoms[2].nucleus, "d")
        XCTAssertEqual(atoms[2].fontStyle, .roman)
        XCTAssertEqual(atoms[3].fontStyle, .defaultStyle)
    }

    func testUprightLettersSerializeAsMathrm() throws {
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\differentialD x")), "\\mathrm{d}x")
    }

    func testArrowAliases() throws {
        let cases = [
            ("\\larr", "\u{2190}"),
            ("\\rarr", "\u{2192}"),
            ("\\lrarr", "\u{2194}"),
            ("\\harr", "\u{2194}"),
            ("\\Larr", "\u{21D0}"),
            ("\\lArr", "\u{21D0}"),
            ("\\Rarr", "\u{21D2}"),
            ("\\rArr", "\u{21D2}"),
            ("\\Lrarr", "\u{21D4}"),
            ("\\lrArr", "\u{21D4}"),
            ("\\Harr", "\u{21D4}"),
            ("\\hArr", "\u{21D4}"),
        ]
        for (latex, nucleus) in cases {
            let atom = try XCTUnwrap(try build(latex).atoms.first, latex)
            XCTAssertEqual(atom.type, .relation, latex)
            XCTAssertEqual(atom.nucleus, nucleus, latex)
        }
    }

    func testRightLeftHarpoons() throws {
        let atoms = try build("A\\rightleftharpoons B").atoms
        XCTAssertEqual(atoms.count, 3)
        XCTAssertEqual(atoms[1].type, .relation)
        XCTAssertEqual(atoms[1].nucleus, "\u{21CC}")
        XCTAssertEqual(MTMathListBuilder.mathListToString(MTMathList(atom: atoms[1])), "\\rightleftharpoons ")
    }

    func testSymbols() throws {
        let cases: [(String, MTMathAtomType, String)] = [
            ("\\leftrightarrows", .relation, "\u{21C6}"),
            ("\\rightarrowtail", .relation, "\u{21A3}"),
            ("\\twoheadrightarrow", .relation, "\u{21A0}"),
            ("\\twoheadrightarrowtail", .relation, "\u{2916}"),
            ("\\roundimplies", .relation, "\u{2970}"),
            ("\\Colon", .relation, "\u{2237}"),
            ("\\coloneq", .relation, "\u{2254}"),
            ("\\doteqdot", .relation, "\u{2251}"),
            ("\\questeq", .relation, "\u{225F}"),
            ("\\nsubset", .relation, "\u{2284}"),
            ("\\nsupset", .relation, "\u{2285}"),
            ("\\bigcirc", .binaryOperator, "\u{25EF}"),
            ("\\doubleprime", .ordinary, "\u{2033}"),
            ("\\complement", .ordinary, "\u{2201}"),
            ("\\surd", .ordinary, "\u{221A}"),
            ("\\slash", .ordinary, "/"),
        ]
        for (latex, type, nucleus) in cases {
            let atom = try XCTUnwrap(try build(latex).atoms.first, latex)
            XCTAssertEqual(atom.type, type, latex)
            XCTAssertEqual(atom.nucleus, nucleus, latex)
        }
    }

    func testAliasesOfExistingSymbols() throws {
        let cases = [
            ("\\owns", "\\ni"),
            ("\\thickapprox", "\\approx"),
            ("\\varpropto", "\\propto"),
            ("\\smallsetminus", "\\setminus"),
            ("\\hslash", "\\hbar"),
            ("\\biconditional", "\\longleftrightarrow"),
            ("\\intop", "\\int"),
            ("\\smallint", "\\int"),
        ]
        for (alias, original) in cases {
            let atom = try XCTUnwrap(try build(alias).atoms.first, alias)
            let expected = try XCTUnwrap(try build(original).atoms.first, original)
            XCTAssertEqual(atom.type, expected.type, alias)
            XCTAssertEqual(atom.nucleus, expected.nucleus, alias)
        }
    }

    func testContourIntegrals() throws {
        let cases = [
            ("\\oiint", "\u{222F}"),
            ("\\oiiint", "\u{2230}"),
            ("\\intclockwise", "\u{2231}"),
            ("\\intctrclockwise", "\u{2A11}"),
            ("\\varointclockwise", "\u{2232}"),
            ("\\ointctrclockwise", "\u{2233}"),
        ]
        for (latex, nucleus) in cases {
            let op = try XCTUnwrap(try build(latex + "_S f").atoms.first as? MTLargeOperator, latex)
            XCTAssertEqual(op.nucleus, nucleus, latex)
            XCTAssertFalse(op.limits, latex)
            XCTAssertNotNil(op.subScript, latex)
        }
    }

    func testEnspace() throws {
        let atoms = try build("a\\enspace b").atoms
        XCTAssertEqual(atoms.count, 3)
        XCTAssertEqual((atoms[1] as? MTMathSpace)?.space, 9)
        XCTAssertEqual(MTMathListBuilder.mathListToString(MTMathList(atom: atoms[1])), "\\enspace ")
    }

    func testCapitalGreekLettersThatLookLatin() throws {
        let cases = [
            ("\\Alpha", "A"), ("\\Beta", "B"), ("\\Epsilon", "E"), ("\\Zeta", "Z"), ("\\Eta", "H"),
            ("\\Iota", "I"), ("\\Kappa", "K"), ("\\Mu", "M"), ("\\Nu", "N"), ("\\Omicron", "O"),
            ("\\Rho", "P"), ("\\Tau", "T"), ("\\Chi", "X"),
        ]
        for (latex, letter) in cases {
            let atom = try XCTUnwrap(try build(latex).atoms.first, latex)
            XCTAssertEqual(atom.nucleus, letter, latex)
            XCTAssertEqual(atom.fontStyle, .roman, latex)
        }
    }

    func testCommandsTypeset() throws {
        let font = try XCTUnwrap(MTFontManager.fontManager.defaultFont)
        for latex in ["\\left\\lbrack \\frac{a}{b} \\right\\rbrack", "\\int \\exponentialE^{\\imaginaryI x}\\differentialD x", "a\\lt b\\lrArr b\\gt a", "\\mathrm{H_2O}\\rightleftharpoons x", "\\oiint_S \\vec{F}\\cdot \\differentialD A", "A\\twoheadrightarrow B\\enspace \\Kappa"] {
            let list = try build(latex)
            let display = try XCTUnwrap(MTTypesetter.createLineForMathList(list, font: font, style: .display), latex)
            XCTAssertGreaterThan(display.width, 0, latex)
        }
    }
}
