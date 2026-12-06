import CoreGraphics
import XCTest
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import SwiftMath

final class FormulaRenderingTests: XCTestCase {
    private struct SplitMix64 {
        var state: UInt64

        mutating func index(_ count: Int) -> Int {
            state &+= 0x9E3779B97F4A7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
            value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
            return Int((value ^ (value >> 31)) % UInt64(count))
        }
    }

    private let fragments = #"""
        \frac { } ^ _ \sqrt [ ] x 2 \left( \right) \begin{matrix} \end{matrix} & \\ \text{ é
        \alpha \int \sum \limits \over \color{red} \textcolor{ \mathbb{ \operatorname{
        \begin{aligned} \end{aligned} \begin{cases} \end{cases} \overbrace{ \cancel{ \rule{
        pt \raisebox{ \mathchoice{ $ \middle| \displaystyle \hspace{ em \begin{pmatrix}
        \end{pmatrix} \left. \right| \binom ' \mleft( \displaylines{ \bbox{ \enclose{circle}{
        \raise \lower - 1 \textstyle \scriptstyle \hat \vec \underline \overline \boxed{
        \mathrm{ \dfrac \tfrac \substack{ \stackrel \overset \underset \not \phantom{
        """#.split(whereSeparator: \.isWhitespace).map(String.init) + [" "]

    private var parserFragments: [String] {
        typealias Factory = MTMathAtomFactory
        typealias Builder = MTMathListBuilder
        var names = Set(Factory.supportedLatexSymbolNames)
        names.formUnion(Factory.aliases.keys)
        names.formUnion(Factory.accents.keys)
        names.formUnion(Factory.fontStyles.keys)
        names.formUnion(Builder.styleToCommands.values)
        names.formUnion(Builder.sizeToCommands.values)
        names.formUnion(Builder.spaceToCommands.values)
        names.formUnion(Builder.characterCommands.keys)
        names.formUnion(Builder.uprightLetterCommands.keys)
        names.formUnion(Builder.blackboardLetterCommands)
        names.formUnion(Builder.atomClassCommands.keys)
        names.formUnion(Builder.delimiterSizeCommands.keys)
        names.formUnion(Builder.underArrowCommands.keys)
        names.formUnion(Builder.fractionCommands.keys)
        names.formUnion(Builder.fontSwitchArguments.keys)
        names.formUnion(MTExtensibleArrow.allCases.map(\.rawValue))

        // Commands dispatched directly in the builder, outside its lookup tables.
        names.formUnion("""
            begin end frac cfrac dfrac tfrac binom dbinom tbinom bra ket braket operatorname operatorname*
            sqrt left mleft right mright overline underline underbrace overbrace overlinesegment
            underlinesegment overgroup undergroup overset underset stackrel boxed mathchoice cancel bcancel
            xcancel enclose bbox rule raisebox raise lower hbox substack color textcolor colorbox pmod ldotp
            char displaylines not cr limits nolimits displaylimits em
            """.split(whereSeparator: \.isWhitespace).map(String.init))

        var pieces = Set(names.map { "\\" + $0 })
        let environments = Set(Factory.matrixEnvs.keys).union(Factory.alignEnvs).union(Factory.gatherEnvs)
            .union(["eqalign", "split", "aligned", "displaylines", "gather", "eqnarray", "cases", "dcases", "rcases"])
        for env in environments {
            pieces.insert("\\begin{\(env)}")
            pieces.insert("\\end{\(env)}")
        }
        for delimiter in Factory.delimiters.keys {
            let spelling: String
            switch delimiter {
            case "(", ")", "[", "]", "<", ">", "/", "|", ".": spelling = delimiter
            case "||": spelling = "\\|"
            default: spelling = "\\" + delimiter
            }
            pieces.insert("\\left" + spelling)
            pieces.insert("\\right" + spelling)
        }
        return pieces.sorted() // Dictionary and Set iteration order varies between processes.
    }

    // MTBezierPath strokes into the platform's current context. Core Text draws into the passed CGContext.
    private func withBitmap(_ body: (CGContext) throws -> Void) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 256, height: 128, bitsPerComponent: 8, bytesPerRow: 1024,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        #if os(macOS)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }
        #else
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        #endif
        try body(context)
    }

    private func draw(_ display: MTMathListDisplay, in bitmap: CGContext) {
        display.position = CGPoint(x: 4, y: 64)
        display.textColor = .black
        display.draw(bitmap)
    }

    private enum RenderResult { case drawn, rejected, noDisplay }

    private func render(_ latex: String, font: MTFont, in bitmap: CGContext) -> RenderResult {
        var error: NSError?
        let list = MTMathListBuilder.build(fromString: latex, error: &error)
        var didDraw = false
        if let list {
            for style in [MTLineStyle.display, .text] {
                if let display = MTTypesetter.createLineForMathList(list, font: font, style: style) {
                    draw(display, in: bitmap)
                    didDraw = true
                }
            }
        }
        var image = MathImage(latex: latex, fontSize: 20, textColor: .black)
        _ = image.asImage()
        if list == nil { return .rejected }
        return didDraw ? .drawn : .noDisplay
    }

    func testRandomFormulas() throws {
        let environment = ProcessInfo.processInfo.environment
        let seedText = environment["SWIFTMATH_TEST_SEED"] ?? "3434"
        var random = SplitMix64(state: try XCTUnwrap(UInt64(seedText), "Invalid SWIFTMATH_TEST_SEED"))
        let font = try XCTUnwrap(MTFontManager.fontManager.latinModernFont(withSize: 20))
        if let path = environment["SWIFTMATH_REPLAY_FILE"] {
            let record = try String(contentsOfFile: path, encoding: .utf8)
            let newline = try XCTUnwrap(record.firstIndex(of: "\n"), "Missing case header in \(path)")
            let latex = String(record[record.index(after: newline)...])
            try XCTContext.runActivity(named: String(record[..<newline])) { _ in
                try withBitmap { _ = render(latex, font: font, in: $0) }
            }
            return
        }

        let checkpoint = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftMath-\(seedText)-\(ProcessInfo.processInfo.processIdentifier).case")
        let commands = parserFragments
        let punctuation = ["{", "}", "[", "]", "^", "_", "&", #"\\"#, "$", "x", "y", "2", "7", " ", "é"]

        try withBitmap { bitmap in
            for family in ["a", "b"] {
                var drawn = 0, rejected = 0, noDisplay = 0
                for rank in 1...20_000 {
                    try autoreleasepool {
                        var latex = ""
                        for _ in 0...random.index(16) {
                            let pool = family == "a" ? fragments : (random.index(2) == 0 ? commands : punctuation)
                            latex += pool[random.index(pool.count)]
                        }
                        let header = "seed \(seedText), family \(family), rank \(rank)"
                        try Data("\(header)\n\(latex)".utf8).write(to: checkpoint)
                        switch render(latex, font: font, in: bitmap) {
                        case .drawn: drawn += 1
                        case .rejected: rejected += 1
                        case .noDisplay: noDisplay += 1
                        }
                    }
                }
                let summary = XCTAttachment(string: "\(drawn) drawn, \(rejected) parse errors, \(noDisplay) without display")
                summary.name = "SwiftMath \(family), seed \(seedText)"
                summary.lifetime = .keepAlways
                add(summary)
            }
        }
        try FileManager.default.removeItem(at: checkpoint)
    }

    func testClosingBraceInsideOptionalArgument() {
        let cases = [
            #"\arg{\sqrt[}\boxed\left>\ \checkmark\varsupsetneqq\scriptscriptstyle\N$\ker\csc{"#,
            #"\sqrt[}"#,
            #"\xrightarrow[}"#,
            #"x&\sqrt[}"#,
        ]
        for latex in cases {
            var error: NSError?
            XCTAssertNil(MTMathListBuilder.build(fromString: latex, error: &error), latex)
            XCTAssertEqual(error?.domain, MTParseError, latex)
            XCTAssertEqual(error?.code, MTParseErrors.characterNotFound.rawValue, latex)
            var image = MathImage(latex: latex, fontSize: 20, textColor: .black)
            let result = image.asImage()
            XCTAssertNil(result.1, latex)
            XCTAssertEqual(result.0?.code, MTParseErrors.characterNotFound.rawValue, latex)
        }
    }

    func testEmptyArgumentsPreserveRendering() throws {
        let cases = [
            (#"\sqrt\displaystyle"#, #"\sqrt{}"#),
            (#"\sqrt\textstyle"#, #"\sqrt{}"#),
            (#"\sqrt\color{red}"#, #"\sqrt{}"#),
            (#"\sqrt\textcolor{}"#, #"\sqrt{}"#),
            (#"pt\sqrt\displaystyle"#, #"pt\sqrt{}"#),
            (#"\sqrt\color{red}\displaystyle\over\frac"#, #"\sqrt{}\over\frac"#),
            (#"\overline\scriptstyle"#, #"\overline{}"#),
            (#"\overline\scriptstyle\\$"#, #"\overline{}\\$"#),
            (#"\overline\displaystyle\vec1[-$"#, #"\overline{}\vec1[-$"#),
            (#"\displaystyle\underline\displaystyle\color{red}"#, #"\displaystyle\underline{}\color{red}"#),
            (#"\underline\displaystyle"#, #"\underline{}"#),
            (#"\left(\displaystyle\right)"#, #"\left(\right)"#),
            (#"\sqrt[\scriptstyle]x"#, #"\sqrt[]x"#),
            (#"\sum_\displaystyle"#, #"\sum_{}"#),
            (#"\sum^\displaystyle"#, #"\sum^{}"#),
            (#"\sum_\displaystyle^\textstyle"#, #"\sum_{}^{}"#),
            (#"x\textcolor{}{}"#, "x"),
            (#"x1\textcolor{}"#, "x1"),
        ]
        let font = MathFont.latinModernFont.mtfont(size: 20)
        try withBitmap { bitmap in
            func pixels(_ display: MTMathListDisplay) throws -> Data {
                bitmap.clear(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
                draw(display, in: bitmap)
                return Data(bytes: try XCTUnwrap(bitmap.data), count: bitmap.bytesPerRow * bitmap.height)
            }
            for (latex, reference) in cases {
                var error: NSError?
                let list = try XCTUnwrap(MTMathListBuilder.build(fromString: latex, error: &error), latex)
                let empty = try XCTUnwrap(MTMathListBuilder.build(fromString: reference, error: &error), reference)
                for style in [MTLineStyle.display, .text] {
                    let actual = try XCTUnwrap(MTTypesetter.createLineForMathList(list, font: font, style: style), latex)
                    let expected = try XCTUnwrap(MTTypesetter.createLineForMathList(empty, font: font, style: style), reference)
                    XCTAssertEqual(actual.width, expected.width, latex)
                    XCTAssertEqual(actual.ascent, expected.ascent, latex)
                    XCTAssertEqual(actual.descent, expected.descent, latex)
                    XCTAssertEqual(try pixels(actual), try pixels(expected), latex)
                }
                var image = MathImage(latex: latex, fontSize: 20, textColor: .black)
                XCTAssertNotNil(image.asImage().1, latex)
            }
        }
    }
}
