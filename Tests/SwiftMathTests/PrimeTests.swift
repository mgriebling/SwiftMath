import XCTest
@testable import SwiftMath

/// ' in math mode is a prime: f' is f^{\prime}
final class PrimeTests: XCTestCase {

    private func build(_ latex: String) throws -> MTMathList {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        XCTAssertNil(error, latex)
        return try XCTUnwrap(list, latex)
    }

    func testPrimesAreSuperscripts() throws {
        let cases = [
            ("f'(x)", "f^{\\prime }(x)"),
            ("y''", "y^{\\prime \\prime }"),
            ("y' '", "y^{\\prime \\prime }"),
            ("x'^2", "x^{\\prime 2}"),
            ("x' ^{2n}", "x^{\\prime 2n}"),
            ("x'_n", "x^{\\prime }_{n}"),
            ("x_n'", "x^{\\prime }_{n}"),
            ("x^2'", "x^{2}{}^{\\prime }"),
            ("x_'", "x_{\\prime }"),
            ("'", "{}^{\\prime }"),
            ("\\left(x\\right)'", "\\left( x\\right) ^{\\prime }"),
            ("a'×b", "a^{\\prime }\\times b"),
            ("\\mathbf{x'}y", "\\mathbf{x}^{\\prime }y"),
        ]
        for (latex, expected) in cases {
            let list = try build(latex)
            XCTAssertEqual(MTMathListBuilder.mathListToString(list), expected, latex)
        }
    }

    func testApostropheInText() throws {
        for latex in ["\\text{it's}", "\\mbox{it's}", "\\textbf{it's}"] {
            let atoms = try build(latex).atoms
            XCTAssertEqual(atoms.map(\.nucleus), ["i", "t", "'", "s"], latex)
            XCTAssertTrue(atoms.allSatisfy { $0.superScript == nil }, latex)
        }
    }

    func testPrimeIsDrawnWithTheGlyphForScripts() throws {
        let font = MTFontManager().latinModernFont(withSize: 100)
        for latex in ["f'", "f''", "f'^a", "f^\\prime"] {
            let display = try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: .display), latex)
            let primes = try XCTUnwrap(display.subDisplays.last, latex)
            // The top is near the top of the f (70.5); the glyph for normal text would be up at 89
            XCTAssertEqual(primes.position.y + primes.ascent, 75, accuracy: 2, latex)
        }
    }
}
