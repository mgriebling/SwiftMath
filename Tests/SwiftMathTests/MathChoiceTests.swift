import XCTest
@testable import SwiftMath

/// \mathchoice{D}{T}{S}{SS}: the list for the style in effect where the atom is typeset
final class MathChoiceTests: XCTestCase {

    private var font: MTFont!
    /// The branches are numbered, so the digit drawn tells which one was chosen
    private let choice = "\\mathchoice{1}{2}{3}{4}"

    override func setUp() {
        super.setUp()
        font = MTFontManager.fontManager.latinModernFont(withSize: 20)
    }

    override func tearDown() {
        MTLayoutConventions.current = .readable
        super.tearDown()
    }

    private func build(_ latex: String) throws -> MTMathList {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        XCTAssertNil(error, latex)
        return try XCTUnwrap(list, latex)
    }

    private func line(_ latex: String, style: MTLineStyle = .display, maxWidth: CGFloat = 0) throws -> MTMathListDisplay {
        try XCTUnwrap(MTTypesetter.createLineForMathList(try build(latex), font: font, style: style, maxWidth: maxWidth), latex)
    }

    /// The text lines of a display, looking into nested lists, fractions, radicals and boxes
    private func lines(_ display: MTDisplay?) -> [MTCTLineDisplay] {
        switch display {
        case let line as MTCTLineDisplay:
            return [line]
        case let list as MTMathListDisplay:
            return list.subDisplays.flatMap { lines($0) }
        case let fraction as MTFractionDisplay:
            return lines(fraction.numerator) + lines(fraction.denominator)
        case let radical as MTRadicalDisplay:
            return lines(radical.radicand) + lines(radical.degree)
        case let box as MTBoxDisplay:
            return lines(box.inner)
        case let op as MTLargeOpLimitsDisplay:
            return lines(op.nucleus) + lines(op.upperLimit) + lines(op.lowerLimit)
        default:
            return []
        }
    }

    private func text(_ display: MTDisplay?) -> String {
        lines(display).compactMap { $0.attributedString?.string }.joined()
    }

    /// The branches drawn in a display
    private func chosen(_ display: MTDisplay?) -> String {
        text(display).filter { "1234".contains($0) }
    }

    private func size(_ line: MTCTLineDisplay) -> CGFloat? {
        guard let string = line.attributedString, string.length > 0,
              let value = string.attribute(NSAttributedString.Key(kCTFontAttributeName as String), at: 0, effectiveRange: nil) else { return nil }
        return CTFontGetSize(value as! CTFont)
    }

    /// Font size of the line that draws the given branch
    private func size(ofBranch branch: String, in display: MTDisplay) throws -> CGFloat {
        let line = try XCTUnwrap(lines(display).first { $0.attributedString?.string == branch }, branch)
        return try XCTUnwrap(size(line))
    }

    // MARK: - Parsing

    func testParsesFourListsAndRoundTrips() throws {
        let latex = "\\mathchoice{a}{b+c}{}{\\frac{1}{2}}"
        let list = try build(latex)
        XCTAssertEqual(list.atoms.count, 1)
        let atom = try XCTUnwrap(list.atoms.first as? MTMathChoice)
        XCTAssertEqual(atom.type, .mathChoice)
        XCTAssertEqual(atom.display?.atoms.count, 1)
        XCTAssertEqual(atom.text?.atoms.count, 3)
        XCTAssertEqual(atom.script?.atoms.count, 0)
        XCTAssertEqual(atom.scriptScript?.atoms.first?.type, .fraction)
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), latex)
        XCTAssertEqual(MTMathListBuilder.mathListToString(list.finalized), latex)
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build(MTMathListBuilder.mathListToString(list))), latex)
        XCTAssertTrue(atom.description.hasPrefix("\\mathchoice{[a]}{[b, +, c]}{[]}{["), atom.description)
        XCTAssertEqual(atom.string, atom.description)
    }

    func testSpacesBetweenArgumentsAreAllowed() throws {
        let list = try build("\\mathchoice {1} {2}\n{3} {4}")
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), choice)
    }

    func testCopyAndFinalizedKeepFourIndependentLists() throws {
        let atom = try XCTUnwrap(try build("\\mathchoice{1}{2}{3}{4}").atoms.first as? MTMathChoice)
        let copied: MTMathAtom = atom.copy()
        let copy = try XCTUnwrap(copied as? MTMathChoice)
        XCTAssertFalse(copy.text === atom.text)
        copy.text?.atoms.removeAll()
        XCTAssertEqual(atom.text?.atoms.count, 1)

        let finalized = try XCTUnwrap(try build("\\mathchoice{-1}{2}{3}{4}").finalized.atoms.first as? MTMathChoice)
        // Each list is finalized: the minus at the start of the display list is unary
        XCTAssertEqual(finalized.display?.atoms.first?.type, .unaryOperator)
        XCTAssertEqual(finalized.scriptScript?.atoms.first?.nucleus, "4")
    }

    func testFewerThanFourBracedArgumentsIsAnError() {
        let malformed = [
            "\\mathchoice",
            "\\mathchoice{1}",
            "\\mathchoice{1}{2}{3}",
            "\\mathchoice{1}{2}{3}4",
            "\\mathchoice 1234",
            "\\mathchoice{1}{2}{3}{4",
            "\\mathchoice{1}{2{3}{4}",
            "x^{\\mathchoice{1}{2}{3}}",
        ]
        for latex in malformed {
            var error: NSError?
            let list = MTMathListBuilder.build(fromString: latex, error: &error)
            XCTAssertNil(list, latex)
            XCTAssertNotNil(error, latex)
        }
    }

    func testScriptsAfterTheChoiceGoOnAnEmptyAtom() throws {
        // As in TeX, a choice is not a noad, so a script after it gets an empty nucleus
        let list = try build("\\mathchoice{a}{b}{c}{d}^2")
        XCTAssertEqual(list.atoms.count, 2)
        XCTAssertNil(list.atoms[0].superScript)
        XCTAssertEqual(list.atoms[1].type, .ordinary)
        XCTAssertEqual(list.atoms[1].nucleus, "")
        XCTAssertEqual(list.atoms[1].superScript?.atoms.first?.nucleus, "2")
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "\\mathchoice{a}{b}{c}{d}{}^{2}")

        let display = try line("\\mathchoice{1}{2}{3}{4}^9", style: .text)
        XCTAssertEqual(text(display), "29")
    }

    // MARK: - The style chooses the list

    func testDisplayAndTextStyle() throws {
        XCTAssertEqual(chosen(try line(choice, style: .display)), "1")
        XCTAssertEqual(chosen(try line(choice, style: .text)), "2")
        XCTAssertEqual(chosen(try line(choice, style: .script)), "3")
        XCTAssertEqual(chosen(try line(choice, style: .scriptOfScript)), "4")
    }

    func testInlineAndDisplayMode() throws {
        for (latex, expected) in [("$\(choice)$", "2"), ("\\(\(choice)\\)", "2"), ("$$\(choice)$$", "1"), ("\\[\(choice)\\]", "1")] {
            let (list, style) = MTMathListBuilder.buildWithStyle(fromString: latex)
            let display = MTTypesetter.createLineForMathList(try XCTUnwrap(list, latex), font: font, style: style)
            XCTAssertEqual(chosen(display), expected, latex)
        }
    }

    func testScriptsAreInScriptStyle() throws {
        XCTAssertEqual(chosen(try line("x^{\(choice)}")), "3")
        XCTAssertEqual(chosen(try line("x_{\(choice)}", style: .text)), "3")
        XCTAssertEqual(chosen(try line("x^{y^{\(choice)}}")), "4")
        XCTAssertEqual(chosen(try line("x^{y^{z^{\(choice)}}}")), "4")
        XCTAssertEqual(chosen(try line("\\sum_{\(choice)} k")), "3")
        // Drawn at the size of the script
        let display = try line("x^{\(choice)}")
        XCTAssertEqual(try size(ofBranch: "3", in: display), 20 * font.mathTable!.scriptScaleDown, accuracy: 0.01)
    }

    func testFractionPartsFollowTheLayoutConventions() throws {
        // Readable conventions (the default) keep the parts of a fraction in the style around it
        XCTAssertEqual(chosen(try line("\\frac{\(choice)}{9}", style: .display)), "1")
        XCTAssertEqual(chosen(try line("\\frac{9}{\(choice)}", style: .text)), "2")

        // TeX: one style smaller
        MTLayoutConventions.current = .tex
        XCTAssertEqual(chosen(try line("\\frac{\(choice)}{9}", style: .display)), "2")
        XCTAssertEqual(chosen(try line("\\frac{9}{\(choice)}", style: .display)), "2")
        XCTAssertEqual(chosen(try line("\\frac{\(choice)}{9}", style: .text)), "3")
        XCTAssertEqual(chosen(try line("\\frac{\\frac{\(choice)}{9}}{9}", style: .display)), "3")
        XCTAssertEqual(chosen(try line("\\frac{\(choice)}{9}", style: .script)), "4")
        // \dfrac and \tfrac set the style of their parts
        XCTAssertEqual(chosen(try line("\\dfrac{\(choice)}{9}", style: .text)), "1")
        XCTAssertEqual(chosen(try line("\\tfrac{\(choice)}{9}", style: .display)), "2")
    }

    func testStyleCommandsChooseTheList() throws {
        XCTAssertEqual(chosen(try line("\\textstyle \(choice)")), "2")
        XCTAssertEqual(chosen(try line("\\scriptstyle \(choice)")), "3")
        XCTAssertEqual(chosen(try line("\\scriptscriptstyle \(choice)")), "4")
        XCTAssertEqual(chosen(try line("\\displaystyle \(choice)", style: .text)), "1")
        XCTAssertEqual(chosen(try line("x^{\\displaystyle \(choice)}")), "1")
        XCTAssertEqual(chosen(try line("\(choice)\\scriptstyle \(choice)")), "13")
        let display = try line("\\scriptstyle \(choice)")
        XCTAssertEqual(try size(ofBranch: "3", in: display), 20 * font.mathTable!.scriptScaleDown, accuracy: 0.01)
    }

    func testRadicalDelimitersAndTables() throws {
        XCTAssertEqual(chosen(try line("\\sqrt{\(choice)}")), "1")
        // SwiftMath sets the degree of a root in script style
        XCTAssertEqual(chosen(try line("\\sqrt[\(choice)]{9}")), "3")
        XCTAssertEqual(chosen(try line("\\left(\(choice)\\right)")), "1")
        XCTAssertEqual(chosen(try line("\\left(\(choice)\\right)", style: .text)), "2")
        // Matrix cells are in text style, even in a display
        XCTAssertEqual(chosen(try line("\\begin{matrix}\(choice) & 9\\end{matrix}")), "2")
        XCTAssertEqual(chosen(try line("\\boxed{\(choice)}", style: .text)), "1")
    }

    func testNestedChoices() throws {
        let nested = "\\mathchoice{\(choice)}{\(choice)}{x^{\(choice)}}{9}"
        XCTAssertEqual(chosen(try line(nested, style: .display)), "1")
        XCTAssertEqual(chosen(try line(nested, style: .text)), "2")
        // Script style chooses x^{...}, whose script is in scriptscript style
        XCTAssertEqual(chosen(try line(nested, style: .script)), "4")
        XCTAssertEqual(MTMathListBuilder.mathListToString(try build(nested)), nested)
    }

    func testStyleCommandInTheChosenListCarriesOn() throws {
        // As in TeX, the chosen list takes the place of the choice, so a style change in it goes on
        let display = try line("\\mathchoice{\\scriptstyle}{}{}{}2")
        XCTAssertEqual(try size(ofBranch: "2", in: display), 20 * font.mathTable!.scriptScaleDown, accuracy: 0.01)
        let text = try line("\\mathchoice{\\scriptstyle}{}{}{}2", style: .text)
        XCTAssertEqual(try size(ofBranch: "2", in: text), 20, accuracy: 0.01)
    }

    // MARK: - Spacing and layout

    func testChosenListIsSpacedAsItsContents() throws {
        for (style, branch) in [(MTLineStyle.display, 0), (.text, 1)] {
            func choiceOf(_ list: String) -> String {
                var lists = ["9", "9", "9", "9"]
                lists[branch] = list
                return "\\mathchoice" + lists.map { "{\($0)}" }.joined()
            }
            XCTAssertEqual(try line("a+\(choiceOf("b"))", style: style).width, try line("a+b", style: style).width, accuracy: 0.01)
            XCTAssertEqual(try line("a\(choiceOf("="))b", style: style).width, try line("a=b", style: style).width, accuracy: 0.01)
            XCTAssertEqual(try line("a\(choiceOf("=b"))", style: style).width, try line("a=b", style: style).width, accuracy: 0.01)
            XCTAssertEqual(try line("a\(choiceOf(""))=b", style: style).width, try line("a=b", style: style).width, accuracy: 0.01)
        }
    }

    func testChosenListBreaksAcrossLines() throws {
        let terms = "a+b+c+d+e+f+g+h+i+j+k+l+m+n+o+p"
        let latex = "\\mathchoice{\(terms)}{9}{9}{9}"
        let display = try line(latex, maxWidth: 120)
        let rows = Set(display.subDisplays.map { $0.position.y.rounded() })
        XCTAssertGreaterThan(rows.count, 1)
        XCTAssertEqual(display.subDisplays.count, try line(terms, maxWidth: 120).subDisplays.count)
    }

    func testTypesettingDoesNotChangeTheList() throws {
        let list = try build("a+\\mathchoice{xy}{xy}{xy}{xy}")
        let first = try XCTUnwrap(MTTypesetter.createLineForMathList(list, font: font, style: .display))
        let second = try XCTUnwrap(MTTypesetter.createLineForMathList(list, font: font, style: .display))
        XCTAssertEqual(first.width, second.width, accuracy: 0.01)
        XCTAssertEqual(MTMathListBuilder.mathListToString(list), "a+\\mathchoice{xy}{xy}{xy}{xy}")
        XCTAssertEqual(MTMathListBuilder.mathListToString(list.finalized), "a+\\mathchoice{xy}{xy}{xy}{xy}")
    }
}
