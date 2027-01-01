//
//  Created by Mike Griebling on 2022-12-31.
//  Translated from an Objective-C implementation by Kostub Deshmukh.
//
//  This software may be modified and distributed under the terms of the
//  MIT license. See the LICENSE file for details.
//

import Foundation

/** `MTMathListBuilder` is a class for parsing LaTeX into an `MTMathList` that
 can be rendered and processed mathematically.
 */
struct MTEnvProperties {
    var envName: String?
    var ended: Bool
    var numRows: Int
    var alignment: MTColumnAlignment?  // Optional alignment for starred matrix environments

    init(name: String?, alignment: MTColumnAlignment? = nil) {
        self.envName = name
        self.numRows = 0
        self.ended = false
        self.alignment = alignment
    }
}

/**
 The error encountered when parsing a LaTeX string.
 
 The `code` in the `NSError` is one of the following indicating why the LaTeX string
 could not be parsed.
 */
enum MTParseErrors:Int {
    /// The braces { } do not match.
    case mismatchBraces = 1
    /// A command in the string is not recognized.
    case invalidCommand
    /// An expected character such as ] was not found.
    case characterNotFound
    /// The \left or \right command was not followed by a delimiter.
    case missingDelimiter
    /// The delimiter following \left or \right was not a valid delimiter.
    case invalidDelimiter
    /// There is no \right corresponding to the \left command.
    case missingRight
    /// There is no \left corresponding to the \right command.
    case missingLeft
    /// The environment given to the \begin command is not recognized
    case invalidEnv
    /// A command is used which is only valid inside a \begin,\end environment
    case missingEnv
    /// There is no \begin corresponding to the \end command.
    case missingBegin
    /// There is no \end corresponding to the \begin command.
    case missingEnd
    /// The number of columns do not match the environment
    case invalidNumColumns
    /// Internal error, due to a programming mistake.
    case internalError
    /// Limit control applied incorrectly
    case invalidLimits
}

let MTParseError = "ParseError"

/** `MTMathListBuilder` is a class for parsing LaTeX into an `MTMathList` that
 can be rendered and processed mathematically.
 */
public struct MTMathListBuilder {
    /// The math mode determines rendering style (inline vs display)
    enum MathMode {
        /// Display style - larger operators, limits above/below (e.g., $$...$$, \[...\])
        case display
        /// Inline/text style - compact operators, limits to the side (e.g., $...$, \(...\))
        case inline

        /// Convert MathMode to MTLineStyle for rendering
        func toLineStyle() -> MTLineStyle {
            switch self {
            case .display:
                return .display
            case .inline:
                return .text
            }
        }
    }

    var string: String
    var currentCharIndex: String.Index
    var currentInnerAtom: MTInner?
    var currentEnv: MTEnvProperties?
    var currentFontStyle:MTFontStyle
    var spacesAllowed:Bool
    var mathMode: MathMode = .display
    /// Size in effect (\large and the like), relative to \normalsize
    var currentSize: CGFloat = 1
    /// Size of the list being built: the size in effect where it started, which its font will have
    var listSize: CGFloat = 1
    /// True while reading a group or a font argument whose atoms go into the enclosing list
    var buildsIntoEnclosingList = false

    /** Contains any error that occurred during parsing. */
    var error:NSError?
    
    // MARK: - Character-handling routines
    
    var hasCharacters: Bool { currentCharIndex < string.endIndex }
    
    // gets the next character and increments the index
    mutating func getNextCharacter() -> Character {
        assert(self.hasCharacters, "Retrieving character at index \(self.currentCharIndex) beyond length \(self.string.count)")
        let ch = string[currentCharIndex]
        currentCharIndex = string.index(after: currentCharIndex)
        return ch
    }
    
    mutating func unlookCharacter() {
        assert(currentCharIndex > string.startIndex, "Unlooking when at the first character.")
        if currentCharIndex > string.startIndex {
            currentCharIndex = string.index(before: currentCharIndex)
        }
    }

    // Peek at next command without consuming it (for \not lookahead)
    /// Reads the next character if \not can negate it (\not=, \not<, \not>) and returns the negated symbol;
    /// otherwise leaves the input as it was.
    mutating func readNegatableCharacter() -> String? {
        let savedIndex = currentCharIndex
        skipSpaces()
        if hasCharacters, let negated = Self.notCombinations[String(getNextCharacter())] {
            return negated
        }
        currentCharIndex = savedIndex
        return nil
    }

    mutating func peekNextCommand() -> String {
        let savedIndex = currentCharIndex
        skipSpaces()

        guard hasCharacters else {
            currentCharIndex = savedIndex
            return ""
        }

        let char = getNextCharacter()
        let command: String

        if char == "\\" {
            command = readCommand()
        } else {
            command = ""
        }

        // Restore position
        currentCharIndex = savedIndex
        return command
    }

    // Consume the next command (after peeking)
    mutating func consumeNextCommand() {
        skipSpaces()

        guard hasCharacters else { return }

        let char = getNextCharacter()
        if char == "\\" {
            _ = readCommand()
        }
    }


    
    mutating func expectCharacter(_ ch: Character) -> Bool {
        MTAssertNotSpace(ch)
        self.skipSpaces()
        
        if self.hasCharacters {
            let nextChar = self.getNextCharacter()
            MTAssertNotSpace(nextChar)
            if nextChar == ch {
                return true
            } else {
                self.unlookCharacter()
                return false
            }
        }
        return false
    }
    
    public static let spaceToCommands: [CGFloat: String] = [
        3 : ",",
        4 : ">",
        5 : ";",
        9 : "enspace",
        (-3) : "!",
        18 : "quad",
        36 : "qquad",
    ]
    
    /// The arrows stretched under their argument, by command; the arrow over it is an accent (`\overrightarrow`)
    static let underArrowCommands: [String: MTExtensibleArrow] = [
        "underrightarrow": .right,
        "underleftarrow": .left,
        "underleftrightarrow": .leftRight,
    ]

    public static let styleToCommands: [MTLineStyle: String] = [
        .display: "displaystyle",
        .text: "textstyle",
        .script: "scriptstyle",
        .scriptOfScript: "scriptscriptstyle"
    ]
    
    public static let sizeToCommands: [CGFloat: String] = [
        0.5 : "tiny",
        0.7 : "scriptsize",
        0.8 : "footnotesize",
        0.9 : "small",
        1 : "normalsize",
        1.2 : "large",
        1.44 : "Large",
        1.728 : "LARGE",
        2.074 : "huge",
        2.488 : "Huge",
    ]

    // Comprehensive mapping of \not command combinations to Unicode negated symbols
    public static let notCombinations: [String: String] = [
        // Primary targets (user requested)
        "equiv": "\u{2262}",    // ≢ Not equivalent
        "subset": "\u{2284}",   // ⊄ Not subset
        "in": "\u{2209}",       // ∉ Not element of

        // Additional standard negations
        "sim": "\u{2241}",      // ≁ Not similar
        "approx": "\u{2249}",   // ≉ Not approximately equal
        "cong": "\u{2247}",     // ≇ Not congruent
        "parallel": "\u{2226}", // ∦ Not parallel
        "subseteq": "\u{2288}", // ⊈ Not subset or equal
        "supset": "\u{2285}",   // ⊅ Not superset
        "supseteq": "\u{2289}", // ⊉ Not superset or equal
        "=": "\u{2260}",        // ≠ Not equal (alternative to \neq)
        "<": "\u{226E}",        // ≮
        ">": "\u{226F}",        // ≯
        "leq": "\u{2270}",      // ≰
        "le": "\u{2270}",
        "geq": "\u{2271}",      // ≱
        "ge": "\u{2271}",
        "ni": "\u{220C}",       // ∌
        "mid": "\u{2224}",      // ∤
    ]

    /// Commands that stand for a single ASCII character. They are not symbols, because a symbol
    /// with the same nucleus would also make the character itself serialize as the command
    /// (`<` as `\lt`).
    public static let characterCommands: [String: Character] = [
        "lt": "<",
        "gt": ">",
        "lbrack": "[",
        "rbrack": "]",
        "slash": "/",
    ]

    /// Constants, differentials and capital Greek letters that MathLive writes as commands. Each is
    /// the letter set upright, like `\mathrm{d}` (ISO 80000-2).
    public static let uprightLetterCommands: [String: Character] = [
        "differentialD": "d",
        "capitalDifferentialD": "D",
        "exponentialE": "e",
        "imaginaryI": "i",
        "imaginaryJ": "j",
        // Capital Greek letters that look like Latin ones
        "Alpha": "A",
        "Beta": "B",
        "Epsilon": "E",
        "Zeta": "Z",
        "Eta": "H",
        "Iota": "I",
        "Kappa": "K",
        "Mu": "M",
        "Nu": "N",
        "Omicron": "O",
        "Rho": "P",
        "Tau": "T",
        "Chi": "X",
    ]

    /// Delimiter sizing commands with their size multipliers (relative to font size).
    /// Values based on standard TeX: at 10pt, \big=8.5pt, \Big=11.5pt, \bigg=14.5pt, \Bigg=17.5pt
    /// These translate to approximately 0.85x, 1.15x, 1.45x, 1.75x of font size.
    /// We use slightly larger values to ensure visible size differences.
    public static let delimiterSizeCommands: [String: CGFloat] = [
        // Basic sizing commands
        "big": 1.0,
        "Big": 1.4,
        "bigg": 1.8,
        "Bigg": 2.2,
        // Left variants (same sizes, just semantic distinction in LaTeX)
        "bigl": 1.0,
        "Bigl": 1.4,
        "biggl": 1.8,
        "Biggl": 2.2,
        // Right variants
        "bigr": 1.0,
        "Bigr": 1.4,
        "biggr": 1.8,
        "Biggr": 2.2,
        // Middle variants (used between delimiters)
        "bigm": 1.0,
        "Bigm": 1.4,
        "biggm": 1.8,
        "Biggm": 2.2,
    ]

    /// The TeX atom-class commands with the class each gives its argument for spacing
    public static let atomClassCommands: [String: MTMathAtomType] = [
        "mathord": .ordinary,
        "mathop": .largeOperator,
        "mathbin": .binaryOperator,
        "mathrel": .relation,
        "mathopen": .open,
        "mathclose": .close,
        "mathpunct": .punctuation,
        "mathinner": .inner,
    ]

    /// Whether the atom is a plain symbol whose class can be changed by retyping it
    static func isRetypable(_ atom: MTMathAtom) -> Bool {
        Swift.type(of: atom) == MTMathAtom.self
            && [.ordinary, .binaryOperator, .unaryOperator, .relation, .open, .close, .punctuation].contains(atom.type)
    }

    /// The LaTeX for a symbol whose own class is `symbolType`, given the class the atom has (\mathbin{|}
    /// for a | that is a binary operator); a command that already has that class (\lvert) is used instead
    static func classed(_ symbol: String, symbolType: MTMathAtomType?, for atom: MTMathAtom) -> String {
        guard let symbolType, symbolType != atom.type, isRetypable(atom), atom.type != .unaryOperator,
              let command = atomClassCommands.first(where: { $0.value == atom.type })?.key else {
            return symbol
        }
        let sameClass = MTMathAtomFactory.supportedLatexSymbols.filter { $0.value.nucleus == atom.nucleus && $0.value.type == atom.type }
        if let name = sameClass.keys.min(by: { ($0.count, $0) < ($1.count, $1) }) {
            return "\\\(name) "
        }
        return "\\\(command){\(symbol.trimmingCharacters(in: .whitespaces))}"
    }

    /// Commands that are a blackboard bold letter: \R is \mathbb{R}
    static let blackboardLetterCommands: Set<String> = ["C", "N", "Q", "R", "Z"]

    init(string: String) {
        self.error = nil
        self.string = string
        self.currentCharIndex = string.startIndex
        self.currentFontStyle = .defaultStyle
        self.spacesAllowed = false
    }

    // MARK: - Delimiter Detection

    /// Detects and strips LaTeX math delimiters from the input string.
    /// Returns the cleaned content and the detected math mode.
    /// Supports: $...$ \(...\) $$...$$ \[...\] and environments
    func detectAndStripDelimiters(from str: String) -> (String, MathMode) {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check display delimiters first (more specific patterns)

        // \[...\] - LaTeX display math
        if trimmed.hasPrefix("\\[") && trimmed.hasSuffix("\\]") && trimmed.count > 4 {
            let content = String(trimmed.dropFirst(2).dropLast(2))
            return (content, .display)
        }

        // $$...$$ - TeX display math (check before single $)
        if trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$") && trimmed.count > 4 {
            let content = String(trimmed.dropFirst(2).dropLast(2))
            return (content, .display)
        }

        // Check inline delimiters

        // \(...\) - LaTeX inline math
        if trimmed.hasPrefix("\\(") && trimmed.hasSuffix("\\)") && trimmed.count > 4 {
            let content = String(trimmed.dropFirst(2).dropLast(2))
            return (content, .inline)
        }

        // $...$ - TeX inline math (must check after $$)
        if trimmed.hasPrefix("$") && trimmed.hasSuffix("$") && trimmed.count > 2 && !trimmed.hasPrefix("$$") {
            let content = String(trimmed.dropFirst(1).dropLast(1))
            return (content, .inline)
        }

        // Check if it's an environment (\begin{...}\end{...})
        // These are handled by existing logic and are display mode by default
        if trimmed.hasPrefix("\\begin{") {
            return (str, .display)
        }

        // No delimiters found - default to display mode (current behavior for backward compatibility)
        return (str, .display)
    }

    // MARK: - MTMathList builder functions

    /// Builds a mathlist from the internal `string`. Returns nil if there is an error.
    public mutating func build() -> MTMathList? {
        // Detect and strip delimiters, updating the string and mode
        let (cleanedString, mode) = detectAndStripDelimiters(from: self.string)
        self.string = cleanedString
        self.currentCharIndex = cleanedString.startIndex
        self.mathMode = mode

        // If inline mode, we could optionally prepend a \textstyle command
        // to force inline rendering of operators. For now, just track the mode.

        let list = self.buildInternal(false)
        if self.hasCharacters && error == nil {
            self.setError(.mismatchBraces, message: "Mismatched braces: \(self.string)")
            return nil
        }
        if error != nil {
            return nil
        }

        // Note: For inline mode, we insert \textstyle to match LaTeX behavior.
        // However, fractionStyle() has been modified to keep fractions at the
        // same font size in both display and text modes (not one level smaller).
        // Large operators show limits above/below in text style due to the updated
        // condition in makeLargeOp() that checks both .display and .text styles.
        if mode == .inline && list != nil && !list!.atoms.isEmpty {
            // Prepend \textstyle to force inline rendering
            let styleAtom = MTMathStyle(style: .text)
            list!.atoms.insert(styleAtom, at: 0)
        }

        return list
    }
    
    /** Construct a math list from a given string. If there is parse error, returns
     nil. To retrieve the error use the function `MTMathListBuilder.build(fromString:error:)`.
     */
    public static func build(fromString string: String) -> MTMathList? {
        var builder = MTMathListBuilder(string: string)
        return builder.build()
    }
    
    /** Construct a math list from a given string. If there is an error while
     constructing the string, this returns nil. The error is returned in the
     `error` parameter.
     */
    public static func build(fromString string: String, error:inout NSError?) -> MTMathList? {
        var builder = MTMathListBuilder(string: string)
        let output = builder.build()
        if builder.error != nil {
            error = builder.error
            return nil
        }
        return output
    }

    /** Construct a math list from a given string and return the detected style.
     This method detects LaTeX delimiters like \[...\], $$...$$, $...$, \(...\)
     and returns the appropriate rendering style (.display or .text).

     If there is a parse error, returns nil for the MathList.

     - Parameter string: The LaTeX string to parse
     - Returns: A tuple containing the parsed MathList and the detected MTLineStyle
     */
    public static func buildWithStyle(fromString string: String) -> (mathList: MTMathList?, style: MTLineStyle) {
        var builder = MTMathListBuilder(string: string)
        let mathList = builder.build()
        let style = builder.mathMode.toLineStyle()
        return (mathList, style)
    }

    /** Construct a math list from a given string and return the detected style.
     This method detects LaTeX delimiters like \[...\], $$...$$, $...$, \(...\)
     and returns the appropriate rendering style (.display or .text).

     If there is an error while constructing the string, this returns nil for the MathList.
     The error is returned in the `error` parameter.

     - Parameters:
        - string: The LaTeX string to parse
        - error: An inout parameter that will contain any parse error
     - Returns: A tuple containing the parsed MathList and the detected MTLineStyle
     */
    public static func buildWithStyle(fromString string: String, error: inout NSError?) -> (mathList: MTMathList?, style: MTLineStyle) {
        var builder = MTMathListBuilder(string: string)
        let output = builder.build()
        let style = builder.mathMode.toLineStyle()
        if builder.error != nil {
            error = builder.error
            return (nil, style)
        }
        return (output, style)
    }
    
    public mutating func buildInternal(_ oneCharOnly: Bool) -> MTMathList? {
        self.buildInternal(oneCharOnly, stopChar: nil)
    }
    
    public mutating func buildInternal(_ oneCharOnly: Bool, stopChar stop: Character?) -> MTMathList? {
        let list = MTMathList()
        assert(!(oneCharOnly && stop != nil), "Cannot set both oneCharOnly and stopChar.")
        var oneCharOnly = oneCharOnly, stop = stop
        // A font switch such as \em lasts until the end of the group being built.
        let groupFontStyle = currentFontStyle
        defer { currentFontStyle = groupFontStyle }
        var prevAtom: MTMathAtom? = nil
        // A size command applies to the rest of its group or argument, and a list that is not
        // laid out in the enclosing one (a numerator, a script) has the size in effect where it starts
        let sizeBefore = currentSize
        let listSizeBefore = listSize
        if !buildsIntoEnclosingList {
            listSize = currentSize
        }
        buildsIntoEnclosingList = false
        defer {
            currentSize = sizeBefore
            listSize = listSizeBefore
        }
        while self.hasCharacters {
            if error != nil { return nil } // If there is an error thus far then bail out.
            
            var atom: MTMathAtom? = nil
            let char = self.getNextCharacter()
            
            if oneCharOnly {
                if char == "^" || char == "}" || char == "_" || char == "&" {
                    // this is not the character we are looking for.
                    // They are meant for the caller to look at.
                    self.unlookCharacter()
                    return list
                }
            }
            // If there is a stop character, keep scanning 'til we find it
            if stop != nil && char == stop! {
                return list
            }
            
            if char == "^" {
                assert(!oneCharOnly, "This should have been handled before")
                if (prevAtom == nil || prevAtom!.superScript != nil || !prevAtom!.isScriptAllowed() || Self.scriptsAreArguments(of: prevAtom!)) {
                    // If there is no previous atom, or if it already has a superscript
                    // or if scripts are not allowed for it, then add an empty node.
                    prevAtom = MTMathAtom(type: .ordinary, value: "")
                    list.add(prevAtom!)
                }
                // this is a superscript for the previous atom
                // note: if the next char is the stopChar it will be consumed by the ^ and so it doesn't count as stop
                prevAtom!.superScript = self.buildInternal(true)
                continue
            } else if char == "_" {
                assert(!oneCharOnly, "This should have been handled before")
                if (prevAtom == nil || prevAtom!.subScript != nil || !prevAtom!.isScriptAllowed() || Self.scriptsAreArguments(of: prevAtom!)) {
                    // If there is no previous atom, or if it already has a subcript
                    // or if scripts are not allowed for it, then add an empty node.
                    prevAtom = MTMathAtom(type: .ordinary, value: "")
                    list.add(prevAtom!)
                }
                // this is a subscript for the previous atom
                // note: if the next char is the stopChar it will be consumed by the _ and so it doesn't count as stop
                prevAtom!.subScript = self.buildInternal(true)
                continue
            } else if char == "'" && !spacesAllowed {
                // In math mode ' is a prime, which TeX reads as ^{\prime}
                let primes = self.readPrimes(withExponent: !oneCharOnly)
                if oneCharOnly {
                    return primes
                }
                if (prevAtom == nil || prevAtom!.superScript != nil || !prevAtom!.isScriptAllowed() || Self.scriptsAreArguments(of: prevAtom!)) {
                    // Same as for ^ above
                    prevAtom = MTMathAtom(type: .ordinary, value: "")
                    list.add(prevAtom!)
                }
                prevAtom!.superScript = primes
                continue
            } else if char == "{" {
                if oneCharOnly {
                    // An argument in braces is all of this list, up to the closing brace. It is read here and
                    // not in another call because arguments can be nested deeply, and every call takes stack.
                    oneCharOnly = false
                    stop = "}"
                    continue
                }
                // this puts us in a recursive routine, and sets oneCharOnly to false and no stop character
                buildsIntoEnclosingList = true
                if let subList = self.buildInternal(false, stopChar: "}") {
                    prevAtom = Self.lastAtom(of: subList) ?? prevAtom
                    list.append(subList)
                    self.restoreSize(after: subList, in: list)
                }
                continue
            } else if char == "}" {
                assert(!oneCharOnly, "This should have been handled before")
                if let stop {
                    // A matching brace already returned above. This argument still needs its terminator.
                    self.setError(.characterNotFound, message: "Expected character not found: \(stop)")
                    return nil
                }
                // Special case: } terminates implicit table (envName == nil) created by \\
                // This happens when \\ is used inside braces: \substack{a \\ b}
                if self.currentEnv != nil && self.currentEnv!.envName == nil {
                    // Mark environment as ended, don't consume the }
                    self.currentEnv!.ended = true
                    return list
                }
                // We encountered a closing brace when there is no stop set, that means there was no
                // corresponding opening brace.
                self.setError(.mismatchBraces, message:"Mismatched braces.")
                return nil
            } else if char == "\\" {
                let command = readCommand()
                let done = stopCommand(command, list:list, stopChar:stop)
                if done != nil {
                    return done
                } else if error != nil {
                    return nil
                }
                if self.applyModifier(command, atom:prevAtom) {
                    continue
                }
                if self.applyFontSwitch(command) {
                    continue
                }
                
                if let fontStyle = MTMathAtomFactory.fontStyleWithName(command) {
                    let oldSpacesAllowed = spacesAllowed
                    // Text commands (\text, \textrm, \textbf, \textit, \textsf, \texttt, \mbox, \emph) typeset
                    // their argument as text, which keeps spaces without escaping.
                    spacesAllowed = command.hasPrefix("text") || command == "mbox" || command == "emph"
                    let oldFontStyle = currentFontStyle
                    currentFontStyle = fontStyle
                    buildsIntoEnclosingList = true
                    if let sublist = self.buildInternal(true) {
                        // Restore the font style.
                        currentFontStyle = oldFontStyle
                        spacesAllowed = oldSpacesAllowed
                        
                        prevAtom = Self.lastAtom(of: sublist) ?? prevAtom
                        list.append(sublist)
                        self.restoreSize(after: sublist, in: list)
                        if oneCharOnly {
                            return list
                        }
                    }
                    continue
                }
                if let letter = Self.uprightLetterCommands[command], let upright = MTMathAtomFactory.atom(forCharacter: letter) {
                    // Upright, as \mathrm{d} would be, unless a font command around it already sets a style
                    // (so \mathbf{\Alpha} stays bold).
                    upright.fontStyle = currentFontStyle == .defaultStyle ? .roman : currentFontStyle
                    list.add(upright)
                    prevAtom = upright
                    if oneCharOnly {
                        return list
                    }
                    continue
                }
                if Self.blackboardLetterCommands.contains(command) && MTMathAtomFactory.atom(forLatexSymbol: command) == nil {
                    // \C, \N, \Q, \R and \Z (texvc, as in MathLive and MediaWiki) are \mathbb{C}, \mathbb{N}, ...
                    let letter = MTMathAtomFactory.atom(forCharacter: Character(command))!
                    letter.fontStyle = .blackboard
                    list.add(letter)
                    prevAtom = letter
                    if oneCharOnly {
                        return list
                    }
                    continue
                }
                atom = self.atomForCommand(command)
                if atom == nil {
                    // this was an unknown command,
                    // we flag an error and return
                    // (note setError will not set the error if there is already one, so we flag internal error
                    // in the odd case that an _error is not set.
                    self.setError(.internalError, message:"Internal error")
                    return nil
                }
            } else if char == "&" {
                // used for column separation in tables
                assert(!oneCharOnly, "This should have been handled before")
                if self.currentEnv != nil {
                    return list
                } else {
                    // Create a new table with the current list and a default env
                    if let table = self.buildTable(env: nil, firstList: list, isRow: false) {
                        return MTMathList(atom: table)
                    } else {
                        return nil
                    }
                }
            } else if spacesAllowed && char == " " {
                // If spaces are allowed then spaces do not need escaping with a \ before being used.
                atom = MTMathAtomFactory.atom(forLatexSymbol: " ")
            } else {
                atom = MTMathAtomFactory.atom(forCharacter: char)
                if atom == nil {
                    // Not an ASCII math character. Unicode symbols map to their commands in math mode
                    // (× is \times, ≤ is \leq, α is \alpha) and any other visible character (Chinese,
                    // Japanese, Korean, emoji, full-width punctuation, ...) is kept as an ordinary atom
                    // drawn with the fallback font, in math mode as well as in text commands.
                    // Dropping these silently changed the meaning: "36÷5" rendered as "365".
                    atom = MTMathAtomFactory.atom(forUnicodeCharacter: char, inTextMode: spacesAllowed)
                    if atom == nil {
                        // ASCII control characters, whitespace in math mode, invisible format characters
                        continue
                    }
                }
            }
            
            assert(atom != nil, "Atom shouldn't be nil")
            atom?.fontStyle = currentFontStyle
            // If this is an accent atom (e.g., from an accented character like "é"),
            // propagate the font style to the inner list atoms that don't already have
            // an explicit font style. This handles Unicode accented characters which are
            // converted to accents by atom(fromAccentedCharacter:) without font style context.
            // We only set font style on atoms with .defaultStyle to avoid overriding
            // explicit font style commands like \textbf inside accents.
            if let accent = atom as? MTAccent, let innerList = accent.innerList {
                for innerAtom in innerList.atoms {
                    if innerAtom.fontStyle == .defaultStyle {
                        innerAtom.fontStyle = currentFontStyle
                    }
                }
            }
            if let size = atom as? MTMathSize {
                // The typesetter scales the font of the list, which already has the size the list started with
                size.scale = size.size / listSize
                currentSize = size.size
                // Spaces after a command are skipped, also in text (\text{\Huge A})
                while spacesAllowed && self.hasCharacters {
                    if self.getNextCharacter() != " " {
                        self.unlookCharacter()
                        break
                    }
                }
                list.add(size)
                // A script after the size command belongs to the atom before it
                if oneCharOnly {
                    return list
                }
                continue
            }
            list.add(atom)
            prevAtom = atom
            
            if oneCharOnly {
                return list
            }
        }
        if stop != nil {
            if stop == "}" {
                // We did not find a corresponding closing brace.
                self.setError(.mismatchBraces, message:"Missing closing brace")
            } else {
                // we never found our stop character
                let errorMessage = "Expected character not found: \(stop!)"
                self.setError(.characterNotFound, message:errorMessage)
            }
        }
        return list
    }
    
    
    // MARK: - MTMathList to LaTeX conversion
    
    /// This converts the MTMathList to LaTeX.
    public static func mathListToString(_ ml: MTMathList?) -> String {
        var str = ""
        var currentfontStyle = MTFontStyle.defaultStyle
        if let atomList = ml {
            for atom in atomList.atoms {
                if currentfontStyle != atom.fontStyle {
                    if currentfontStyle != .defaultStyle {
                        str += "}"
                    }
                    if atom.fontStyle != .defaultStyle {
                        let fontStyleName = MTMathAtomFactory.fontNameForStyle(atom.fontStyle)
                        str += "\\\(fontStyleName){"
                    }
                    currentfontStyle = atom.fontStyle
                }
                if atom.type == .fraction {
                    if let frac = atom as? MTFraction {
                        if frac.isContinuedFraction {
                            // Generate \cfrac with optional alignment
                            if frac.alignment != "c" {
                                str += "\\cfrac[\(frac.alignment)]{\(mathListToString(frac.numerator!))}{\(mathListToString(frac.denominator!))}"
                            } else {
                                str += "\\cfrac{\(mathListToString(frac.numerator!))}{\(mathListToString(frac.denominator!))}"
                            }
                        } else if frac.hasRule {
                            str += "\\frac{\(mathListToString(frac.numerator!))}{\(mathListToString(frac.denominator!))}"
                        } else {
                            let command: String
                            if frac.leftDelimiter.isEmpty && frac.rightDelimiter.isEmpty {
                                command = "atop"
                            } else if frac.leftDelimiter == "(" && frac.rightDelimiter == ")" {
                                command = "choose"
                            } else if frac.leftDelimiter == "{" && frac.rightDelimiter == "}" {
                                command = "brace"
                            } else if frac.leftDelimiter == "[" && frac.rightDelimiter == "]" {
                                command = "brack"
                            } else {
                                command = "atopwithdelims\(frac.leftDelimiter)\(frac.rightDelimiter)"
                            }
                            str += "{\(mathListToString(frac.numerator!)) \\\(command) \(mathListToString(frac.denominator!))}"
                        }
                    }
                } else if atom.type == .radical {
                    str += "\\sqrt"
                    if let rad = atom as? MTRadical {
                        if rad.degree != nil {
                            str += "[\(mathListToString(rad.degree!))]"
                        }
                        str += "{\(mathListToString(rad.radicand!))}"
                    }
                } else if atom.type == .inner {
                    if let inner = atom as? MTInner {
                        if let table = Self.casesTable(of: inner) {
                            // The brace and the space around the table are added by the parser
                            str += mathListToString(MTMathList(atoms: [table]))
                        } else if inner.leftBoundary != nil || inner.rightBoundary != nil {
                            if inner.leftBoundary != nil {
                                str += "\\left\(delimToString(delim: inner.leftBoundary!)) "
                            } else {
                                str += "\\left. "
                            }
                            
                            str += mathListToString(inner.innerList!)
                            
                            if inner.rightBoundary != nil {
                                str += "\\right\(delimToString(delim: inner.rightBoundary!)) "
                            } else {
                                str += "\\right. "
                            }
                        } else if let atomClass = inner.atomClass,
                                  let command = Self.atomClassCommands.first(where: { $0.value == atomClass })?.key {
                            str += "\\\(command){\(mathListToString(inner.innerList!))}"
                        } else {
                            str += "{\(mathListToString(inner.innerList!))}"
                        }
                    }
                } else if atom.type == .table {
                    if let table = atom as? MTMathTable {
                        if !table.environment.isEmpty {
                            str += "\\begin{\(table.environment)}"
                        }
                        
                        for i in 0..<table.numRows {
                            let row = table.cells[i]
                            for j in 0..<row.count {
                                // Leave out the atoms the parser added, without removing them from the table
                                var cellAtoms = row[j].atoms
                                if table.environment == "matrix" || Self.casesEnvironments.contains(table.environment) {
                                    if cellAtoms.count >= 1 && cellAtoms[0].type == .style {
                                        // skip the style atom
                                        cellAtoms.removeFirst()
                                    }
                                }
                                if table.environment == "eqalign" || table.environment == "aligned" || table.environment == "split" {
                                    if j == 1 && cellAtoms.count >= 1 && cellAtoms[0].type == .ordinary && cellAtoms[0].nucleus.count == 0 {
                                        // skip the empty nucleus added for spacing
                                        cellAtoms.removeFirst()
                                    }
                                }
                                str += mathListToString(MTMathList(atoms: cellAtoms))
                                if j < row.count - 1 {
                                    str += "&"
                                }
                            }
                            if i < table.numRows - 1 {
                                str += "\\\\ "
                            }
                        }
                        if !table.environment.isEmpty {
                            str += "\\end{\(table.environment)}"
                        }
                    }
                } else if atom.type == .overline {
                    if let overline = atom as? MTOverLine {
                        let inner = mathListToString(overline.innerList ?? MTMathList())
                        switch overline.decoration {
                        case .line: str += "\\overline{\(inner)}"
                        case .brace: str += "\\overbrace{\(inner)}"
                        case .stretchedArrow(let arrow):
                            // Not made by the parser: \overrightarrow and the like parse back as an MTAccent
                            str += Self.stretchedArrowToString(arrow, inner: inner, over: true)
                        case .segment: str += "\\overlinesegment{\(inner)}"
                        case .group: str += "\\overgroup{\(inner)}"
                        case .nothing: str += "\\overset{\(mathListToString(overline.superScript ?? MTMathList()))}{\(inner)}"
                        case .arrow(let arrow):
                            str += "\\\(arrow.rawValue)"
                            if let below = overline.subScript { str += "[\(mathListToString(below))]" }
                            str += "{\(mathListToString(overline.superScript ?? MTMathList()))}"
                        }
                    }
                } else if atom.type == .underline {
                    if let underline = atom as? MTUnderLine {
                        let inner = mathListToString(underline.innerList ?? MTMathList())
                        switch underline.decoration {
                        case .line, .arrow: str += "\\underline{\(inner)}"
                        case .brace: str += "\\underbrace{\(inner)}"
                        case .stretchedArrow(let arrow):
                            str += Self.stretchedArrowToString(arrow, inner: inner, over: false)
                        case .segment: str += "\\underlinesegment{\(inner)}"
                        case .group: str += "\\undergroup{\(inner)}"
                        case .nothing: str += "\\underset{\(mathListToString(underline.subScript ?? MTMathList()))}{\(inner)}"
                        }
                    }
                } else if atom.type == .color {
                    if let color = atom as? MTMathColor {
                        str += "\\color{\(color.colorString)}{\(mathListToString(color.innerList ?? MTMathList()))}"
                    }
                } else if atom.type == .textcolor {
                    if let color = atom as? MTMathTextColor {
                        str += "\\textcolor{\(color.colorString)}{\(mathListToString(color.innerList ?? MTMathList()))}"
                    }
                } else if atom.type == .colorBox {
                    if let box = atom as? MTMathColorbox {
                        str += "\\colorbox{\(box.colorString)}{\(mathListToString(box.innerList ?? MTMathList()))}"
                    }
                } else if atom.type == .boxed {
                    if let boxed = atom as? MTBoxed {
                        str += "\\boxed{\(mathListToString(boxed.innerList ?? MTMathList()))}"
                    }
                } else if atom.type == .mathChoice {
                    if let choice = atom as? MTMathChoice {
                        let lists = [choice.display, choice.text, choice.script, choice.scriptScript]
                        str += "\\mathchoice" + lists.map { "{\(mathListToString($0 ?? MTMathList()))}" }.joined()
                    }
                } else if atom.type == .enclose {
                    if let enclose = atom as? MTEnclose {
                        str += enclose.latex(withBody: mathListToString(enclose.innerList ?? MTMathList()))
                    }
                } else if atom.type == .rule {
                    str += atom.string
                } else if atom.type == .raiseBox {
                    if let box = atom as? MTRaiseBox {
                        str += box.latex(withBody: mathListToString(box.innerList ?? MTMathList()))
                    }
                } else if atom.type == .accent {
                    if let accent = atom as? MTAccent {
                        str += "\\\(MTMathAtomFactory.accentName(accent)!){\(mathListToString(accent.innerList!))}"
                    }
                } else if atom.type == .largeOperator {
                    let op = atom as! MTLargeOperator
                    let command = MTMathAtomFactory.latexSymbolName(for: atom)
                    guard command != nil else {
                        // A name with no command of its own (\operatorname, \mathop{\mathrm{argmax}})
                        str += "\\operatorname\(op.limits ? "*" : ""){\(op.nucleus)}"
                        if op.superScript != nil {
                            str += "^{\(mathListToString(op.superScript!))}"
                        }
                        if op.subScript != nil {
                            str += "_{\(mathListToString(op.subScript!))}"
                        }
                        continue
                    }
                    let originalOp = MTMathAtomFactory.atom(forLatexSymbol: command!) as! MTLargeOperator
                    str += "\\\(command!) "
                    if originalOp.limits != op.limits {
                        if op.limits {
                            str += "\\limits "
                        } else {
                            str += "\\nolimits "
                        }
                    }
                } else if atom.type == .space {
                    if let space = atom as? MTMathSpace {
                        if let command = Self.spaceToCommands[space.space] {
                            str += "\\\(command) "
                        } else {
                            str += String(format: "\\mkern%.1fmu", space.space)
                        }
                    }
                } else if atom.type == .style {
                    if let style = atom as? MTMathStyle {
                        if let command = Self.styleToCommands[style.style] {
                            str += "\\\(command) "
                        }
                    }
                } else if atom.type == .size {
                    if let size = atom as? MTMathSize {
                        // A size that has no command is written as the nearest one
                        if let command = Self.sizeToCommands[size.size] ?? Self.sizeToCommands.min(by: { abs($0.key - size.size) < abs($1.key - size.size) })?.value {
                            str += "\\\(command) "
                        }
                    }
                } else if atom.nucleus.isEmpty {
                    str += "{}"
                } else if atom.nucleus == "\u{2236}" {
                    // math colon
                    str += Self.classed(":", symbolType: .relation, for: atom)
                } else if atom.nucleus == "\u{2212}" {
                    // math minus
                    str += Self.classed("-", symbolType: .binaryOperator, for: atom)
                } else if atom.type == .punctuation && atom.nucleus == "." {
                    // \ldotp (a typed "." is a number)
                    str += "\\ldotp "
                } else {
                    let symbol: String
                    let symbolType: MTMathAtomType?
                    let command = MTMathAtomFactory.latexSymbolName(for: atom)
                    if atom.nucleus.count == 1, let ch = atom.nucleus.first, ch.isASCII,
                       MTMathAtomFactory.atom(forCharacter: ch) == nil,
                       command.flatMap({ MTMathAtomFactory.atom(forLatexSymbol: $0)?.type }) != atom.type {
                        // A TeX special character from \char ($, ^, ~, ...) with no command for it
                        symbol = "\\char\(ch.utf32Char) "
                        symbolType = nil
                    } else if let command {
                        symbol = "\\\(command) "
                        symbolType = MTMathAtomFactory.atom(forLatexSymbol: command)?.type
                    } else {
                        symbol = "\(atom.nucleus)"
                        symbolType = atom.nucleus.count == 1 ? MTMathAtomFactory.atom(forCharacter: atom.nucleus.first!)?.type : nil
                    }
                    str += Self.classed(symbol, symbolType: symbolType, for: atom)
                }
                
                // \overset, \underset and the extensible arrows wrote their scripts as arguments
                let ownsScripts = Self.scriptsAreArguments(of: atom)

                // Close the font command first: a script inside its group would be read back in its font
                if currentfontStyle != .defaultStyle && !ownsScripts && (atom.superScript != nil || atom.subScript != nil) {
                    str += "}"
                    currentfontStyle = .defaultStyle
                }

                if atom.superScript != nil && !ownsScripts {
                    str += "^{\(mathListToString(atom.superScript!))}"
                }
                
                if atom.subScript != nil && !ownsScripts {
                    str += "_{\(mathListToString(atom.subScript!))}"
                }
            }
        }
        if currentfontStyle != .defaultStyle {
            str += "}"
        }
        return str
    }
    
    /// Whether the scripts of `atom` hold its arguments: the label of `\overset`, `\underset` and `\stackrel`,
    /// and the labels of an extensible arrow. A script written after one of these is set beside it, as in LaTeX.
    static func scriptsAreArguments(of atom: MTMathAtom) -> Bool {
        let decoration = (atom as? MTOverLine)?.decoration ?? (atom as? MTUnderLine)?.decoration
        return decoration == .nothing || { if case .arrow = decoration { return true } else { return false } }()
    }

    /// `\underrightarrow{inner}` and the like; an arrow with no such command (`.doubleRight`, set through the
    /// API) is written as the extensible arrow stacked over or under the list, which keeps its kind
    static func stretchedArrowToString(_ arrow: MTExtensibleArrow, inner: String, over: Bool) -> String {
        if let command = Self.underArrowCommands.first(where: { $0.value == arrow })?.key {
            return over ? "\\over\(command.dropFirst("under".count)){\(inner)}" : "\\\(command){\(inner)}"
        }
        return "\\\(over ? "overset" : "underset"){\\\(arrow.rawValue){}}{\(inner)}"
    }

    public static func delimToString(delim: MTMathAtom) -> String {
        if let command = MTMathAtomFactory.getDelimiterName(of: delim) {
            let singleChars = [ "(", ")", "[", "]", "<", ">", "|", ".", "/"]
            if singleChars.contains(command) {
                return command
            } else if command == "||" {
                return "\\|"
            } else {
                return "\\\(command)"
            }
        }
        return ""
    }

    static let casesEnvironments: Set<String> = ["cases", "dcases", "rcases"]

    /// The table of `\begin{cases}`, `dcases` or `rcases` if `inner` is the list the parser makes for one: the
    /// table with a brace on its left and a thin space after the brace, or with both on its right for `rcases`
    static func casesTable(of inner: MTInner) -> MTMathTable? {
        guard let atoms = inner.innerList?.atoms, atoms.count == 2,
              let left = inner.leftBoundary.flatMap(MTMathAtomFactory.getDelimiterName),
              let right = inner.rightBoundary.flatMap(MTMathAtomFactory.getDelimiterName) else { return nil }
        let isRight = (left, right) == (".", "}")
        guard isRight || (left, right) == ("{", "."),
              let table = atoms[isRight ? 0 : 1] as? MTMathTable,
              let space = atoms[isRight ? 1 : 0] as? MTMathSpace, space.space == 3,
              Self.casesEnvironments.contains(table.environment),
              (table.environment == "rcases") == isRight else { return nil }
        return table
    }
    
    mutating func atomForCommand(_ command:String) -> MTMathAtom? {
        if let atom = MTMathAtomFactory.atom(forLatexSymbol: command) {
            return atom
        }
        if let character = Self.characterCommands[command] {
            return MTMathAtomFactory.atom(forCharacter: character)
        }
        // The other commands are divided over several functions. Their arguments can hold commands again, so
        // every nested level keeps one of these functions on the stack, and in a debug build one function for
        // all commands took 11 KB of it. Each returns nil if the command is not one of its own, or after an
        // error, which the functions after it keep.
        if let atom = self.atomForFractionCommand(command) { return atom }
        if let atom = self.atomForGroupCommand(command) { return atom }
        if let atom = self.atomForRadicalCommand(command) { return atom }
        if let atom = self.atomForOversetCommand(command) { return atom }
        if let atom = self.atomForBoxCommand(command) { return atom }
        if let atom = self.atomForTableOrColorCommand(command) { return atom }
        return self.atomForSymbolCommand(command)
    }

    /// Accents, fractions and binomials
    mutating func atomForFractionCommand(_ command: String) -> MTMathAtom? {
        if let accent = MTMathAtomFactory.accent(withName: command) {
            // The command is an accent
            accent.innerList = self.buildInternal(true)
            return accent;
        } else if command == "frac" {
            // A fraction command has 2 arguments
            let frac = MTFraction()
            frac.numerator = self.buildInternal(true)
            frac.denominator = self.buildInternal(true)
            return frac;
        } else if command == "cfrac" {
            // A continued fraction command with optional alignment and 2 arguments
            let frac = MTFraction()
            frac.isContinuedFraction = true

            // Parse optional alignment parameter [l], [r], [c]
            skipSpaces()
            if hasCharacters && string[currentCharIndex] == "[" {
                _ = getNextCharacter() // consume '['
                if hasCharacters {
                    let alignmentChar = getNextCharacter()
                    if alignmentChar == "l" || alignmentChar == "r" || alignmentChar == "c" {
                        frac.alignment = String(alignmentChar)
                    }
                }
                // Consume closing ']'
                if hasCharacters && string[currentCharIndex] == "]" {
                    _ = getNextCharacter()
                }
            }

            frac.numerator = self.buildInternal(true)
            frac.denominator = self.buildInternal(true)
            return frac;
        } else if command == "dfrac" {
            // Display-style fraction command has 2 arguments
            let frac = MTFraction()
            let numerator = self.buildInternal(true)
            let denominator = self.buildInternal(true)

            // Prepend \displaystyle to force display mode rendering
            let displayStyle = MTMathStyle(style: .display)
            numerator?.insert(displayStyle, at: 0)
            denominator?.insert(displayStyle, at: 0)

            frac.numerator = numerator
            frac.denominator = denominator
            return frac;
        } else if command == "tfrac" {
            // Text-style fraction command has 2 arguments
            let frac = MTFraction()
            let numerator = self.buildInternal(true)
            let denominator = self.buildInternal(true)

            // Prepend \textstyle to force text mode rendering
            let textStyle = MTMathStyle(style: .text)
            numerator?.insert(textStyle, at: 0)
            denominator?.insert(textStyle, at: 0)

            frac.numerator = numerator
            frac.denominator = denominator
            return frac;
        } else if command == "binom" || command == "tbinom" || command == "dbinom" {
            // A binom command has 2 arguments; \tbinom and \dbinom force the style of both, like \tfrac and \dfrac
            let frac = MTFraction(hasRule: false)
            frac.numerator = self.buildInternal(true)
            frac.denominator = self.buildInternal(true)
            if command != "binom" {
                let style: MTLineStyle = command == "dbinom" ? .display : .text
                frac.numerator?.insert(MTMathStyle(style: style), at: 0)
                frac.denominator?.insert(MTMathStyle(style: style), at: 0)
            }
            frac.leftDelimiter = "(";
            frac.rightDelimiter = ")";
            return frac;
        }
        return nil
    }

    /// Bra-ket notation, operator names and atom classes
    mutating func atomForGroupCommand(_ command: String) -> MTMathAtom? {
        if command == "bra" {
            // Dirac bra notation: \bra{psi} -> ⟨psi|
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "langle")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: "|")
            inner.innerList = self.buildInternal(true)
            return inner
        } else if command == "ket" {
            // Dirac ket notation: \ket{psi} -> |psi⟩
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "|")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: "rangle")
            inner.innerList = self.buildInternal(true)
            return inner
        } else if command == "braket" {
            // Dirac braket notation: \braket{phi}{psi} -> ⟨phi|psi⟩
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "langle")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: "rangle")
            // Build the inner content: phi | psi
            let phi = self.buildInternal(true)
            let psi = self.buildInternal(true)
            let content = MTMathList()
            if let phiList = phi {
                for atom in phiList.atoms {
                    content.add(atom)
                }
            }
            // Add the | separator
            content.add(MTMathAtom(type: .ordinary, value: "|"))
            if let psiList = psi {
                for atom in psiList.atoms {
                    content.add(atom)
                }
            }
            inner.innerList = content
            return inner
        } else if command == "operatorname" || command == "operatorname*" {
            // \operatorname{name} creates a custom operator with proper spacing
            // \operatorname*{name} creates an operator with limits above/below
            let hasLimits = command.hasSuffix("*")

            // Parse the operator name
            let content = self.buildInternal(true)

            // Convert the parsed content to a string
            var operatorName = ""
            if let atoms = content?.atoms {
                for atom in atoms {
                    operatorName += atom.nucleus
                }
            }

            if operatorName.isEmpty {
                let errorMessage = "Missing operator name for \\operatorname"
                self.setError(.invalidCommand, message: errorMessage)
                return nil
            }

            return MTLargeOperator(value: operatorName, limits: hasLimits)
        } else if let atomClass = Self.atomClassCommands[command] {
            // \mathbin{x}, \mathrel{x} and the like space their argument as an atom of that class:
            // one plain symbol takes the class itself, anything else becomes a group of that class
            guard let content = self.buildInternal(true) else { return nil }
            if atomClass == .largeOperator {
                if content.atoms.count == 1, let op = content.atoms.first as? MTLargeOperator {
                    return op
                }
                // Spaces in the name (\mathop{\mathrm{arg\,max}}) are dropped, as \operatorname drops them
                let letters = content.atoms.filter { $0.type != .space }
                let isName = !letters.isEmpty && letters.allSatisfy {
                    (Self.isRetypable($0) || ($0.type == .variable || $0.type == .number) && Swift.type(of: $0) == MTMathAtom.self)
                        && $0.superScript == nil && $0.subScript == nil
                        && ($0.fontStyle == currentFontStyle || $0.fontStyle == .roman)
                }
                if isName {
                    // \mathop{\mathrm{argmax}} is an operator name with limits, like \operatorname*
                    // (a name in another style, such as \mathbf, stays a group to keep its style)
                    return MTLargeOperator(value: letters.map { $0.nucleus }.joined(), limits: true)
                }
            } else if atomClass != .inner, content.atoms.count == 1, let only = content.atoms.first,
                      Self.isRetypable(only), only.fontStyle == currentFontStyle {
                only.type = atomClass
                return only
            }
            let group = MTInner()
            group.innerList = content
            group.atomClass = atomClass
            return group
        }
        return nil
    }

    /// Radicals, \left and \right, and lines, braces and arrows over or under an argument
    mutating func atomForRadicalCommand(_ command: String) -> MTMathAtom? {
        if command == "sqrt" {
            // A sqrt command with one argument
            let rad = MTRadical()
            guard self.hasCharacters else {
                rad.radicand = self.buildInternal(true)
                return rad
            }
            let ch = self.getNextCharacter()
            if (ch == "[") {
                // special handling for sqrt[degree]{radicand}
                rad.degree = self.buildInternal(false, stopChar:"]")
                rad.radicand = self.buildInternal(true)
            } else {
                self.unlookCharacter()
                rad.radicand = self.buildInternal(true)
            }
            return rad;
        } else if command == "left" || command == "mleft" {
            // \mleft and \mright (mleftright package) are \left and \right
            // Save the current inner while a new one gets built.
            let oldInner = currentInnerAtom
            currentInnerAtom = MTInner()
            currentInnerAtom!.leftBoundary = self.getBoundaryAtom("left")
            if currentInnerAtom!.leftBoundary == nil {
                return nil;
            }
            currentInnerAtom!.innerList = self.buildInternal(false)
            if currentInnerAtom!.rightBoundary == nil {
                // A right node would have set the right boundary so we must be missing the right node.
                let errorMessage = "Missing \\right"
                self.setError(.missingRight, message:errorMessage)
                return nil
            }
            // reinstate the old inner atom.
            let newInner = currentInnerAtom;
            currentInnerAtom = oldInner;
            return newInner;
        } else if command == "overline" {
            // The overline command has 1 arguments
            let over = MTOverLine()
            over.innerList = self.buildInternal(true)
            return over
        } else if command == "underline" {
            // The underline command has 1 arguments
            let under = MTUnderLine()
            under.innerList = self.buildInternal(true)
            return under
        } else if command == "underbrace" || command == "overbrace" {
            // A brace under or over its argument; a following subscript (\underbrace) or
            // superscript (\overbrace) is the label set below or above the brace.
            if command == "underbrace" {
                let under = MTUnderLine()
                under.isBrace = true
                under.innerList = self.buildInternal(true)
                return under
            }
            let over = MTOverLine()
            over.isBrace = true
            over.innerList = self.buildInternal(true)
            return over
        } else if let arrow = Self.underArrowCommands[command] {
            // An arrow as wide as its argument under it; a following subscript is set below the arrow
            let under = MTUnderLine()
            under.decoration = .stretchedArrow(arrow)
            under.innerList = self.buildInternal(true)
            return under
        } else if command == "overlinesegment" || command == "underlinesegment" || command == "overgroup" || command == "undergroup" {
            // A line segment or an arc as wide as its argument over or under it; a following superscript
            // or subscript is set above or below it
            let decoration: MTOverUnderDecoration = command.hasSuffix("group") ? .group : .segment
            if command.hasPrefix("under") {
                let under = MTUnderLine()
                under.decoration = decoration
                under.innerList = self.buildInternal(true)
                return under
            }
            let over = MTOverLine()
            over.decoration = decoration
            over.innerList = self.buildInternal(true)
            return over
        }
        return nil
    }

    /// \overset and the like, arrows with labels, \boxed and \mathchoice
    mutating func atomForOversetCommand(_ command: String) -> MTMathAtom? {
        if command == "overset" || command == "underset" || command == "stackrel" {
            // \overset{top}{base}, \underset{bottom}{base}, \stackrel{top}{base}: the first argument is set
            // above or below the base like a limit. The construct is spaced like a one-atom base that is a
            // relation, binary operator or operator (\overset{?}{=} is a relation); \stackrel always is a relation.
            let label = self.buildInternal(true)
            let baseList = self.buildInternal(true)
            var atomClass: MTMathAtomType? = nil
            if command == "stackrel" {
                atomClass = .relation
            } else if let only = baseList?.atoms.first, baseList?.atoms.count == 1,
                      [.relation, .binaryOperator, .largeOperator].contains(only.type) {
                atomClass = only.type
            }
            if command == "underset" {
                let under = MTUnderLine()
                under.decoration = .nothing
                under.innerList = baseList
                under.subScript = label
                under.atomClass = atomClass
                return under
            }
            let over = MTOverLine()
            over.decoration = .nothing
            over.innerList = baseList
            over.superScript = label
            over.atomClass = atomClass
            return over
        } else if let arrow = MTExtensibleArrow(rawValue: command) {
            // \xrightarrow[below]{above}: an arrow as wide as its labels, spaced as a relation
            let over = MTOverLine()
            over.decoration = .arrow(arrow)
            over.atomClass = .relation
            over.innerList = MTMathList()
            if self.hasCharacters {
                if self.getNextCharacter() == "[" {
                    over.subScript = self.buildInternal(false, stopChar: "]")
                } else {
                    self.unlookCharacter()
                }
            }
            over.superScript = self.buildInternal(true)
            return over
        } else if command == "boxed" {
            // The boxed command has 1 argument
            let boxed = MTBoxed()
            boxed.innerList = self.buildInternal(true)
            return boxed
        } else if command == "mathchoice" {
            // \mathchoice has 4 braced arguments: the lists for display, text, script and scriptscript
            // style. The typesetter picks one by the style in effect where the atom is typeset.
            var lists = [MTMathList]()
            for _ in 0..<4 {
                if !self.expectCharacter("{") {
                    self.setError(.characterNotFound, message: "Missing { for \\mathchoice")
                    return nil
                }
                let list = self.buildInternal(false, stopChar: "}")
                if error != nil { return nil }
                lists.append(list ?? MTMathList())
            }
            let choice = MTMathChoice()
            choice.display = lists[0]
            choice.text = lists[1]
            choice.script = lists[2]
            choice.scriptScript = lists[3]
            return choice
        }
        return nil
    }

    /// \cancel and the like, \rule and \raisebox
    mutating func atomForBoxCommand(_ command: String) -> MTMathAtom? {
        if let encloseCommand = MTEncloseCommand(rawValue: command) {
            // \cancel{body}, \bcancel{body}, \xcancel{body}, \enclose{notation}[style]{body} and \bbox[options]{body}
            let enclose = MTEnclose()
            enclose.command = encloseCommand
            switch encloseCommand {
            case .cancel: enclose.notation = .upDiagonalStrike
            case .bcancel: enclose.notation = .downDiagonalStrike
            case .xcancel: enclose.notation = [.upDiagonalStrike, .downDiagonalStrike]
            case .enclose:
                guard let names = self.readArgumentString() else { return nil }
                enclose.notation = MTEncloseNotation(names: names)
                if let style = self.readOptionalArgumentString() {
                    guard self.applyEncloseStyle(style, to: enclose) else { return nil }
                }
            case .bbox:
                if let options = self.readOptionalArgumentString() {
                    guard self.applyBBoxOptions(options, to: enclose) else { return nil }
                }
            }
            if self.error != nil { return nil }
            guard let innerList = self.buildRequiredArgument(of: command) else { return nil }
            enclose.innerList = innerList
            return enclose
        } else if command == "rule" {
            // \rule[raise]{width}{height}
            let rule = MTRule()
            if let raise = self.readOptionalArgumentString() {
                guard let dimension = self.dimension(fromString: raise) else { return nil }
                rule.raise = dimension
            }
            guard let width = self.readDimensionArgument(bracesRequired: true),
                  let height = self.readDimensionArgument(bracesRequired: true) else { return nil }
            rule.width = width
            rule.height = height
            return rule
        } else if let raiseCommand = MTRaiseBoxCommand(rawValue: command) {
            // \raisebox{distance}{text}, \raise{distance}{body} and \lower{distance}{body}, and TeX's
            // \raise<distance>\hbox{text}
            let box = MTRaiseBox()
            box.command = raiseCommand
            guard let distance = self.readDimensionArgument(bracesRequired: raiseCommand == .raisebox) else { return nil }
            box.distance = distance
            if raiseCommand == .raisebox {
                // LaTeX's \raisebox{distance}[height][depth]{text}
                if let height = self.readOptionalArgumentString() {
                    guard let dimension = self.dimension(fromString: height) else { return nil }
                    box.height = dimension
                    if let depth = self.readOptionalArgumentString() {
                        guard let dimension = self.dimension(fromString: depth) else { return nil }
                        box.depth = dimension
                    }
                }
                if self.error != nil { return nil }
                box.innerList = self.buildTextArgument(of: command)
            } else if ["hbox", "mbox"].contains(self.peekNextCommand()) {
                self.consumeNextCommand()
                box.innerList = self.buildTextArgument(of: "hbox")
            } else {
                box.innerList = self.buildRequiredArgument(of: command)
            }
            if box.innerList == nil { return nil }
            return box
        }
        return nil
    }

    /// Environments, \substack, colors and \pmod
    mutating func atomForTableOrColorCommand(_ command: String) -> MTMathAtom? {
        if command == "substack" {
            // \substack reads ONE braced argument containing rows separated by \\
            // Similar to how \frac reads {numerator}{denominator}

            // Read the braced content using standard pattern
            let content = self.buildInternal(true)

            if content == nil {
                return nil
            }

            // The content may already be a table if \\ was encountered
            // Check if we got a table from the \\ parsing
            if content!.atoms.count == 1, let tableAtom = content!.atoms.first as? MTMathTable {
                return tableAtom
            }

            // Otherwise, single row - wrap in table
            var rows = [[MTMathList]]()
            rows.append([content!])

            var error: NSError? = self.error
            let table = MTMathAtomFactory.table(withEnvironment: nil, rows: rows, error: &error)
            if table == nil && self.error == nil {
                self.error = error
                return nil
            }

            return table
        } else if command == "begin" {
            let env = self.readEnvironment()
            if env == nil {
                return nil;
            }
            if let env, MTMathAtomFactory.columnCountEnvs.contains(env) {
                // The number of column pairs is not needed: columns come from the &s
                _ = self.buildInternal(true)
            }
            let table = self.buildTable(env: env, firstList:nil, isRow:false)
            return table
        } else if command == "color" {
            // A color command has 2 arguments
            let mathColor = MTMathColor()
            let color = self.readColor()
            if color == nil {
                return nil;
            }
            mathColor.colorString = color!
            mathColor.innerList = self.buildInternal(true)
            return mathColor
        } else if command == "textcolor" {
            // A textcolor command has 2 arguments
            let mathColor = MTMathTextColor()
            let color = self.readColor()
            if color == nil {
                return nil;
            }
            mathColor.colorString = color!
            mathColor.innerList = self.buildInternal(true)
            return mathColor
        } else if command == "colorbox" {
            // A color command has 2 arguments
            let mathColorbox = MTMathColorbox()
            let color = self.readColor()
            if color == nil {
                return nil;
            }
            mathColorbox.colorString = color!
            mathColorbox.innerList = self.buildInternal(true)
            return mathColorbox
        } else if command == "pmod" {
            // A pmod command has 1 argument - creates (mod n)
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "(")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: ")")

            let innerList = MTMathList()

            // Add the "mod" operator (upright text)
            let modOperator = MTMathAtomFactory.atom(forLatexSymbol: "mod")!
            innerList.add(modOperator)

            // Add medium space between "mod" and argument (6mu)
            let space = MTMathSpace(space: 6.0)
            innerList.add(space)

            // Parse the argument from braces
            let argument = self.buildInternal(true)
            if let argList = argument {
                innerList.append(argList)
            }

            inner.innerList = innerList
            return inner
        }
        return nil
    }

    /// \char, \displaylines, \not and sized delimiters. Any other command is an error.
    mutating func atomForSymbolCommand(_ command: String) -> MTMathAtom? {
        if command == "ldotp" {
            // TeX's \ldotp is \mathpunct{.}, a full stop spaced as punctuation
            return MTMathAtom(type: .punctuation, value: ".")
        } else if command == "char" {
            // \char"2254, \char'42 or \char65: the character with that code, as if it was typed
            guard let ch = self.readCharacterCode() else {
                self.setError(.invalidCommand, message: "Invalid character code for \\char")
                return nil
            }
            if spacesAllowed && ch == " " {
                return MTMathAtomFactory.atom(forLatexSymbol: " ")
            }
            if let atom = MTMathAtomFactory.atom(forCharacter: ch) ?? MTMathAtomFactory.atom(forUnicodeCharacter: ch, inTextMode: spacesAllowed) {
                return atom
            }
            if ch.utf32Char >= 0x21 && ch.utf32Char <= 0x7E {
                // LaTeX control characters ($, %, #, ...) are drawn as they are
                return MTMathAtom(type: .ordinary, value: String(ch))
            }
            // A space or an invisible character draws nothing
            return MTMathAtom(type: .ordinary, value: "")
        } else if command == "displaylines" {
            // \displaylines{a \\ b}: centered lines, laid out like gather
            if !self.expectCharacter("{") {
                self.setError(.characterNotFound, message: "Missing {")
                return nil
            }
            if !self.hasClosingBrace() {
                self.setError(.mismatchBraces, message: "Missing closing brace")
                return nil
            }
            // A table with no environment ends at (and reads) the closing brace, as in \substack
            guard let lines = self.buildTable(env: nil, firstList: nil, isRow: false) as? MTMathTable else {
                return nil
            }
            var error: NSError? = self.error
            let table = MTMathAtomFactory.table(withEnvironment: "displaylines", rows: lines.cells, error: &error)
            if table == nil && self.error == nil {
                self.error = error
                return nil
            }
            return table
        } else if command == "not" {
            // Handle \not command with lookahead for comprehensive negation support
            let nextCommand = self.peekNextCommand()

            if let negatedUnicode = Self.notCombinations[nextCommand] {
                self.consumeNextCommand() // Remove base symbol from stream
                return MTMathAtom(type: .relation, value: negatedUnicode)
            } else if nextCommand.isEmpty, let negatedUnicode = self.readNegatableCharacter() {
                // \not followed by a character: \not= \not< \not>
                return MTMathAtom(type: .relation, value: negatedUnicode)
            } else {
                let errorMessage = "Unsupported \\not\\\(nextCommand) combination"
                self.setError(.invalidCommand, message: errorMessage)
                return nil
            }
        } else if let sizeMultiplier = Self.delimiterSizeCommands[command] {
            // Handle \big, \Big, \bigg, \Bigg and their variants
            let delim = self.readDelimiter()
            if delim == nil {
                let errorMessage = "Missing delimiter for \\\(command)"
                self.setError(.missingDelimiter, message: errorMessage)
                return nil
            }
            let boundary = MTMathAtomFactory.boundary(forDelimiter: delim!)
            if boundary == nil {
                let errorMessage = "Invalid delimiter for \\\(command): \(delim!)"
                self.setError(.invalidDelimiter, message: errorMessage)
                return nil
            }

            // Create MTInner with explicit delimiter height
            let inner = MTInner()

            // Determine if this is a left, right, or middle delimiter based on command suffix
            let isLeft = command.hasSuffix("l")
            let isRight = command.hasSuffix("r")
            // let isMiddle = command.hasSuffix("m")  // For future use

            if isLeft {
                inner.leftBoundary = boundary
                inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: ".")
            } else if isRight {
                inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: ".")
                inner.rightBoundary = boundary
            } else {
                // For \big, \Big, \bigg, \Bigg and \bigm variants, use the delimiter on both sides
                // but with empty inner content - it's just a sized delimiter
                inner.leftBoundary = boundary
                inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: ".")
            }

            inner.innerList = MTMathList()
            inner.delimiterHeight = sizeMultiplier  // Store multiplier, typesetter will compute actual height

            return inner
        } else {
            let errorMessage = "Invalid command \\\(command)"
            self.setError(.invalidCommand, message:errorMessage)
            return nil;
        }
    }

    /// Whether the input from here has the closing brace of a group that is already open
    func hasClosingBrace() -> Bool {
        var depth = 0
        var index = currentCharIndex
        while index < string.endIndex {
            let ch = string[index]
            if ch == "\\" {
                // An escaped character (\{, \}, \\) is not a brace
                index = string.index(after: index)
                if index == string.endIndex { break }
            } else if ch == "{" {
                depth += 1
            } else if ch == "}" {
                if depth == 0 { return true }
                depth -= 1
            }
            index = string.index(after: index)
        }
        return false
    }

    /// Reads the number after \char: decimal, "hexadecimal or 'octal. Returns nil if it is not a character code.
    mutating func readCharacterCode() -> Character? {
        self.skipSpaces()
        guard self.hasCharacters else { return nil }
        var radix = 10
        let prefix = self.getNextCharacter()
        if prefix == "\"" {
            radix = 16
        } else if prefix == "'" {
            radix = 8
        } else {
            self.unlookCharacter()
        }
        var digits = ""
        while self.hasCharacters {
            let ch = self.getNextCharacter()
            if ch.isASCII && ch.isHexDigit && Int(String(ch), radix: radix) != nil {
                digits.append(ch)
            } else {
                self.unlookCharacter()
                break
            }
        }
        // As in TeX, one space after the number ends it
        if self.hasCharacters && self.string[self.currentCharIndex] == " " {
            _ = self.getNextCharacter()
        }
        guard let code = UInt32(digits, radix: radix), let scalar = Unicode.Scalar(code) else { return nil }
        return Character(scalar)
    }

    mutating func readColor() -> String? {
        if !self.expectCharacter("{") {
            // We didn't find an opening brace, so no env found.
            self.setError(.characterNotFound, message:"Missing {")
            return nil;
        }
        
        // Ignore spaces and nonascii.
        self.skipSpaces()
        
        // a string of all upper and lower case characters.
        var mutable = ""
        while self.hasCharacters {
            let ch = self.getNextCharacter()
            if ch == "#" || (ch >= "A" && ch <= "Z") || (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") {
                mutable.append(ch)  // appendString:[NSString stringWithCharacters:&ch length:1]];
            } else {
                // we went too far
                self.unlookCharacter()
                break;
            }
        }
        
        if !self.expectCharacter("}") {
            // We didn't find an closing brace, so invalid format.
            self.setError(.characterNotFound, message:"Missing }")
            return nil;
        }
        return mutable;
    }

    /// Reads a braced argument as it is written, such as the notations of `\enclose`
    mutating func readArgumentString() -> String? {
        if !self.expectCharacter("{") {
            self.setError(.characterNotFound, message:"Missing {")
            return nil
        }
        var depth = 0
        var argument = ""
        while self.hasCharacters {
            let ch = self.getNextCharacter()
            if ch == "}" {
                if depth == 0 { return argument }
                depth -= 1
            } else if ch == "{" {
                depth += 1
            }
            argument.append(ch)
        }
        self.setError(.characterNotFound, message:"Missing }")
        return nil
    }

    /// Reads a dimension in braces, or, unless `bracesRequired`, one written without them as TeX
    /// allows (`\raise.5ex`)
    mutating func readDimensionArgument(bracesRequired: Bool) -> MTDimension? {
        skipSpaces()
        if bracesRequired || (hasCharacters && string[currentCharIndex] == "{") {
            guard let argument = self.readArgumentString() else { return nil }
            return self.dimension(fromString: argument)
        }
        var text = ""
        while self.hasCharacters {
            let ch = self.getNextCharacter()
            if ch.isASCII && (ch.isNumber || ch == "." || ch == "-" || ch == "+" || ch == " ") {
                text.append(ch)
            } else {
                self.unlookCharacter()
                break
            }
        }
        // The unit is two letters
        while self.hasCharacters && text.filter({ $0.isLetter }).count < 2 {
            let ch = self.getNextCharacter()
            if ch.isASCII && ch.isLetter {
                text.append(ch)
            } else {
                self.unlookCharacter()
                break
            }
        }
        return self.dimension(fromString: text)
    }

    /// Reads the argument of `command`, typeset as text as the argument of `\text` is
    mutating func buildTextArgument(of command: String) -> MTMathList? {
        let oldSpacesAllowed = spacesAllowed
        let oldFontStyle = currentFontStyle
        spacesAllowed = true
        currentFontStyle = .roman
        let list = self.buildRequiredArgument(of: command)
        spacesAllowed = oldSpacesAllowed
        currentFontStyle = oldFontStyle
        return list
    }

    /// Reads an optional argument in square brackets as it is written, or returns nil if there is none
    mutating func readOptionalArgumentString() -> String? {
        skipSpaces()
        guard hasCharacters && string[currentCharIndex] == "[" else { return nil }
        _ = getNextCharacter() // consume '['
        var argument = ""
        while self.hasCharacters {
            let ch = self.getNextCharacter()
            if ch == "]" { return argument }
            argument.append(ch)
        }
        self.setError(.characterNotFound, message:"Missing ]")
        return nil
    }

    /// Splits options at the commas that are not inside parentheses or double quotes,
    /// so that `rgb(1, 0, 0)` or `shadow="1px 1px"` stays one option
    static func splitOptions(_ options: String) -> [String] {
        var result = [String]()
        var depth = 0
        var inQuote = false
        var current = ""
        for ch in options {
            if ch == "\"" { inQuote.toggle() }
            else if !inQuote && ch == "(" { depth += 1 }
            else if !inQuote && ch == ")" { depth = max(0, depth - 1) }
            if ch == "," && depth == 0 && !inQuote {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current)
        return result.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Reads a CSS border such as `2px dashed #ff0000`: a width, a line style and a color, each optional
    static func applyBorder(_ border: String, to enclose: MTEnclose) {
        for part in border.split(separator: " ") {
            let token = String(part)
            if let width = MTDimension(string: token) {
                enclose.lineWidth = width
            } else if let style = MTEncloseLineStyle(rawValue: token.lowercased()) {
                enclose.lineStyle = style
            } else if token.lowercased() != "currentcolor" {
                enclose.colorString = token
            }
        }
    }

    /// The style of `\enclose`, as MathLive reads it: `mathbackground="..."`, `mathcolor="..."`,
    /// `padding="..."` and a border such as `2px solid #ff0000`. A shadow is not drawn, and other
    /// names are ignored, as MathLive ignores them. Returns false, with an error, if the padding is not a dimension.
    mutating func applyEncloseStyle(_ style: String, to enclose: MTEnclose) -> Bool {
        for option in Self.splitOptions(style) {
            let parts = option.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else {
                Self.applyBorder(option, to: enclose)
                continue
            }
            let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = parts[1].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
            if name == "mathbackground" {
                enclose.backgroundColorString = value
            } else if name == "mathcolor" {
                enclose.colorString = value
            } else if name == "padding" {
                guard let padding = self.dimension(fromString: value) else { return false }
                enclose.padding = padding
            }
        }
        return true
    }

    /// The options of `\bbox`, as MathJax reads them: a padding (also as `padding: ...`), `border: ...`
    /// and a background color. Returns false, with an error, for another `name: value` option.
    mutating func applyBBoxOptions(_ options: String, to enclose: MTEnclose) -> Bool {
        for option in Self.splitOptions(options) {
            let parts = option.split(separator: ":", maxSplits: 1)
            if let padding = MTDimension(string: option) {
                enclose.padding = padding
            } else if parts.count == 1 {
                enclose.backgroundColorString = option
            } else {
                let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                let value = parts[1].trimmingCharacters(in: .whitespaces)
                if name == "border" {
                    enclose.notation.insert(.box)
                    Self.applyBorder(value, to: enclose)
                } else if name == "padding" {
                    guard let padding = self.dimension(fromString: value) else { return false }
                    enclose.padding = padding
                } else {
                    self.setError(.invalidCommand, message: "Unsupported \\bbox option \(option)")
                    return false
                }
            }
        }
        return true
    }

    /// The dimension in `text`, or nil with an error if it is not one
    mutating func dimension(fromString text: String) -> MTDimension? {
        if let dimension = MTDimension(string: text) {
            return dimension
        }
        self.setError(.invalidCommand, message: "Invalid dimension \(text)")
        return nil
    }

    /// Reads the argument of `command`, which must be there: at the end of the input it is an error
    /// rather than an empty list
    mutating func buildRequiredArgument(of command: String) -> MTMathList? {
        var index = currentCharIndex
        while index < string.endIndex && string[index].isWhitespace {
            index = string.index(after: index)
        }
        guard index < string.endIndex && string[index] != "}" else {
            self.setError(.characterNotFound, message: "Missing argument for \\\(command)")
            return nil
        }
        return self.buildInternal(true)
    }

    /// Reads the primes after a ' that was just read, so f''' gives three. Like TeX, an exponent after
    /// them goes into the same superscript: f'^2 is f^{\prime 2}.
    mutating func readPrimes(withExponent: Bool) -> MTMathList {
        let primes = MTMathList()
        repeat {
            primes.add(MTMathAtomFactory.atom(forLatexSymbol: "prime"))
        } while self.consume("'")
        if withExponent && self.consume("^"), let exponent = self.buildInternal(true) {
            primes.append(exponent)
        }
        return primes
    }

    /// Reads the given character if it is the next one apart from spaces, and leaves the input as it was otherwise.
    mutating func consume(_ char: Character) -> Bool {
        guard let index = string[currentCharIndex...].firstIndex(where: { $0 != " " }), string[index] == char else { return false }
        currentCharIndex = string.index(after: index)
        return true
    }

    mutating func skipSpaces() {
        while self.hasCharacters {
            let ch = self.getNextCharacter().utf32Char
            if ch < 0x21 || ch > 0x7E {
                // skip non ascii characters and spaces
                continue;
            } else {
                self.unlookCharacter()
                return;
            }
        }
    }
    
    static var fractionCommands: [String:[Character]] {
        [
            "over": [],
            "atop" : [],
            "choose" : [ "(", ")"],
            "brack" : [ "[", "]"],
            "brace" : [ "{", "}"]
        ]
    }
    
    mutating func stopCommand(_ command: String, list:MTMathList, stopChar:Character?) -> MTMathList? {
        if command == "right" || command == "mright" {
            if currentInnerAtom == nil {
                let errorMessage = "Missing \\left";
                self.setError(.missingLeft, message:errorMessage)
                return nil;
            }
            currentInnerAtom!.rightBoundary = self.getBoundaryAtom("right")
            if currentInnerAtom!.rightBoundary == nil {
                return nil;
            }
            // return the list read so far.
            return list
        } else if let delims = Self.fractionCommands[command] {
            var frac:MTFraction! = nil;
            if command == "over" {
                frac = MTFraction()
            } else {
                frac = MTFraction(hasRule: false)
            }
            if delims.count == 2 {
                frac.leftDelimiter = String(delims[0])
                frac.rightDelimiter = String(delims[1])
            }
            frac.numerator = list;
            frac.denominator = self.buildInternal(false, stopChar: stopChar)
            if error != nil {
                return nil;
            }
            let fracList = MTMathList()
            fracList.add(frac)
            return fracList
        } else if command == "\\" || command == "cr" {
            if currentEnv != nil {
                // Stop the current list and increment the row count
                currentEnv!.numRows+=1
                return list
            } else {
                // Create a new table with the current list and a default env
                if let table = self.buildTable(env: nil, firstList:list, isRow:true) {
                    return MTMathList(atom: table)
                }
            }
        } else if command == "end" {
            if currentEnv == nil {
                let errorMessage = "Missing \\begin";
                self.setError(.missingBegin, message:errorMessage)
                return nil
            }
            let env = self.readEnvironment()
            if env == nil {
                return nil
            }
            if env! != currentEnv!.envName {
                let errorMessage = "Begin environment name \(currentEnv!.envName ?? "(none)") does not match end name: \(env!)"
                self.setError(.invalidEnv, message:errorMessage)
                return nil
            }
            // Finish the current environment.
            currentEnv!.ended = true
            return list
        }
        return nil
    }

    // Applies the modifier to the atom. Returns true if modifier applied.
    mutating func applyModifier(_ modifier:String, atom:MTMathAtom?) -> Bool {
        if modifier == "limits" {
            if atom?.type != .largeOperator {
                let errorMessage = "Limits can only be applied to an operator."
                self.setError(.invalidLimits, message:errorMessage)
            } else {
                let op = atom as! MTLargeOperator
                op.limits = true
            }
            return true
        } else if modifier == "nolimits" {
            if atom?.type != .largeOperator {
                let errorMessage = "No limits can only be applied to an operator."
                self.setError(.invalidLimits, message:errorMessage)
            } else {
                let op = atom as! MTLargeOperator
                op.limits = false
            }
            return true
        } else if modifier == "displaylimits" {
            // Limits above and below in display style and to the side otherwise, which is what an operator
            // with limits already does
            if atom?.type != .largeOperator {
                let errorMessage = "Display limits can only be applied to an operator."
                self.setError(.invalidLimits, message:errorMessage)
            } else {
                let op = atom as! MTLargeOperator
                op.limits = true
            }
            return true
        }
        return false
    }

    /// The font command each argument of a font switch stands for (`{\fontshape{sc}Knuth}` is `\textsc{Knuth}`).
    /// An argument that is not listed leaves the font style as it is.
    static let fontSwitchArguments: [String: [String: String]] = [
        "fontshape": ["n": "textup", "it": "textit", "sl": "textsl", "sc": "textsc"],
        "fontseries": ["m": "textmd", "b": "textbf", "l": "textlf"],
        "fontfamily": ["roman": "textrm", "cmr": "textrm", "sans-serif": "textsf", "cmss": "textsf",
                       "monospace": "texttt", "cmtt": "texttt"],
    ]

    // Applies a font switch (\em, \fontshape{...}, \fontseries{...}, \fontfamily{...}) to the rest of
    // the current group. Returns true if the command was a font switch.
    mutating func applyFontSwitch(_ command:String) -> Bool {
        var fontName: String? = nil
        if command == "em" {
            fontName = "emph"
        } else if let arguments = Self.fontSwitchArguments[command] {
            var argument = ""
            if self.expectCharacter("{") {
                // Read up to the matching closing brace; nested braces are part of the argument.
                var depth = 1
                while self.hasCharacters {
                    let ch = self.getNextCharacter()
                    if ch == "{" {
                        depth += 1
                    } else if ch == "}" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    argument.append(ch)
                }
                if depth > 0 {
                    self.setError(.characterNotFound, message:"Missing }")
                    return true
                }
            } else {
                // Without braces the argument is a single token, as in TeX (`\fontshape n`).
                let ch: Character? = self.hasCharacters ? self.getNextCharacter() : nil
                if ch == nil || ch == "}" {
                    self.setError(.characterNotFound, message:"Missing argument for \\\(command)")
                    return true
                }
                argument = ch == "\\" ? self.readCommand() : String(ch!)
            }
            fontName = arguments[argument.trimmingCharacters(in: .whitespaces)]
        } else {
            return false
        }
        if let fontName = fontName, let fontStyle = MTMathAtomFactory.fontStyleWithName(fontName) {
            currentFontStyle = fontStyle
        }
        // The space after the switch only separates it from the text, as in `{\em important text}`.
        while self.hasCharacters {
            if self.getNextCharacter() != " " {
                self.unlookCharacter()
                break
            }
        }
        return true
    }

    mutating func setError(_ code:MTParseErrors, message:String) {
        // Only record the first error.
        if error == nil {
            error = NSError(domain: MTParseError, code: code.rawValue, userInfo: [ NSLocalizedDescriptionKey : message ])
        }
    }
    
    mutating func atom(forCommand command: String) -> MTMathAtom? {
        if let atom = MTMathAtomFactory.atom(forLatexSymbol: command) {
            return atom
        }
        if let accent = MTMathAtomFactory.accent(withName: command) {
            accent.innerList = self.buildInternal(true)
            return accent
        } else if command == "frac" {
            let frac = MTFraction()
            frac.numerator = self.buildInternal(true)
            frac.denominator = self.buildInternal(true)
            return frac
        } else if command == "cfrac" {
            let frac = MTFraction()
            frac.isContinuedFraction = true

            // Parse optional alignment parameter [l], [r], [c]
            skipSpaces()
            if hasCharacters && string[currentCharIndex] == "[" {
                _ = getNextCharacter() // consume '['
                if hasCharacters {
                    let alignmentChar = getNextCharacter()
                    if alignmentChar == "l" || alignmentChar == "r" || alignmentChar == "c" {
                        frac.alignment = String(alignmentChar)
                    }
                }
                // Consume closing ']'
                if hasCharacters && string[currentCharIndex] == "]" {
                    _ = getNextCharacter()
                }
            }

            frac.numerator = self.buildInternal(true)
            frac.denominator = self.buildInternal(true)
            return frac
        } else if command == "dfrac" {
            // Display-style fraction command has 2 arguments
            let frac = MTFraction()
            let numerator = self.buildInternal(true)
            let denominator = self.buildInternal(true)

            // Prepend \displaystyle to force display mode rendering
            let displayStyle = MTMathStyle(style: .display)
            numerator?.insert(displayStyle, at: 0)
            denominator?.insert(displayStyle, at: 0)

            frac.numerator = numerator
            frac.denominator = denominator
            return frac
        } else if command == "tfrac" {
            // Text-style fraction command has 2 arguments
            let frac = MTFraction()
            let numerator = self.buildInternal(true)
            let denominator = self.buildInternal(true)

            // Prepend \textstyle to force text mode rendering
            let textStyle = MTMathStyle(style: .text)
            numerator?.insert(textStyle, at: 0)
            denominator?.insert(textStyle, at: 0)

            frac.numerator = numerator
            frac.denominator = denominator
            return frac
        } else if command == "binom" {
            let frac = MTFraction(hasRule: false)
            frac.numerator = self.buildInternal(true)
            frac.denominator = self.buildInternal(true)
            frac.leftDelimiter = "("
            frac.rightDelimiter = ")"
            return frac
        } else if command == "bra" {
            // Dirac bra notation: \bra{psi} -> ⟨psi|
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "langle")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: "|")
            inner.innerList = self.buildInternal(true)
            return inner
        } else if command == "ket" {
            // Dirac ket notation: \ket{psi} -> |psi⟩
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "|")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: "rangle")
            inner.innerList = self.buildInternal(true)
            return inner
        } else if command == "braket" {
            // Dirac braket notation: \braket{phi}{psi} -> ⟨phi|psi⟩
            let inner = MTInner()
            inner.leftBoundary = MTMathAtomFactory.boundary(forDelimiter: "langle")
            inner.rightBoundary = MTMathAtomFactory.boundary(forDelimiter: "rangle")
            let phi = self.buildInternal(true)
            let psi = self.buildInternal(true)
            let content = MTMathList()
            if let phiList = phi {
                for atom in phiList.atoms {
                    content.add(atom)
                }
            }
            content.add(MTMathAtom(type: .ordinary, value: "|"))
            if let psiList = psi {
                for atom in psiList.atoms {
                    content.add(atom)
                }
            }
            inner.innerList = content
            return inner
        } else if command == "operatorname" || command == "operatorname*" {
            // \operatorname{name} creates a custom operator with proper spacing
            // \operatorname*{name} creates an operator with limits above/below
            let hasLimits = command.hasSuffix("*")

            let content = self.buildInternal(true)
            var operatorName = ""
            if let atoms = content?.atoms {
                for atom in atoms {
                    operatorName += atom.nucleus
                }
            }
            if operatorName.isEmpty {
                self.setError(.invalidCommand, message: "Missing operator name for \\operatorname")
                return nil
            }
            return MTLargeOperator(value: operatorName, limits: hasLimits)
        } else if command == "sqrt" {
            let rad = MTRadical()
            guard self.hasCharacters else {
                rad.radicand = self.buildInternal(true)
                return rad
            }
            let char = self.getNextCharacter()
            if char == "[" {
                rad.degree = self.buildInternal(false, stopChar: "]")
                rad.radicand = self.buildInternal(true)
            } else {
                self.unlookCharacter()
                rad.radicand = self.buildInternal(true)
            }
            return rad
        } else if command == "left" {
            let oldInner = self.currentInnerAtom
            self.currentInnerAtom = MTInner()
            self.currentInnerAtom?.leftBoundary = self.getBoundaryAtom("left")
            if self.currentInnerAtom?.leftBoundary == nil {
                return nil
            }
            self.currentInnerAtom!.innerList = self.buildInternal(false)
            if self.currentInnerAtom?.rightBoundary == nil {
                self.setError(.missingRight, message: "Missing \\right")
                return nil
            }
            let newInner = self.currentInnerAtom
            currentInnerAtom = oldInner
            return newInner
        } else if command == "overline" {
            let over = MTOverLine()
            over.innerList = self.buildInternal(true)
            
            return over
        } else if command == "underline" {
            let under = MTUnderLine()
            under.innerList = self.buildInternal(true)
            
            return under
        } else if command == "begin" {
            if let env = self.readEnvironment() {
                // Check if this is a starred matrix environment and read optional alignment
                var alignment: MTColumnAlignment? = nil
                if env.hasSuffix("*") {
                    alignment = self.readOptionalAlignment()
                    if self.error != nil {
                        return nil
                    }
                }

                let table = self.buildTable(env: env, alignment: alignment, firstList: nil, isRow: false)
                return table
            } else {
                return nil
            }
        } else if command == "color" {
            // A color command has 2 arguments
            let mathColor = MTMathColor()
            mathColor.colorString = self.readColor()!
            mathColor.innerList = self.buildInternal(true)
            return mathColor
        } else if command == "colorbox" {
            // A color command has 2 arguments
            let mathColorbox = MTMathColorbox()
            mathColorbox.colorString = self.readColor()!
            mathColorbox.innerList = self.buildInternal(true)
            return mathColorbox
        } else {
            self.setError(.invalidCommand, message: "Invalid command \\\(command)")
            return nil
        }
    }
    
    mutating func readEnvironment() -> String? {
        if !self.expectCharacter("{") {
            // We didn't find an opening brace, so no env found.
            self.setError(.characterNotFound, message: "Missing {")
            return nil
        }

        self.skipSpaces()
        let env = self.readString()

        if !self.expectCharacter("}") {
            // We didn"t find an closing brace, so invalid format.
            self.setError(.characterNotFound, message: "Missing }")
            return nil;
        }
        return env
    }

    /// Reads optional alignment parameter for starred matrix environments: [r], [l], or [c]
    mutating func readOptionalAlignment() -> MTColumnAlignment? {
        self.skipSpaces()

        // Check if there's an opening bracket
        guard hasCharacters && string[currentCharIndex] == "[" else {
            return nil
        }

        _ = getNextCharacter()  // consume '['
        self.skipSpaces()

        guard hasCharacters else {
            self.setError(.characterNotFound, message: "Missing alignment specifier after [")
            return nil
        }

        let alignChar = getNextCharacter()
        let alignment: MTColumnAlignment?

        switch alignChar {
        case "l":
            alignment = .left
        case "c":
            alignment = .center
        case "r":
            alignment = .right
        default:
            self.setError(.invalidEnv, message: "Invalid alignment specifier: \(alignChar). Must be l, c, or r")
            return nil
        }

        self.skipSpaces()

        if !self.expectCharacter("]") {
            self.setError(.characterNotFound, message: "Missing ] after alignment specifier")
            return nil
        }

        return alignment
    }
    
    func MTAssertNotSpace(_ ch: Character) {
        assert(ch >= "\u{21}" && ch <= "\u{7E}", "Expected non-space character \(ch)")
    }
    
    mutating func buildTable(env: String?, alignment: MTColumnAlignment? = nil, firstList: MTMathList?, isRow: Bool) -> MTMathAtom? {
        // Save the current env till an new one gets built.
        let oldEnv = self.currentEnv

        currentEnv = MTEnvProperties(name: env, alignment: alignment)
        
        var currentRow = 0
        var currentCol = 0
        
        var rows = [[MTMathList]]()
        rows.append([MTMathList]())
        if firstList != nil {
            rows[currentRow].append(firstList!)
            if isRow {
                currentEnv!.numRows+=1
                currentRow+=1
                rows.append([MTMathList]())
            } else {
                currentCol+=1
            }
        }
        while !currentEnv!.ended && self.hasCharacters {
            let list = self.buildInternal(false)
            if list == nil {
                // If there is an error building the list, bail out early.
                return nil
            }
            rows[currentRow].append(list!)
            currentCol+=1
            if currentEnv!.numRows > currentRow {
                currentRow = currentEnv!.numRows
                // A row break consumed inside a sub-list (e.g. `x^\\`) can advance
                // numRows by more than one per cell, so grow to the row we're on
                // rather than by exactly one, or the subscript above traps.
                while rows.count <= currentRow {
                    rows.append([MTMathList]())
                }
                currentCol = 0
            }
        }
        
        if !currentEnv!.ended && currentEnv!.envName != nil {
            self.setError(.missingEnd, message: "Missing \\end")
            return nil
        }
        
        var error:NSError? = self.error
        let table = MTMathAtomFactory.table(withEnvironment: currentEnv?.envName, alignment: currentEnv?.alignment, rows: rows, error: &error)
        if table == nil && self.error == nil {
            self.error = error
            return nil
        }
        self.currentEnv = oldEnv
        return table
    }
    
    mutating func getBoundaryAtom(_ delimiterType: String) -> MTMathAtom? {
        let delim = self.readDelimiter()
        if delim == nil {
            let errorMessage = "Missing delimiter for \\\(delimiterType)"
            self.setError(.missingDelimiter, message:errorMessage)
            return nil
        }
        let boundary = MTMathAtomFactory.boundary(forDelimiter: delim!)
        if boundary == nil {
            let errorMessage = "Invalid delimiter for \(delimiterType): \(delim!)"
            self.setError(.invalidDelimiter, message:errorMessage)
            return nil
        }
        return boundary
    }
    
    mutating func readDelimiter() -> String? {
        self.skipSpaces()
        while self.hasCharacters {
            let char = self.getNextCharacter()
            MTAssertNotSpace(char)
            if char == "\\" {
                let command = self.readCommand()
                if command == "|" {
                    return "||"
                }
                return command
            } else {
                return String(char)
            }
        }
        return nil
    }
    
    /// The last atom of a list that a script can go on, i.e. not a size command
    static func lastAtom(of list: MTMathList) -> MTMathAtom? {
        list.atoms.last { $0.type != .size }
    }

    /// After a group or a font argument that changed the size, goes back to the size in effect before it
    mutating func restoreSize(after group: MTMathList, in list: MTMathList) {
        guard let last = group.atoms.last(where: { $0.type == .size }) as? MTMathSize, last.size != currentSize else { return }
        let size = MTMathSize(size: currentSize)
        size.scale = currentSize / listSize
        list.add(size)
    }

    mutating func readCommand() -> String {
        let singleChars = "{}$#%&_| ,:>;!\\"
        if self.hasCharacters {
            let char = self.getNextCharacter()
            if let _ = singleChars.firstIndex(of: char)  {
                return String(char)
            } else {
                self.unlookCharacter()
            }
        }
        return self.readString()
    }
    
    mutating func readString() -> String {
        // a string of all upper and lower case characters (and asterisks for starred environments)
        var output = ""
        while self.hasCharacters {
            let char = self.getNextCharacter()
            if char.isLowercase || char.isUppercase || char == "*" {
                output.append(char)
            } else {
                self.unlookCharacter()
                break
            }
        }
        return output
    }
}
