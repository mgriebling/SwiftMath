import XCTest
@testable import SwiftMath

/// Text and font commands that MathLive writes (they used to fail with "Invalid command")
final class TextFontCommandsTests: XCTestCase {

    private func build(_ latex: String) throws -> MTMathList {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        XCTAssertNil(error, latex)
        return try XCTUnwrap(list, latex)
    }

    private func styles(_ latex: String) throws -> [MTFontStyle] {
        try build(latex).atoms.map { $0.fontStyle }
    }

    func testTextCommands() throws {
        let cases: [(String, MTFontStyle)] = [
            ("\\mbox{a b}", .roman),
            ("\\emph{a b}", .italic),
            ("\\textup{a b}", .roman),
            ("\\textmd{a b}", .roman),
            ("\\textlf{a b}", .roman),
            ("\\textsl{a b}", .italic),
            ("\\textsc{a b}", .roman),
        ]
        for (latex, style) in cases {
            let atoms = try build(latex).atoms
            // The argument is text, so the space is kept.
            XCTAssertEqual(atoms.map { $0.nucleus }, ["a", " ", "b"], latex)
            XCTAssertEqual(atoms.map { $0.fontStyle }, [style, style, style], latex)
        }
    }

    func testEmIsASwitchForTheRestOfTheGroup() throws {
        XCTAssertEqual(try styles("x{\\em ab}y"), [.defaultStyle, .italic, .italic, .defaultStyle])
        XCTAssertEqual(try styles("\\em ab"), [.italic, .italic])
        let text = try build("\\text{a {\\em b c} d}").atoms
        XCTAssertEqual(text.map { $0.nucleus }, ["a", " ", "b", " ", "c", " ", "d"])
        XCTAssertEqual(text.map { $0.fontStyle }, [.roman, .roman, .italic, .italic, .italic, .roman, .roman])
        let fraction = try XCTUnwrap(try build("\\frac{\\em a}{b}").atoms.first as? MTFraction)
        XCTAssertEqual(fraction.numerator?.atoms.first?.fontStyle, .italic)
        XCTAssertEqual(fraction.denominator?.atoms.first?.fontStyle, .defaultStyle)
        // Styles do not combine and emphasis does not toggle back to upright.
        XCTAssertEqual(try styles("\\textbf{\\em x}"), [.italic])
        XCTAssertEqual(try styles("\\emph{\\emph{x}}"), [.italic])
    }

    func testFontSwitchesWithAnArgument() throws {
        let cases: [(String, MTFontStyle)] = [
            ("\\fontshape{n}", .roman),
            ("\\fontshape{it}", .italic),
            ("\\fontshape{sl}", .italic),
            ("\\fontshape{sc}", .roman),
            ("\\fontseries{b}", .bold),
            ("\\fontseries{m}", .roman),
            ("\\fontseries{l}", .roman),
            ("\\fontfamily{cmtt}", .typewriter),
            ("\\fontfamily{monospace}", .typewriter),
            ("\\fontfamily{cmss}", .sansSerif),
            ("\\fontfamily{sans-serif}", .sansSerif),
            ("\\fontfamily{roman}", .roman),
        ]
        for (command, style) in cases {
            let latex = "\\text{x {\(command)Don Knuth} y}"
            let atoms = try build(latex).atoms
            XCTAssertEqual(atoms.map { $0.nucleus }.joined(), "x Don Knuth y", latex)
            XCTAssertEqual(atoms.first?.fontStyle, .roman, latex)
            XCTAssertEqual(atoms[2].fontStyle, style, latex)
            XCTAssertEqual(atoms.last?.fontStyle, .roman, latex)
        }
    }

    func testUnknownSwitchArgumentKeepsTheStyle() throws {
        XCTAssertEqual(try styles("\\text{{\\fontfamily{Comic Sans} a}}"), [.roman])
        XCTAssertEqual(try styles("\\textbf{{\\fontshape{auto}a}}"), [.bold])
        let atoms = try build("\\text{{\\fontshape{zz}ab}}").atoms
        XCTAssertEqual(atoms.map { $0.nucleus }, ["a", "b"])
        XCTAssertEqual(atoms.map { $0.fontStyle }, [.roman, .roman])
        XCTAssertEqual(try styles("\\text{{\\fontfamily{{cm}tt}a}}"), [.roman])
    }

    func testUnbracedSwitchArgumentIsOneToken() throws {
        // As in TeX, `\fontshape sc` takes "s" as its argument and "c" is text.
        let atoms = try build("\\text{{\\fontseries b x} y}").atoms
        XCTAssertEqual(atoms.map { $0.nucleus }, ["x", " ", "y"])
        XCTAssertEqual(atoms.map { $0.fontStyle }, [.bold, .roman, .roman])
        let shape = try build("\\text{\\fontshape sc}").atoms
        XCTAssertEqual(shape.map { $0.nucleus }, ["c"])
        XCTAssertEqual(shape.first?.fontStyle, .roman)
        XCTAssertEqual(try styles("{\\fontseries\\relax a}"), [.defaultStyle])
    }

    func testMissingSwitchArgumentIsAnError() {
        for latex in ["\\fontshape", "{\\fontshape}", "\\fontseries{b", "\\fontfamily{{cmtt}"] {
            var error: NSError?
            XCTAssertNil(MTMathListBuilder.build(fromString: latex, error: &error), latex)
            XCTAssertNotNil(error, latex)
        }
    }

    func testExistingStylesSerializeAsBefore() throws {
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\textup{x}")), "\\mathrm{x}")
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("{\\em x}")), "\\mathit{x}")
        let names: [MTFontStyle: String] = [
            .defaultStyle: "mathnormal", .roman: "mathrm", .bold: "mathbf", .fraktur: "mathfrak",
            .caligraphic: "mathcal", .italic: "mathit", .sansSerif: "mathsf", .blackboard: "mathbb",
            .typewriter: "mathtt", .boldItalic: "bm",
        ]
        for (style, name) in names {
            XCTAssertEqual(MTMathAtomFactory.fontNameForStyle(style), name)
        }
    }

    func testTheyAreTypeset() throws {
        let font = try XCTUnwrap(MTFontManager.manager.latinModernFont(withSize: 20))
        for latex in ["\\emph{a} + \\mbox{if } x", "\\text{\\textsc{Knuth} \\textsl{b} {\\em c}}", "\\text{{\\fontseries{b}Don} {\\fontfamily{cmtt}Knuth}}"] {
            let line = try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: .text), latex)
            XCTAssertGreaterThan(line.width, 0, latex)
        }
    }
}
