import XCTest
@testable import SwiftMath

/// \tiny ... \Huge change the size of the rest of their group (they used to fail with "Invalid command")
final class SizeCommandTests: XCTestCase {

    private var font: MTFont!

    private static let sizes: [(String, CGFloat)] = [
        ("tiny", 0.5),
        ("scriptsize", 0.7),
        ("footnotesize", 0.8),
        ("small", 0.9),
        ("normalsize", 1),
        ("large", 1.2),
        ("Large", 1.44),
        ("LARGE", 1.728),
        ("huge", 2.074),
        ("Huge", 2.488),
    ]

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
        return try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: .text), latex)
    }

    /// Font sizes of the text of a display from left to right
    private func textSizes(_ display: MTMathListDisplay) throws -> [CGFloat] {
        let parts = display.subDisplays.sorted { $0.position.x < $1.position.x }
        return try parts.map { try XCTUnwrap(StyleCommandTests.textSize($0)) }
    }

    func testSizeCommands() throws {
        for (command, size) in Self.sizes {
            let latex = "\\\(command) x"
            let atoms = try build(latex).atoms
            XCTAssertEqual(atoms.count, 2, latex)
            let atom = try XCTUnwrap(atoms.first as? MTMathSize, latex)
            XCTAssertEqual(atom.type, .size, latex)
            XCTAssertEqual(atom.size, size, latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(try build(latex)), "\\\(command) x", latex)
        }
    }

    func testSizeChangesTheFontOfWhatFollows() throws {
        for (command, size) in Self.sizes {
            let latex = "a\\\(command) b"
            let sizes = try textSizes(try line(latex))
            XCTAssertEqual(sizes.count, 2, latex)
            XCTAssertEqual(sizes[0], 20, accuracy: 0.01, latex)
            XCTAssertEqual(sizes[1], 20 * size, accuracy: 0.01, latex)
        }
        XCTAssertGreaterThan(try line("a\\Huge b").width, try line("ab").width)
        XCTAssertLessThan(try line("a\\tiny b").width, try line("ab").width)
    }

    func testSizeScalesStructures() throws {
        let fraction = try XCTUnwrap(try line("\\Large\\frac{1}{2}").subDisplays.first as? MTFractionDisplay)
        XCTAssertEqual(try XCTUnwrap(StyleCommandTests.textSize(try XCTUnwrap(fraction.numerator))), 20 * 1.44, accuracy: 0.01)
        XCTAssertGreaterThan(try line("\\Large\\sqrt{x}").ascent, try line("\\sqrt{x}").ascent)
    }

    func testSizeEndsWithItsGroup() throws {
        let sizes = try textSizes(try line("a{\\large b}c"))
        XCTAssertEqual(sizes, [20, 24, 20])
        // A nested group goes back to the size of the enclosing group
        XCTAssertEqual(try textSizes(try line("\\large a{\\small b}c")), [24, 18, 24])
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("a{\\large b}c")), "a\\large b\\normalsize c")
        // A script after the group still belongs to its last atom
        let atoms = try build("{\\large x}^2").atoms
        XCTAssertEqual(atoms.count, 3)
        XCTAssertNotNil(atoms[1].superScript)
    }

    func testSizeEndsWithAFontArgument() throws {
        for latex in ["\\mathrm{\\large A}B", "\\text{\\Huge A}B", "\\mathbf{\\small A}B"] {
            let sizes = try textSizes(try line(latex))
            XCTAssertEqual(sizes.count, 2, latex)
            XCTAssertEqual(sizes[1], 20, accuracy: 0.01, latex)
        }
        // The space after the command is not kept as text
        let atoms = try build("\\text{\\Huge A}").atoms
        XCTAssertEqual(atoms.map(\.type), [.size, .variable, .size])
        XCTAssertEqual(atoms[1].nucleus, "A")
    }

    func testScriptAfterASizeAtTheEndOfAGroup() throws {
        let atoms = try build("{x\\large}^2").atoms
        XCTAssertEqual(atoms.count, 3)
        XCTAssertEqual(atoms[0].nucleus, "x")
        XCTAssertNotNil(atoms[0].superScript)
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("{x\\large}^2")), "x^{2}\\large \\normalsize ")
    }

    func testSizesAreAbsolute() throws {
        // \small inside a \Large fraction is 0.9 of \normalsize, and \normalsize goes back to it
        for (latex, size) in [("\\Large\\frac{\\small a}{b}", 0.9), ("\\Large\\frac{\\normalsize a}{b}", 1.0), ("\\Large\\frac{a}{b}", 1.44)] {
            let fraction = try XCTUnwrap(try line(latex).subDisplays.first as? MTFractionDisplay, latex)
            XCTAssertEqual(try XCTUnwrap(StyleCommandTests.textSize(try XCTUnwrap(fraction.numerator))), 20 * size, accuracy: 0.01, latex)
        }
        let radical = try XCTUnwrap(try line("\\Huge\\sqrt{\\normalsize x}").subDisplays.first as? MTRadicalDisplay)
        XCTAssertEqual(try XCTUnwrap(StyleCommandTests.textSize(try XCTUnwrap(radical.radicand))), 20, accuracy: 0.01)
        // The command written back is the one in the source
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build("\\Large\\frac{\\small a}{b}")), "\\Large \\frac{\\small a}{b}")
    }

    func testSizeWithoutACommandIsWrittenAsTheNearest() {
        let list = MTMathList()
        list.add(MTMathSize(size: 1.3))
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "\\large ")
    }

    func testSizeWithStyle() throws {
        // \large in a script scales the script size
        let display = try line("x^{\\large 2}")
        let script = try XCTUnwrap(display.subDisplays.first { $0 is MTMathListDisplay })
        XCTAssertEqual(try XCTUnwrap(StyleCommandTests.textSize(script)), 20 * font.mathTable!.scriptScaleDown * 1.2, accuracy: 0.01)
    }
}
