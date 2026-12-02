import XCTest
@testable import SwiftMath

/// Commands that MathLive writes (they used to fail with "Invalid command")
final class MiscellaneousCommandsTests: XCTestCase {

    private func build(_ latex: String) throws -> MTMathList {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        XCTAssertNil(error, latex)
        return try XCTUnwrap(list, latex)
    }

    private func buildError(_ latex: String) -> NSError? {
        var error: NSError?
        _ = MTMathListBuilder.build(fromString: latex, error: &error)
        return error
    }

    func testMleftAndMrightAreLeftAndRight() throws {
        for (latex, plain) in [("\\mleft( x \\mright)", "\\left( x \\right)"), ("f\\mleft[\\frac{1}{2}\\mright]", "f\\left[\\frac{1}{2}\\right]"), ("\\mleft. x \\mright|", "\\left. x \\right|")] {
            let inner = try XCTUnwrap(try build(latex).atoms.last as? MTInner, latex)
            XCTAssertNotNil(inner.leftBoundary, latex)
            XCTAssertNotNil(inner.rightBoundary, latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(try build(latex)), MTMathListBuilder.mathListToString(try build(plain)), latex)
        }
        XCTAssertEqual(buildError("\\mleft( x")?.code, MTParseErrors.missingRight.rawValue)
        XCTAssertEqual(buildError("x \\mright)")?.code, MTParseErrors.missingLeft.rawValue)
    }

    func testDisplaylimits() throws {
        for latex in ["\\int\\displaylimits_a^b f", "\\sum\\displaylimits_{i=1}^n i", "\\sum\\nolimits\\displaylimits_i"] {
            let op = try XCTUnwrap(try build(latex).atoms.first as? MTLargeOperator, latex)
            XCTAssertTrue(op.limits, latex)
        }
        XCTAssertEqual(buildError("x\\displaylimits_a")?.code, MTParseErrors.invalidLimits.rawValue)
    }

    func testDisplaylines() throws {
        let table = try XCTUnwrap(try build("\\displaylines{a+b \\\\ c}").atoms.first as? MTMathTable)
        XCTAssertEqual(table.environment, "displaylines")
        XCTAssertEqual(table.numRows, 2)
        XCTAssertEqual(table.numColumns, 1)
        XCTAssertEqual(table.get(alignmentForColumn: 0), .center)
        XCTAssertEqual(table.cells[0][0].atoms.count, 3)

        let latex = MTMathListBuilder.mathListToString(try build("\\displaylines{a+b \\\\ c}"))
        XCTAssertEqual((try build(latex).atoms.first as? MTMathTable)?.numRows, 2, latex)

        let single = try XCTUnwrap(try build("\\displaylines{x}").atoms.first as? MTMathTable)
        XCTAssertEqual(single.numRows, 1)

        // The lines are a table of their own inside an environment
        let aligned = try XCTUnwrap(try build("\\begin{aligned}a &= \\displaylines{b \\\\ c} \\\\ d &= e\\end{aligned}").atoms.first as? MTMathTable)
        XCTAssertEqual(aligned.numRows, 2)

        XCTAssertEqual(buildError("\\displaylines{a & b}")?.code, MTParseErrors.invalidNumColumns.rawValue)
        XCTAssertNotNil(buildError("\\displaylines a"))
        for latex in ["\\displaylines{a \\\\ b", "\\displaylines{a", "\\displaylines{a \\\\ {b}", "\\displaylines{a \\} b"] {
            XCTAssertEqual(buildError(latex)?.code, MTParseErrors.mismatchBraces.rawValue, latex)
        }
        XCTAssertEqual((try build("\\displaylines{\\{a\\} \\\\ b}").atoms.first as? MTMathTable)?.numRows, 2)
        // What follows the closing brace is not one of the lines
        let atoms = try build("\\displaylines{a \\\\ b} + c").atoms
        XCTAssertEqual(atoms.count, 3)
        XCTAssertEqual((atoms.first as? MTMathTable)?.numRows, 2)
    }

    func testCharIsTheTypedCharacter() throws {
        let cases: [(String, String)] = [
            ("\\char\"2254", "\u{2254}"),
            ("\\char\"3B1", "\u{3B1}"),
            ("\\char\"3b1", "\u{3B1}"),
            ("\\char\"2B1A", "\u{2B1A}"),
            ("\\char\"41", "A"),
            ("\\char65", "A"),
            ("\\char'101", "A"),
            ("\\char \"3D", "="),
        ]
        for (latex, typed) in cases {
            let atom = try XCTUnwrap(try build(latex).atoms.first, latex)
            let typedAtom = try XCTUnwrap(try build(typed).atoms.first, latex)
            XCTAssertEqual(atom.type, typedAtom.type, latex)
            XCTAssertEqual(atom.nucleus, typedAtom.nucleus, latex)
        }
        // One space after the number ends it, and the number stops at the first non-digit
        XCTAssertEqual(try build("\\char\"41 1").atoms.map(\.nucleus), ["A", "1"])
        XCTAssertEqual(try build("\\char\"41x").atoms.map(\.nucleus), ["A", "x"])
        XCTAssertEqual(try build("\\text{\\char\"41 b}").atoms.map(\.nucleus), ["A", "b"])
        // LaTeX control characters are drawn as they are
        let dollar = try XCTUnwrap(try build("\\char\"24").atoms.first)
        XCTAssertEqual(dollar.type, .ordinary)
        XCTAssertEqual(dollar.nucleus, "$")

        // TeX special characters are written back as \char, so they parse back to the same atom
        for code in [35, 36, 37, 38, 39, 92, 94, 95, 123, 125, 126] {
            let list = try build("\\char\(code) 2")
            let latex = MTMathListBuilder.mathListToString(list)
            let again = try build(latex)
            XCTAssertEqual(again.atoms.map(\.nucleus), list.atoms.map(\.nucleus), latex)
            XCTAssertEqual(again.atoms.map(\.type), list.atoms.map(\.type), latex)
            XCTAssertNil(again.atoms.first?.superScript, latex)
        }
        // In text a space is a space; in math it draws nothing
        let text = try build("\\text{a\\char\"20 b}").atoms
        XCTAssertEqual(text.map(\.nucleus), ["a", " ", "b"])
        XCTAssertEqual(text[1].type, MTMathAtomFactory.atom(forLatexSymbol: " ")?.type)
        XCTAssertEqual(try build("a\\char\"20 b").atoms[1].nucleus, "")

        for latex in ["\\char", "\\char\"", "\\char x", "\\char\"110000"] {
            XCTAssertEqual(buildError(latex)?.code, MTParseErrors.invalidCommand.rawValue, latex)
        }
    }

    func testLdotpIsPunctuation() throws {
        let atoms = try build("a\\ldotp b").atoms
        XCTAssertEqual(atoms.count, 3)
        XCTAssertEqual(atoms[1].type, .punctuation)
        XCTAssertEqual(atoms[1].nucleus, ".")
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("a\\ldotp b")), "a\\ldotp b")
        // A typed full stop is still a number
        XCTAssertEqual(try build("1.5").atoms[1].type, .number)
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("1.5")), "1.5")
    }

    func testBlackboardLetterCommands() throws {
        for letter in ["C", "N", "Q", "R", "Z"] {
            let atoms = try build("x \\in \\\(letter)").atoms
            let atom = try XCTUnwrap(atoms.last, letter)
            let mathbb = try XCTUnwrap(try build("\\mathbb{\(letter)}").atoms.first, letter)
            XCTAssertEqual(atoms.count, 3, letter)
            XCTAssertEqual(atom.type, mathbb.type, letter)
            XCTAssertEqual(atom.nucleus, letter, letter)
            XCTAssertEqual(atom.fontStyle, .blackboard, letter)
            XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\\(letter)")), "\\mathbb{\(letter)}", letter)
        }
        // A script binds to the letter
        let squared = try XCTUnwrap(try build("\\R^n").atoms.first)
        XCTAssertEqual(squared.superScript?.atoms.first?.nucleus, "n")
        XCTAssertEqual(try build("\\mathbf{\\R}").atoms.first?.fontStyle, .blackboard)
        // A symbol defined with the same name comes first
        MTMathAtomFactory.add(latexSymbol: "Q", value: MTMathAtom(type: .ordinary, value: "\u{211A}"))
        defer {
            MTMathAtomFactory.supportedLatexSymbols["Q"] = nil
            MTMathAtomFactory._textToLatexSymbolName?["\u{211A}"] = nil
        }
        let defined = try XCTUnwrap(try build("\\Q").atoms.first)
        XCTAssertEqual(defined.nucleus, "\u{211A}")
        XCTAssertEqual(defined.fontStyle, .defaultStyle)
        // Other single capital letters are still unknown
        XCTAssertEqual(buildError("\\P")?.code, MTParseErrors.invalidCommand.rawValue)
    }

    func testTheyAreTypeset() throws {
        let font = try XCTUnwrap(MTFontManager.manager.latinModernFont(withSize: 20))
        let formulas = [
            "f\\mleft(x\\mright)", "\\int\\displaylimits_0^1 x\\,dx", "\\displaylines{a=b \\\\ c=d}",
"a \\char\"2254 b", "1\\ldotp 2", "\\R^n \\subset \\C^n",
        ]
        for latex in formulas {
            let line = try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: .display), latex)
            XCTAssertGreaterThan(line.width, 0, latex)
        }
    }
}
