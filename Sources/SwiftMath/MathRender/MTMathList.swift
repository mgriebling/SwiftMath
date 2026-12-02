//
//  Created by Mike Griebling on 2022-12-31.
//  Translated from an Objective-C implementation by Kostub Deshmukh.
//
//  This software may be modified and distributed under the terms of the
//  MIT license. See the LICENSE file for details.
//

import Foundation

/**
 The type of atom in a `MTMathList`.
 
 The type of the atom determines how it is rendered, and spacing between the atoms.
 */
public enum MTMathAtomType: Int, CustomStringConvertible, Comparable {
    /// A number or text in ordinary format - Ord in TeX
    case ordinary = 1
    /// A number - Does not exist in TeX
    case number
    /// A variable (i.e. text in italic format) - Does not exist in TeX
    case variable
    /// A large operator such as (sin/cos, integral etc.) - Op in TeX
    case largeOperator
    /// A binary operator - Bin in TeX
    case binaryOperator
    /// A unary operator - Does not exist in TeX.
    case unaryOperator
    /// A relation, e.g. = > < etc. - Rel in TeX
    case relation
    /// Open brackets - Open in TeX
    case open
    /// Close brackets - Close in TeX
    case close
    /// A fraction e.g 1/2 - generalized fraction node in TeX
    case fraction
    /// A radical operator e.g. sqrt(2)
    case radical
    /// Punctuation such as , - Punct in TeX
    case punctuation
    /// A placeholder square for future input. Does not exist in TeX
    case placeholder
    /// An inner atom, i.e. an embedded math list - Inner in TeX
    case inner
    /// An underlined atom - Under in TeX
    case underline
    /// An overlined atom - Over in TeX
    case overline
    /// An accented atom - Accent in TeX
    case accent
    
    // Atoms after this point do not support subscripts or superscripts
    
    /// A left atom - Left & Right in TeX. We don't need two since we track boundaries separately.
    case boundary = 101
    
    // Atoms after this are non-math TeX nodes that are still useful in math mode. They do not have
    // the usual structure.
    
    /// Spacing between math atoms. This denotes both glue and kern for TeX. We do not
    /// distinguish between glue and kern.
    case space = 201
    
    /// Denotes style changes during rendering.
    case style
    case color
    case textcolor
    case colorBox
    /// A math list with a frame around it (\boxed). Does not exist in TeX.
    case boxed
    /// Denotes size changes (\large, \small and the like) during rendering.
    case size
    /// A choice of four math lists, one per style (\mathchoice). The list for the style in effect
    /// where the atom is typeset takes its place.
    case mathChoice
    /// A math list with lines over or around it (\cancel, \enclose, \bbox). Does not exist in TeX.
    case enclose
    /// A filled rectangle (\rule).
    case rule
    /// A math list moved up or down (\raisebox, \raise, \lower).
    case raiseBox
    
    // Atoms after this point are not part of TeX and do not have the usual structure.
    
    /// An table atom. This atom does not exist in TeX. It is equivalent to the TeX command
    /// halign which is handled outside of the TeX math rendering engine. We bring it into our
    /// math typesetting to handle matrices and other tables.
    case table = 1001
    
    func isNotBinaryOperator() -> Bool {
        switch self {
            case .binaryOperator, .relation, .open, .punctuation, .largeOperator: return true
            default: return false
        }
    }
    
    func isScriptAllowed() -> Bool { self < .boundary }
    
    // we want string representations to be capitalized
    public var description: String {
        switch self {
            case .ordinary:       return "Ordinary"
            case .number:         return "Number"
            case .variable:       return "Variable"
            case .largeOperator:  return "Large Operator"
            case .binaryOperator: return "Binary Operator"
            case .unaryOperator:  return "Unary Operator"
            case .relation:       return "Relation"
            case .open:           return "Open"
            case .close:          return "Close"
            case .fraction:       return "Fraction"
            case .radical:        return "Radical"
            case .punctuation:    return "Punctuation"
            case .placeholder:    return "Placeholder"
            case .inner:          return "Inner"
            case .underline:      return "Underline"
            case .overline:       return "Overline"
            case .accent:         return "Accent"
            case .boundary:       return "Boundary"
            case .space:          return "Space"
            case .style:          return "Style"
            case .color:          return "Color"
            case .textcolor:      return "TextColor"
            case .colorBox:       return "Colorbox"
            case .boxed:          return "Boxed"
            case .size:           return "Size"
            case .mathChoice:     return "Math Choice"
            case .enclose:        return "Enclose"
            case .rule:           return "Rule"
            case .raiseBox:       return "RaiseBox"
            case .table:          return "Table"
        }
    }
    
    // comparable support
    public static func < (lhs: MTMathAtomType, rhs: MTMathAtomType) -> Bool { lhs.rawValue < rhs.rawValue }
}

/**
 The font style of a character.

 The fontstyle of the atom determines what style the character is rendered in. This only applies to atoms
 of type kMTMathAtomVariable and kMTMathAtomNumber. None of the other atom types change their font style.
 */
public enum MTFontStyle:Int {
    /// The default latex rendering style. i.e. variables are italic and numbers are roman.
    case defaultStyle = 0,
    /// Roman font style i.e. \mathrm
    roman,
    /// Bold font style i.e. \mathbf
    bold,
    /// Caligraphic font style i.e. \mathcal
    caligraphic,
    /// Typewriter (monospace) style i.e. \mathtt
    typewriter,
    /// Italic style i.e. \mathit
    italic,
    /// San-serif font i.e. \mathss
    sansSerif,
    /// Fractur font i.e \mathfrak
    fraktur,
    /// Blackboard font i.e. \mathbb
    blackboard,
    /// Bold italic
    boldItalic
}

// MARK: - MTMathAtom

/** A `MTMathAtom` is the basic unit of a math list. Each atom represents a single character
 or mathematical operator in a list. However certain atoms can represent more complex structures
 such as fractions and radicals. Each atom has a type which determines how the atom is rendered and
 a nucleus. The nucleus contains the character(s) that need to be rendered. However the nucleus may
 be empty for certain types of atoms. An atom has an optional subscript or superscript which represents
 the subscript or superscript that is to be rendered.
 
 Certain types of atoms inherit from `MTMathAtom` and may have additional fields.
 */
public class MTMathAtom: NSObject {
    /** The type of the atom. */
    public var type = MTMathAtomType.ordinary
    /** An optional subscript. */
    public var subScript: MTMathList? {
        didSet {
            if subScript != nil && !self.isScriptAllowed() {
                subScript = nil
                NSException(name: NSExceptionName(rawValue: "Error"), reason: "Subscripts not allowed for atom of type \(self.type)").raise()
            }
        }
    }
    /** An optional superscript. */
    public var superScript: MTMathList? {
        didSet {
            if superScript != nil && !self.isScriptAllowed() {
                superScript = nil
                NSException(name: NSExceptionName(rawValue: "Error"), reason: "Superscripts not allowed for atom of type \(self.type)").raise()
            }
        }
    }
    
    /** The nucleus of the atom. */
    public var nucleus: String = ""
    
    /// The index range in the MTMathList this MTMathAtom tracks. This is used by the finalizing and preprocessing steps
    /// which fuse MTMathAtoms to track the position of the current MTMathAtom in the original list.
    public var indexRange = NSRange(location: 0, length: 0) // indexRange in list that this atom tracks:
    
    /** The font style to be used for the atom. */
    var fontStyle: MTFontStyle = .defaultStyle
    
    /// If this atom was formed by fusion of multiple atoms, then this stores the list of atoms that were fused to create this one.
    /// This is used in the finalizing and preprocessing steps.
    var fusedAtoms = [MTMathAtom]()
    
    init(_ atom:MTMathAtom?) {
        guard let atom = atom else { return }
        self.type = atom.type
        self.nucleus = atom.nucleus
        self.subScript = MTMathList(atom.subScript)
        self.superScript = MTMathList(atom.superScript)
        self.indexRange = atom.indexRange
        self.fontStyle = atom.fontStyle
        self.fusedAtoms = atom.fusedAtoms
    }
    
    override init() { }
    
    /// Factory function to create an atom with a given type and value.
    /// - parameter type: The type of the atom to instantiate.
    /// - parameter value: The value of the atoms nucleus. The value is ignored for fractions and radicals.
    init(type:MTMathAtomType, value:String) {
        self.type = type
        self.nucleus = type == .radical ? "" : value
    }
    
    /// Returns a copy of `self`.
    public func copy() -> MTMathAtom {
        switch self.type {
            case .largeOperator:
                return MTLargeOperator(self as? MTLargeOperator)
            case .fraction:
                return MTFraction(self as? MTFraction)
            case .radical:
                return MTRadical(self as? MTRadical)
            case .style:
                return MTMathStyle(self as? MTMathStyle)
            case .inner:
                return MTInner(self as? MTInner)
            case .underline:
                return MTUnderLine(self as? MTUnderLine)
            case .overline:
                return MTOverLine(self as? MTOverLine)
            case .accent:
                return MTAccent(self as? MTAccent)
            case .space:
                return MTMathSpace(self as? MTMathSpace)
            case .color:
                return MTMathColor(self as? MTMathColor)
            case .textcolor:
                return MTMathTextColor(self as? MTMathTextColor)
            case .colorBox:
                return MTMathColorbox(self as? MTMathColorbox)
            case .boxed:
                return MTBoxed(self as? MTBoxed)
            case .size:
                return MTMathSize(self as? MTMathSize)
            case .mathChoice:
                return MTMathChoice(self as? MTMathChoice)
            case .enclose:
                return MTEnclose(self as? MTEnclose)
            case .rule:
                return MTRule(self as? MTRule)
            case .raiseBox:
                return MTRaiseBox(self as? MTRaiseBox)
            case .table:
                return MTMathTable(self as! MTMathTable)
            default:
                return MTMathAtom(self)
        }
    }
    
    public override var description: String {
        var string = ""
        string += self.nucleus
        if self.superScript != nil {
            string += "^{\(self.superScript!.description)}"
        }
        if self.subScript != nil {
            string += "_{\(self.subScript!.description)}"
        }
        return string
    }
    
    /// Returns a finalized copy of the atom
    public var finalized: MTMathAtom {
        let finalized : MTMathAtom = self.copy()
        finalized.superScript = finalized.superScript?.finalized
        finalized.subScript = finalized.subScript?.finalized
        return finalized
    }
    
    public var string:String {
        var str = self.nucleus
        if let superScript = self.superScript {
            str.append("^{\(superScript.string)}")
        }
        if let subScript = self.subScript {
            str.append("_{\(subScript.string)}")
        }
        return str
    }
    
    // Fuse the given atom with this one by combining their nucleii.
    func fuse(with atom: MTMathAtom) {
        assert(self.subScript == nil, "Cannot fuse into an atom which has a subscript: \(self)");
        assert(self.superScript == nil, "Cannot fuse into an atom which has a superscript: \(self)");
        assert(atom.type == self.type, "Only atoms of the same type can be fused. \(self), \(atom)");
        guard self.subScript == nil, self.superScript == nil, self.type == atom.type
        else { return }
        
        // Update the fused atoms list
        if self.fusedAtoms.isEmpty {
            self.fusedAtoms.append(MTMathAtom(self))
        }
        if atom.fusedAtoms.count > 0 {
            self.fusedAtoms.append(contentsOf: atom.fusedAtoms)
        } else {
            self.fusedAtoms.append(atom)
        }
        
        // Update nucleus:
        self.nucleus += atom.nucleus
        
        // Update range:
        self.indexRange.length += atom.indexRange.length
        
        // Update super/subscript:
        self.superScript = atom.superScript
        self.subScript = atom.subScript
    }
    
    /** Returns true if this atom allows scripts (sub or super). */
    func isScriptAllowed() -> Bool { self.type.isScriptAllowed() }
    
    func isNotBinaryOperator() -> Bool { self.type.isNotBinaryOperator() }
    
}

func isNotBinaryOperator(_ prevNode:MTMathAtom?) -> Bool {
    guard let prevNode = prevNode else { return true }
    return prevNode.type.isNotBinaryOperator()
}

// MARK: - MTFraction

public class MTFraction: MTMathAtom {
    public var hasRule: Bool = true
    public var leftDelimiter = ""
    public var rightDelimiter = ""
    public var numerator: MTMathList?
    public var denominator: MTMathList?

    // Continued fraction properties
    public var isContinuedFraction: Bool = false
    public var alignment: String = "c"  // "l", "r", "c" for left, right, center
    
    init(_ frac: MTFraction?) {
        super.init(frac)
        self.type = .fraction
        if let frac = frac {
            self.numerator = MTMathList(frac.numerator)
            self.denominator = MTMathList(frac.denominator)
            self.hasRule = frac.hasRule
            self.leftDelimiter = frac.leftDelimiter
            self.rightDelimiter = frac.rightDelimiter
            self.isContinuedFraction = frac.isContinuedFraction
            self.alignment = frac.alignment
        }
    }
    
    init(hasRule rule:Bool = true) {
        super.init()
        self.type = .fraction
        self.hasRule = rule
    }
    
    override public var description: String {
        var string = self.hasRule ? "\\frac" : "\\atop"
        if !self.leftDelimiter.isEmpty {
            string += "[\(self.leftDelimiter)]"
        }
        if !self.rightDelimiter.isEmpty {
            string += "[\(self.rightDelimiter)]"
        }
        string += "{\(self.numerator?.description ?? "placeholder")}{\(self.denominator?.description ?? "placeholder")}"
        if self.superScript != nil {
            string += "^{\(self.superScript!.description)}"
        }
        if self.subScript != nil {
            string += "_{\(self.subScript!.description)}"
        }
        return string
    }
    
    override public var finalized: MTMathAtom {
        let newFrac = super.finalized as! MTFraction
        newFrac.numerator = newFrac.numerator?.finalized
        newFrac.denominator = newFrac.denominator?.finalized
        return newFrac
    }
    
}

// MARK: - MTRadical
/** An atom of type radical (square root). */
public class MTRadical: MTMathAtom {
    /// Denotes the term under the square root sign
    public var radicand:  MTMathList?
    
    /// Denotes the degree of the radical, i.e. the value to the top left of the radical sign
    /// This can be null if there is no degree.
    public var degree:  MTMathList?
    
    init(_ rad:MTRadical?) {
        super.init(rad)
        self.type = .radical
        self.radicand = MTMathList(rad?.radicand)
        self.degree = MTMathList(rad?.degree)
        self.nucleus = ""
    }
    
    override init() {
        super.init()
        self.type = .radical
        self.nucleus = ""
    }
    
    override public var description: String {
        var string = "\\sqrt"
        if self.degree != nil {
            string += "[\(self.degree!.description)]"
        }
        if self.radicand != nil {
            string += "{\(self.radicand?.description ?? "placeholder")}"
        }
        if self.superScript != nil {
            string += "^{\(self.superScript!.description)}"
        }
        if self.subScript != nil {
            string += "_{\(self.subScript!.description)}"
        }
        return string
    }
    
    override public var finalized: MTMathAtom {
        let newRad = super.finalized as! MTRadical
        newRad.radicand = newRad.radicand?.finalized
        newRad.degree = newRad.degree?.finalized
        return newRad
    }
}

// MARK: - MTLargeOperator
/** A `MTMathAtom` of type `kMTMathAtom.largeOperator`. */
public class MTLargeOperator: MTMathAtom {
    
    /** Indicates whether the limits (if present) should be displayed
     above and below the operator in display mode.  If limits is false
     then the limits (if present) are displayed like a regular subscript/superscript.
     */
    public var limits: Bool = false
    
    init(_ op:MTLargeOperator?) {
        super.init(op)
        self.type = .largeOperator
        self.limits = op!.limits
    }
    
    init(value: String, limits: Bool) {
        super.init(type: .largeOperator, value: value)
        self.limits = limits
    }
}

// MARK: - MTInner
/** An inner atom. This denotes an atom which contains a math list inside it. An inner atom
 has optional boundaries. Note: Only one boundary may be present, it is not required to have
 both. */
public class MTInner: MTMathAtom {
    /// The inner math list
    public var innerList: MTMathList?
    /// The left boundary atom. This must be a node of type kMTMathAtomBoundary
    public var leftBoundary: MTMathAtom? {
        didSet {
            if let left = leftBoundary, left.type != .boundary {
                leftBoundary = nil
                NSException(name: NSExceptionName(rawValue: "Error"), reason: "Left boundary must be of type .boundary").raise()
            }
        }
    }
    /// The right boundary atom. This must be a node of type kMTMathAtomBoundary
    public var rightBoundary: MTMathAtom? {
        didSet {
            if let right = rightBoundary, right.type != .boundary {
                rightBoundary = nil
                NSException(name: NSExceptionName(rawValue: "Error"), reason: "Right boundary must be of type .boundary").raise()
            }
        }
    }

    /// Optional explicit delimiter height (in points). When set, this overrides the automatic
    /// delimiter sizing based on inner content. Used by \big, \Big, \bigg, \Bigg commands.
    public var delimiterHeight: CGFloat?

    /// The TeX class of the whole atom for spacing, if not inner (`\mathbin{...}`, `\mathrel{...}` and
    /// the like give a group without boundaries the class of their command)
    public var atomClass: MTMathAtomType?

    init(_ inner:MTInner?) {
        super.init(inner)
        self.type = .inner
        self.innerList = MTMathList(inner?.innerList)
        // A missing boundary stays missing (MTMathAtom(nil) is an empty atom, not nil)
        self.leftBoundary = inner?.leftBoundary.map { MTMathAtom($0) }
        self.rightBoundary = inner?.rightBoundary.map { MTMathAtom($0) }
        self.delimiterHeight = inner?.delimiterHeight
        self.atomClass = inner?.atomClass
    }
    
    override init() {
        super.init()
        self.type = .inner
    }
    
    override public var description: String {
        var string = "\\inner"
        if self.leftBoundary != nil {
            string += "[\(self.leftBoundary!.nucleus)]"
        }
        string += "{\(self.innerList!.description)}"
        if self.rightBoundary != nil {
            string += "[\(self.rightBoundary!.nucleus)]"
        }
        if self.superScript != nil {
            string += "^{\(self.superScript!.description)}"
        }
        if self.subScript != nil {
            string += "_{\(self.subScript!.description)}"
        }
        return string
    }
    
    override public var finalized: MTMathAtom {
        let newInner = super.finalized as! MTInner
        newInner.innerList = newInner.innerList?.finalized
        return newInner
    }
}

// MARK: - MTOverUnderDecoration

/** What an `MTOverLine` or `MTUnderLine` draws over or under its list. */
public enum MTOverUnderDecoration: Equatable {
    /// A rule (`\overline`, `\underline`)
    case line
    /// A horizontal curly brace (`\overbrace`, `\underbrace`); the script on that side is a label
    case brace
    /// Nothing: the script on that side is set above or below the list (`\overset`, `\underset`, `\stackrel`)
    case nothing
    /// An extensible arrow as wide as its labels, over an empty list (`\xrightarrow[below]{above}` and the like)
    case arrow(MTExtensibleArrow)
    /// An extensible arrow as wide as the list (`\underrightarrow`, `\underleftarrow`, `\underleftrightarrow`).
    /// The script on that side is set beyond it like a limit, as MathLive does for these commands.
    case stretchedArrow(MTExtensibleArrow)
    /// A horizontal line with a tick at each end, as wide as the list (`\overlinesegment`, `\underlinesegment`);
    /// the script on that side is set beyond it like a limit
    case segment
    /// A horizontal arc, a curly brace without the point, as wide as the list (`\overgroup`, `\undergroup`);
    /// the script on that side is set beyond it like a limit
    case group

    /// The scripts are part of the construct (labels, set above and below) rather than scripts beside it
    public var setsOwnScripts: Bool { self != .line }
}

/** The extensible arrows, named by their command. */
public enum MTExtensibleArrow: String, CaseIterable {
    case right = "xrightarrow", left = "xleftarrow", leftRight = "xleftrightarrow"
    case doubleRight = "xRightarrow", doubleLeft = "xLeftarrow", doubleLeftRight = "xLeftrightarrow"
    case mapsTo = "xmapsto"

    /// The arrow character
    var character: UniChar {
        switch self {
        case .right: return 0x2192
        case .left: return 0x2190
        case .leftRight: return 0x2194
        case .doubleRight: return 0x21D2
        case .doubleLeft: return 0x21D0
        case .doubleLeftRight: return 0x21D4
        case .mapsTo: return 0x21A6
        }
    }

    /// Where the arrow is a straight shaft, as fractions of its width: it is lengthened there
    var shafts: [CGFloat] {
        switch self {
        case .right, .doubleRight: return [0.35]
        case .left, .doubleLeft: return [0.65]
        case .leftRight, .doubleLeftRight: return [0.5]
        case .mapsTo: return [0.4]
        }
    }
}

// MARK: - MTOverLIne
/** An atom with a line over the contained math list. */
public class MTOverLine: MTMathAtom {
    public var innerList:  MTMathList?
    /// What is drawn over the list (a line by default)
    public var decoration = MTOverUnderDecoration.line
    /// The TeX class of the whole construct for spacing, if not ordinary (`\stackrel` and the
    /// extensible arrows are relations, `\overset` takes the class of a one-atom base)
    public var atomClass: MTMathAtomType?
    /// Draw a horizontal curly brace over the list instead of a line (`\overbrace`).
    /// The superscript is then set above the brace as a label.
    public var isBrace: Bool {
        get { decoration == .brace }
        set { decoration = newValue ? .brace : .line }
    }
    
    override public var finalized: MTMathAtom {
        let newOverline = MTOverLine(self)
        newOverline.innerList = newOverline.innerList?.finalized
        return newOverline
    }
    
    init(_ over: MTOverLine?) {
        super.init(over)
        self.type = .overline
        self.innerList = MTMathList(over!.innerList)
        self.decoration = over?.decoration ?? .line
        self.atomClass = over?.atomClass
    }
    
    override init() {
        super.init()
        self.type = .overline
    }
}

// MARK: - MTUnderLine
/** An atom with a line under the contained math list. */
public class MTUnderLine: MTMathAtom {
    public var innerList:  MTMathList?
    /// What is drawn under the list (a line by default; never an arrow as wide as its labels)
    public var decoration = MTOverUnderDecoration.line
    /// The TeX class of the whole construct for spacing, if not ordinary (`\underset` takes the
    /// class of a one-atom base)
    public var atomClass: MTMathAtomType?
    /// Draw a horizontal curly brace under the list instead of a line (`\underbrace`).
    /// The subscript is then set below the brace as a label.
    public var isBrace: Bool {
        get { decoration == .brace }
        set { decoration = newValue ? .brace : .line }
    }
    
    override public var finalized: MTMathAtom {
        let newUnderline = super.finalized as! MTUnderLine
        newUnderline.innerList = newUnderline.innerList?.finalized
        return newUnderline
    }
    
    init(_ under: MTUnderLine?) {
        super.init(under)
        self.type = .underline
        self.innerList = MTMathList(under?.innerList)
        self.decoration = under?.decoration ?? .line
        self.atomClass = under?.atomClass
    }
    
    override init() {
        super.init()
        self.type = .underline
    }
}

// MARK: - MTAccent

public class MTAccent: MTMathAtom {
    public var innerList:  MTMathList?
    /// Indicates if this accent should use stretchy arrow behavior (for \overrightarrow, etc.)
    /// vs short accent behavior (for \vec). Only applies to arrow accents.
    public var isStretchy: Bool = false
    /// Indicates if this accent should use wide stretching behavior (for \widehat, \widetilde)
    /// vs regular fixed-size accent behavior (for \hat, \tilde).
    public var isWide: Bool = false

    override public var finalized: MTMathAtom {
        let newAccent = super.finalized as! MTAccent
        newAccent.innerList = newAccent.innerList?.finalized
        newAccent.isStretchy = self.isStretchy
        newAccent.isWide = self.isWide
        return newAccent
    }

    init(_ accent: MTAccent?) {
        super.init(accent)
        self.type = .accent
        self.innerList = MTMathList(accent?.innerList)
        self.isStretchy = accent?.isStretchy ?? false
        self.isWide = accent?.isWide ?? false
    }

    init(value: String) {
        super.init()
        self.type = .accent
        self.nucleus = value
    }
}

// MARK: - MTMathSpace
/** An atom representing space.
 Note: None of the usual fields of the `MTMathAtom` apply even though this
 class inherits from `MTMathAtom`. i.e. it is meaningless to have a value
 in the nucleus, subscript or superscript fields. */
public class MTMathSpace: MTMathAtom {
    /** The amount of space represented by this object in mu units. */
    public var space: CGFloat = 0
    
    /// Creates a new `MTMathSpace` with the given spacing.
    /// - parameter space: The amount of space in mu units.
    init(_ space: MTMathSpace?) {
        super.init(space)
        self.type = .space
        self.space = space?.space ?? 0
    }
    
    init(space:CGFloat) {
        super.init()
        self.type = .space
        self.space = space
    }
}

/**
 Layout conventions of the typesetter. Choose them with `MTLayoutConventions.current`.
 */
public enum MTLayoutConventions {
    /// Numerators, denominators and limits in text (inline) style keep the size of the surrounding
    /// text, and the limits of operators like `\sum` and `\lim` go above and below them. Easy to read,
    /// but inline formulas make taller lines.
    case readable
    /// As in TeX and KaTeX: numerators and denominators are one style smaller (script size in text
    /// style), limits go to the side of the operator in text style, and a fraction has the null delimiter
    /// space (0.12em) on each side. Inline formulas stay close to the height of the text around them.
    case tex

    /// The conventions used for typesetting (labels, images). Set it once, before typesetting.
    public static var current: MTLayoutConventions {
        get { lock.lock(); defer { lock.unlock() }; return _current }
        set { lock.lock(); defer { lock.unlock() }; _current = newValue }
    }
    private static var _current: MTLayoutConventions = .readable
    private static let lock = NSLock()
}

/**
 Styling of a line of math
 */
public enum MTLineStyle:Int, Comparable {
    /// Display style
    case display
    /// Text style (inline)
    case text
    /// Script style (for sub/super scripts)
    case script
    /// Script script style (for scripts of scripts)
    case scriptOfScript
    
    public func inc() -> MTLineStyle {
        let raw = self.rawValue + 1
        if let style = MTLineStyle(rawValue: raw) { return style }
        return .display
    }
    
    public var isNotScript:Bool { self < .script }
    public static func < (lhs: MTLineStyle, rhs: MTLineStyle) -> Bool { lhs.rawValue < rhs.rawValue }
}

// MARK: - MTMathStyle
/** An atom representing a style change.
 Note: None of the usual fields of the `MTMathAtom` apply even though this
 class inherits from `MTMathAtom`. i.e. it is meaningless to have a value
 in the nucleus, subscript or superscript fields. */
public class MTMathStyle: MTMathAtom {
    public var style: MTLineStyle = .display
    
    init(_ style:MTMathStyle?) {
        super.init(style)
        self.type = .style
        self.style = style!.style
    }
    
    init(style:MTLineStyle) {
        super.init()
        self.type = .style
        self.style = style
    }
}

// MARK: - MTMathSize
/** An atom representing a size change (\tiny ... \Huge), which applies to the rest of the list.
 Note: None of the usual fields of the `MTMathAtom` apply even though this
 class inherits from `MTMathAtom`. i.e. it is meaningless to have a value
 in the nucleus, subscript or superscript fields. */
public class MTMathSize: MTMathAtom {
    /// The font size relative to `\normalsize`, e.g. 1.2 for `\large`.
    public var size: CGFloat = 1
    /// The factor the typesetter scales the font of the list by. It is `size` divided by the size the list
    /// itself has: `MTMathListBuilder` sets it, so `\small` in the numerator of `\Large\frac` is 0.9 of
    /// `\normalsize`, not 0.9 of `\Large`. An atom made directly scales its list by `size`.
    public var scale: CGFloat = 1

    init(_ size:MTMathSize?) {
        super.init(size)
        self.type = .size
        self.size = size!.size
        self.scale = size!.scale
    }

    init(size:CGFloat) {
        super.init()
        self.type = .size
        self.size = size
        self.scale = size
    }
}

// MARK: - MTMathColor
/** An atom representing an color element.
 Note: None of the usual fields of the `MTMathAtom` apply even though this
 class inherits from `MTMathAtom`. i.e. it is meaningless to have a value
 in the nucleus, subscript or superscript fields. */
public class MTMathColor: MTMathAtom {
    public var colorString:String=""
    public var innerList:MTMathList?
    
    init(_ color: MTMathColor?) {
        super.init(color)
        self.type = .color
        self.colorString = color?.colorString ?? ""
        self.innerList = MTMathList(color?.innerList)
    }
    
    override init() {
        super.init()
        self.type = .color
    }
    
    public override var string: String {
        "\\color{\(self.colorString)}{\(self.innerList!.string)}"
    }
    
    override public var finalized: MTMathAtom {
        let newColor = super.finalized as! MTMathColor
        newColor.innerList = newColor.innerList?.finalized
        return newColor
    }
}

// MARK: - MTMathTextColor
/** An atom representing an textcolor element.
 Note: None of the usual fields of the `MTMathAtom` apply even though this
 class inherits from `MTMathAtom`. i.e. it is meaningless to have a value
 in the nucleus, subscript or superscript fields. */
public class MTMathTextColor: MTMathAtom {
    public var colorString:String=""
    public var innerList:MTMathList?

    init(_ color: MTMathTextColor?) {
        super.init(color)
        self.type = .textcolor
        self.colorString = color?.colorString ?? ""
        self.innerList = MTMathList(color?.innerList)
    }

    override init() {
        super.init()
        self.type = .textcolor
    }

    public override var string: String {
        "\\textcolor{\(self.colorString)}{\(self.innerList!.string)}"
    }

    override public var finalized: MTMathAtom {
        let newColor = super.finalized as! MTMathTextColor
        newColor.innerList = newColor.innerList?.finalized
        return newColor
    }
}

// MARK: - MTMathColorbox
/** An atom representing an colorbox element.
 Note: None of the usual fields of the `MTMathAtom` apply even though this
 class inherits from `MTMathAtom`. i.e. it is meaningless to have a value
 in the nucleus, subscript or superscript fields. */
public class MTMathColorbox: MTMathAtom {
    public var colorString=""
    public var innerList:MTMathList?
    
    init(_ cbox: MTMathColorbox?) {
        super.init(cbox)
        self.type = .colorBox
        self.colorString = cbox?.colorString ?? ""
        self.innerList = MTMathList(cbox?.innerList)
    }
    
    override init() {
        super.init()
        self.type = .colorBox
    }
    
    public override var string: String {
        "\\colorbox{\(self.colorString)}{\(self.innerList!.string)}"
    }
    
    override public var finalized: MTMathAtom {
        let newColor = super.finalized as! MTMathColorbox
        newColor.innerList = newColor.innerList?.finalized
        return newColor
    }
}

// MARK: - MTBoxed
/** An atom representing a boxed math list (`\boxed`): the list is typeset in display
 style with a frame around it, as LaTeX does with `\fbox`. */
public class MTBoxed: MTMathAtom {
    public var innerList: MTMathList?

    init(_ boxed: MTBoxed?) {
        super.init(boxed)
        self.type = .boxed
        self.innerList = MTMathList(boxed?.innerList)
    }

    override init() {
        super.init()
        self.type = .boxed
    }

    public override var string: String {
        "\\boxed{\(self.innerList?.string ?? "")}"
    }

    override public var finalized: MTMathAtom {
        let newBoxed = super.finalized as! MTBoxed
        newBoxed.innerList = newBoxed.innerList?.finalized
        return newBoxed
    }
}

// MARK: - MTMathChoice
/** An atom representing `\mathchoice{D}{T}{S}{SS}`: four math lists, for display, text, script
 and scriptscript style. As in TeX, the choice is made when the atom is typeset, by the style in
 effect there, and the chosen list takes the place of the atom.
 Note: The nucleus, subscript and superscript fields of the `MTMathAtom` do not apply. */
public class MTMathChoice: MTMathAtom {
    public var display: MTMathList?
    public var text: MTMathList?
    public var script: MTMathList?
    public var scriptScript: MTMathList?

    init(_ choice: MTMathChoice?) {
        super.init(choice)
        self.type = .mathChoice
        self.display = MTMathList(choice?.display)
        self.text = MTMathList(choice?.text)
        self.script = MTMathList(choice?.script)
        self.scriptScript = MTMathList(choice?.scriptScript)
    }

    override init() {
        super.init()
        self.type = .mathChoice
    }

    /// The list typeset in the given style
    public func list(for style: MTLineStyle) -> MTMathList? {
        switch style {
        case .display: return display
        case .text: return text
        case .script: return script
        case .scriptOfScript: return scriptScript
        }
    }

    public override var description: String {
        "\\mathchoice{\(display?.description ?? "")}{\(text?.description ?? "")}{\(script?.description ?? "")}{\(scriptScript?.description ?? "")}"
    }

    public override var string: String {
        "\\mathchoice{\(display?.string ?? "")}{\(text?.string ?? "")}{\(script?.string ?? "")}{\(scriptScript?.string ?? "")}"
    }

    override public var finalized: MTMathAtom {
        let newChoice = super.finalized as! MTMathChoice
        newChoice.display = newChoice.display?.finalized
        newChoice.text = newChoice.text?.finalized
        newChoice.script = newChoice.script?.finalized
        newChoice.scriptScript = newChoice.scriptScript?.finalized
        return newChoice
    }
}

// MARK: - MTDimension
/** A dimension as it is written in LaTeX, such as `0.3em` or `-2pt`.

 Units tied to the font scale with it. The absolute units are taken in a 10pt font, as MathLive
 does: a point is a tenth of an em, so a formula keeps its proportions at any font size. */
public struct MTDimension: Equatable {
    public enum Unit: String, CaseIterable {
        case em, ex, mu, pt, px, mm, cm, `in`, bp, pc, dd
    }

    public var value: CGFloat
    public var unit: Unit

    public init(_ value: CGFloat, _ unit: Unit) {
        self.value = value
        self.unit = unit
    }

    /// Reads a number with an optional unit, such as `-0.5em`, `.1 em` or `3` (points, as in TeX).
    /// Returns nil if the string is not a dimension.
    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        let number = trimmed.prefix { $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-" || $0 == "+") }
        guard let value = Double(number) else { return nil }
        let unitName = trimmed.dropFirst(number.count).trimmingCharacters(in: .whitespaces).lowercased()
        if unitName.isEmpty {
            self.init(CGFloat(value), .pt)
        } else if let unit = Unit(rawValue: unitName) {
            self.init(CGFloat(value), unit)
        } else {
            return nil
        }
    }

    /// TeX points per unit for the absolute units
    private static let pointsPerUnit: [Unit: CGFloat] = [
        .pt: 1, .px: 3.0 / 4, .mm: 7227.0 / 2540, .cm: 7227.0 / 254, .in: 72.27,
        .bp: 803.0 / 800, .pc: 12, .dd: 1238.0 / 1157,
    ]

    /// The length in a font of size `fontSize` whose x-height is `xHeight`
    public func length(fontSize: CGFloat, xHeight: CGFloat) -> CGFloat {
        switch unit {
        case .em: return value * fontSize
        case .ex: return value * xHeight
        case .mu: return value * fontSize / 18
        default: return value * fontSize / 10 * (Self.pointsPerUnit[unit] ?? 1)
        }
    }

    public var string: String {
        // Plain decimal, never an exponent, which `init?(string:)` could not read back
        var number = String(format: "%.10f", Double(value))
        while number.hasSuffix("0") { number.removeLast() }
        if number.hasSuffix(".") { number.removeLast() }
        if number == "-0" { number = "0" }
        return number + unit.rawValue
    }
}

// MARK: - MTEnclose

/** The lines `MTEnclose` draws: the notations of MathML's `menclose`, which `\enclose` names. */
public struct MTEncloseNotation: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let box = MTEncloseNotation(rawValue: 1 << 0)
    public static let roundedBox = MTEncloseNotation(rawValue: 1 << 1)
    public static let circle = MTEncloseNotation(rawValue: 1 << 2)
    public static let top = MTEncloseNotation(rawValue: 1 << 3)
    public static let bottom = MTEncloseNotation(rawValue: 1 << 4)
    public static let left = MTEncloseNotation(rawValue: 1 << 5)
    public static let right = MTEncloseNotation(rawValue: 1 << 6)
    public static let horizontalStrike = MTEncloseNotation(rawValue: 1 << 7)
    public static let verticalStrike = MTEncloseNotation(rawValue: 1 << 8)
    public static let upDiagonalStrike = MTEncloseNotation(rawValue: 1 << 9)
    public static let downDiagonalStrike = MTEncloseNotation(rawValue: 1 << 10)

    /// The lines around the list, which take up the thickness of a line on each side
    static let frames: MTEncloseNotation = [.box, .roundedBox, .circle, .top, .bottom, .left, .right]

    /// The names `\enclose` takes, in the order they are written back
    static let names: [(String, MTEncloseNotation)] = [
        ("box", .box), ("roundedbox", .roundedBox), ("circle", .circle),
        ("top", .top), ("bottom", .bottom), ("left", .left), ("right", .right),
        ("horizontalstrike", .horizontalStrike), ("verticalstrike", .verticalStrike),
        ("updiagonalstrike", .upDiagonalStrike), ("downdiagonalstrike", .downDiagonalStrike),
    ]

    /// Reads a list of notation names separated by spaces or commas. `madruwb` and `actuarial`
    /// are two sides of a box; names that are not drawn (`longdiv`, `phasorangle`,
    /// `updiagonalarrow`) and unknown ones are left out, as MathLive leaves out unknown ones.
    public init(names: String) {
        self = []
        for name in names.lowercased().split(whereSeparator: { $0 == "," || $0 == " " }) {
            if let notation = Self.names.first(where: { $0.0 == name })?.1 {
                insert(notation)
            } else if name == "madruwb" {
                insert([.bottom, .right])
            } else if name == "actuarial" {
                insert([.top, .right])
            }
        }
    }

    /// The notation names, separated by spaces
    public var string: String {
        Self.names.filter { contains($0.1) }.map { $0.0 }.joined(separator: " ")
    }
}

/** The command an `MTEnclose` was written with. */
public enum MTEncloseCommand: String {
    case cancel, bcancel, xcancel, enclose, bbox

    /// `\cancel`, `\bcancel` and `\xcancel` strike their argument without adding space around it
    var isCancel: Bool { self == .cancel || self == .bcancel || self == .xcancel }
}

/** How the lines of an `MTEnclose` are drawn. */
public enum MTEncloseLineStyle: String {
    case solid, dashed, dotted
}

/** An atom representing a math list with lines over or around it, from MathJax and MathLive:
 `\cancel`, `\bcancel` and `\xcancel` strike the list, `\enclose{notation}[style]{...}` draws the
 notations of MathML's `menclose`, and `\bbox[padding,border: ...,background]{...}` puts it in a box
 with an optional border and background. Colors are hex colors (`#ff0000`), as for `\color`; a
 color written another way is kept for `string` but not drawn. */
public class MTEnclose: MTMathAtom {
    public var command = MTEncloseCommand.enclose
    public var notation: MTEncloseNotation = []
    public var innerList: MTMathList?
    /// Space between the list and the lines; nil for none with `\cancel` and 0.3em otherwise
    public var padding: MTDimension?
    /// Thickness of the lines; nil for the thickness of a fraction rule
    public var lineWidth: MTDimension?
    public var lineStyle = MTEncloseLineStyle.solid
    /// Color of the lines; nil for the text color
    public var colorString: String?
    /// Color behind the list; nil for none
    public var backgroundColorString: String?

    init(_ enclose: MTEnclose?) {
        super.init(enclose)
        self.type = .enclose
        self.command = enclose?.command ?? .enclose
        self.notation = enclose?.notation ?? []
        self.innerList = MTMathList(enclose?.innerList)
        self.padding = enclose?.padding
        self.lineWidth = enclose?.lineWidth
        self.lineStyle = enclose?.lineStyle ?? .solid
        self.colorString = enclose?.colorString
        self.backgroundColorString = enclose?.backgroundColorString
    }

    override init() {
        super.init()
        self.type = .enclose
    }

    /// Scripts are set after the box, as for an ordinary atom
    override func isScriptAllowed() -> Bool { true }

    /// The LaTeX for this atom around `body`, the LaTeX of its list
    func latex(withBody body: String) -> String {
        switch command {
        case .cancel, .bcancel, .xcancel:
            return "\\\(command.rawValue){\(body)}"
        case .enclose:
            var style = [String]()
            if let backgroundColorString {
                style.append("mathbackground=\"\(backgroundColorString)\"")
            }
            if lineWidth != nil || lineStyle != .solid {
                style.append([lineWidth?.string, lineStyle.rawValue, colorString ?? "currentColor"].compactMap { $0 }.joined(separator: " "))
            } else if let colorString {
                style.append("mathcolor=\"\(colorString)\"")
            }
            if let padding {
                style.append("padding=\"\(padding.string)\"")
            }
            let options = style.isEmpty ? "" : "[\(style.joined(separator: ","))]"
            return "\\enclose{\(notation.string)}\(options){\(body)}"
        case .bbox:
            var options = [String]()
            if let padding {
                options.append(padding.string)
            }
            if notation.contains(.box) {
                options.append("border: " + [lineWidth?.string, lineStyle.rawValue, colorString].compactMap { $0 }.joined(separator: " "))
            }
            if let backgroundColorString {
                options.append(backgroundColorString)
            }
            return "\\bbox" + (options.isEmpty ? "" : "[\(options.joined(separator: ","))]") + "{\(body)}"
        }
    }

    public override var string: String {
        latex(withBody: self.innerList?.string ?? "")
    }

    override public var finalized: MTMathAtom {
        let newEnclose = super.finalized as! MTEnclose
        newEnclose.innerList = newEnclose.innerList?.finalized
        return newEnclose
    }
}

// MARK: - MTRule
/** An atom representing a filled rectangle (`\rule[raise]{width}{height}`), drawn in the text color
 from `raise` above the baseline. */
public class MTRule: MTMathAtom {
    public var width = MTDimension(0, .pt)
    public var height = MTDimension(0, .pt)
    /// Distance from the baseline to the bottom of the rectangle; nil for none
    public var raise: MTDimension?

    init(_ rule: MTRule?) {
        super.init(rule)
        self.type = .rule
        self.width = rule?.width ?? MTDimension(0, .pt)
        self.height = rule?.height ?? MTDimension(0, .pt)
        self.raise = rule?.raise
    }

    override init() {
        super.init()
        self.type = .rule
    }

    /// Scripts are set after the rule, as for an ordinary atom
    override func isScriptAllowed() -> Bool { true }

    public override var string: String {
        "\\rule" + (raise.map { "[\($0.string)]" } ?? "") + "{\(width.string)}{\(height.string)}"
    }
}

// MARK: - MTRaiseBox

/** The command an `MTRaiseBox` was written with. */
public enum MTRaiseBoxCommand: String {
    /// `\raisebox{distance}{text}`, LaTeX's, whose argument is text
    case raisebox
    /// `\raise{distance}{body}` as MathLive writes it, or TeX's `\raise<distance>\hbox{text}`
    case raise
    /// `\lower{distance}{body}` as MathLive writes it, or TeX's `\lower<distance>\hbox{text}`
    case lower
}

/** An atom representing a math list moved up (`\raisebox`, `\raise`) or down (`\lower`) by a distance. */
public class MTRaiseBox: MTMathAtom {
    public var command = MTRaiseBoxCommand.raisebox
    /// The distance as written: up for `\raisebox` and `\raise`, down for `\lower`
    public var distance = MTDimension(0, .pt)
    /// The height and depth the box is given (`\raisebox{distance}[height][depth]{text}`); nil for its own
    public var height: MTDimension?
    public var depth: MTDimension?
    public var innerList: MTMathList?

    init(_ box: MTRaiseBox?) {
        super.init(box)
        self.type = .raiseBox
        self.command = box?.command ?? .raisebox
        self.distance = box?.distance ?? MTDimension(0, .pt)
        self.height = box?.height
        self.depth = box?.depth
        self.innerList = MTMathList(box?.innerList)
    }

    override init() {
        super.init()
        self.type = .raiseBox
    }

    /// Scripts are set after the box, as for an ordinary atom
    override func isScriptAllowed() -> Bool { true }

    /// How far the list is moved up; negative for down
    var shiftUp: MTDimension {
        command == .lower ? MTDimension(-distance.value, distance.unit) : distance
    }

    /// The LaTeX for this atom around `body`, the LaTeX of its list
    func latex(withBody body: String) -> String {
        "\\\(command.rawValue){\(distance.string)}" + (height.map { "[\($0.string)]" } ?? "")
            + (depth.map { "[\($0.string)]" } ?? "") + "{\(body)}"
    }

    public override var string: String {
        latex(withBody: self.innerList?.string ?? "")
    }

    override public var finalized: MTMathAtom {
        let newBox = super.finalized as! MTRaiseBox
        newBox.innerList = newBox.innerList?.finalized
        return newBox
    }
}

/**
    Alignment for a column of MTMathTable
 */
public enum MTColumnAlignment {
    case left
    case center
    case right
}

// MARK: - MTMathTable
/** An atom representing an table element. This atom is not like other
 atoms and is not present in TeX. We use it to represent the `\halign` command
 in TeX with some simplifications. This is used for matrices, equation
 alignments and other uses of multiline environments.
 
 The cells in the table are represented as a two dimensional array of
 `MTMathList` objects. The `MTMathList`s could be empty to denote a missing
 value in the cell. Additionally an array of alignments indicates how each
 column will be aligned.
 */
public class MTMathTable: MTMathAtom {
    /// The alignment for each column (left, right, center). The default alignment
    /// for a column (if not set) is center.
    public var alignments = [MTColumnAlignment]()
    /// The cells in the table as a two dimensional array.
    public var cells = [[MTMathList]]()
    /// The name of the environment that this table denotes.
    public var environment = ""
    /// Spacing between each column in mu units.
    public var interColumnSpacing: CGFloat = 0
    /// Additional spacing between rows in jots (one jot is 0.3 times font size).
    /// If the additional spacing is 0, then normal row spacing is used are used.
    public var interRowAdditionalSpacing: CGFloat = 0
    
    override public var finalized: MTMathAtom {
        let table = super.finalized as! MTMathTable
        // Assign through the table: `for var row in table.cells` changed a copy of each row, so cells
        // were never finalized (a minus at the start of a cell stayed a binary operator, "− 1")
        for row in table.cells.indices {
            for column in table.cells[row].indices {
                table.cells[row][column] = table.cells[row][column].finalized
            }
        }
        return table
    }
    
    init(environment: String?) {
        super.init()
        self.type = .table
        self.environment = environment ?? ""
    }
    
    init(_ table:MTMathTable) {
        super.init(table)
        self.type = .table
        self.alignments = table.alignments
        self.interRowAdditionalSpacing = table.interRowAdditionalSpacing
        self.interColumnSpacing = table.interColumnSpacing
        self.environment = table.environment
        var cellCopy = [[MTMathList]]()
        for row in table.cells {
            var newRow = [MTMathList]()
            for col in row {
                newRow.append(MTMathList(col)!)
            }
            cellCopy.append(newRow)
        }
        self.cells = cellCopy
    }
    
    override init() {
        super.init()
        self.type = .table
    }
    
    /// Set the value of a given cell. The table is automatically resized to contain this cell.
    public func set(cell list: MTMathList, forRow row:Int, column:Int) {
        if self.cells.count <= row {
            for _ in self.cells.count...row {
                self.cells.append([])
            }
        }
        let rows = self.cells[row].count
        if rows <= column {
            for _ in rows...column {
                self.cells[row].append(MTMathList())
            }
        }
        self.cells[row][column] = list
    }
    
    /// Set the alignment of a particular column. The table is automatically resized to
    /// contain this column and any new columns added have their alignment set to center.
    public func set(alignment: MTColumnAlignment, forColumn col: Int) {
        if self.alignments.count <= col {
            for _ in self.alignments.count...col {
                self.alignments.append(MTColumnAlignment.center)
            }
        }
        
        self.alignments[col] = alignment
    }
    
    /// Gets the alignment for a given column. If the alignment is not specified it defaults
    /// to center.
    public func get(alignmentForColumn col: Int) -> MTColumnAlignment {
        if self.alignments.count <= col {
            return MTColumnAlignment.center
        } else {
            return self.alignments[col]
        }
    }
    
    public var numColumns: Int {
        var numberOfCols = 0
        for row in self.cells {
            numberOfCols = max(numberOfCols, row.count)
        }
        return numberOfCols
    }
    
    public var numRows: Int { self.cells.count }
}

// MARK: - MTMathList

extension MTMathList {
    public override var description: String { self.atoms.description }
    /// converts the MTMathList to a string form. Note: This is not the LaTeX form.
    public var string: String { self.description }
}

/** A representation of a list of math objects.

    This list can be constructed directly or built with
    the help of the MTMathListBuilder. It is not required that the mathematics represented make sense
    (i.e. this can represent something like "x 2 = +". This list can be used for display using MTLine
    or can be a list of tokens to be used by a parser after finalizedMathList is called.
 
    Note: This class is for **advanced** usage only.
 */
public class MTMathList : NSObject {
    
    init?(_ list:MTMathList?) {
        guard let list = list else { return nil }
        for atom in list.atoms {
            self.atoms.append(atom.copy())
        }
    }

    /// A list of MathAtoms
    public var atoms = [MTMathAtom]()
    
    /// Create a new math list as a final expression and update atoms
    /// by combining like atoms that occur together and converting unary operators to binary operators.
    /// This function does not modify the current MTMathList
    public var finalized: MTMathList {
        let finalizedList = MTMathList()
        let zeroRange = NSMakeRange(0, 0)
        
        // The previous atom for TeX's rules 5 and 6. Style changes and spaces are not atoms in TeX,
        // so "\textstyle -1" (the start of a matrix cell) or "a\quad -" don't count them.
        var prevNode: MTMathAtom? = nil
        // The atom added last, for index ranges and joining digits into one number
        var lastAdded: MTMathAtom? = nil
        for atom in self.atoms {
            let newNode = atom.finalized
            
            if NSEqualRanges(zeroRange, atom.indexRange) {
                // CRITICAL FIX: Check if prevNode has a valid range location before using it
                // If location is NSNotFound, treat as if there's no prevNode
                // This prevents negative overflow when creating NSMakeRange
                let index: Int
                if lastAdded == nil || lastAdded!.indexRange.location == NSNotFound {
                    index = 0
                } else {
                    // Additional safety: check for potential overflow
                    let location = lastAdded!.indexRange.location
                    let length = lastAdded!.indexRange.length
                    // If either value is suspicious (negative or too large), reset to 0
                    if location < 0 || length < 0 || location > Int.max - length {
                        index = 0
                    } else {
                        index = location + length
                    }
                }
                newNode.indexRange = NSMakeRange(index, 1)
            }
            
            switch newNode.type {
            case .binaryOperator:
                if isNotBinaryOperator(prevNode)  {
                    newNode.type = .unaryOperator
                }
            case .relation, .punctuation, .close:
                if prevNode != nil && prevNode!.type == .binaryOperator {
                    prevNode!.type = .unaryOperator
                }
            case .number:
                if let lastAdded, lastAdded.type == .number && lastAdded.subScript == nil && lastAdded.superScript == nil {
                    lastAdded.fuse(with: newNode)
                    continue // skip the current node, we are done here.
                }
            default: break
            }
            finalizedList.add(newNode)
            lastAdded = newNode
            if newNode.type != .style && newNode.type != .size && newNode.type != .space {
                prevNode = newNode
            }
        }
        if prevNode != nil && prevNode!.type == .binaryOperator {
            prevNode!.type = .unaryOperator
        }
        return finalizedList
    }
    
    public init(atoms: [MTMathAtom]) {
        self.atoms.append(contentsOf: atoms)
    }
    
    public init(atom: MTMathAtom) {
        self.atoms.append(atom)
    }
    
    public override init() { super.init() }
    
    func NSParamException(_ param:Any?) {
        if param == nil {
            NSException(name: NSExceptionName(rawValue: "Error"), reason: "Parameter cannot be nil").raise()
        }
    }
    
    func NSIndexException(_ array:[Any], index: Int) {
        guard !array.indices.contains(index) else { return }
        NSException(name: NSExceptionName(rawValue: "Error"), reason: "Index \(index) out of bounds").raise()
    }
    
    /// Add an atom to the end of the list.
    /// - parameter atom: The atom to be inserted. This cannot be `nil` and cannot have the type `kMTMathAtomBoundary`.
    /// - throws NSException if the atom is of type `kMTMathAtomBoundary`
    public func add(_ atom: MTMathAtom?) {
        guard let atom = atom else { return }
        if self.isAtomAllowed(atom) {
            self.atoms.append(atom)
        } else {
            NSException(name: NSExceptionName(rawValue: "Error"), reason: "Cannot add atom of type \(atom.type.rawValue) into mathlist").raise()
        }
    }
    
    /// Inserts an atom at the given index. If index is already occupied, the objects at index and beyond are
    /// shifted by adding 1 to their indices to make room. An insert to an `index` greater than the number of atoms
    /// is ignored.  Insertions of nil atoms is ignored.
    /// - parameter atom: The atom to be inserted. This cannot be `nil` and cannot have the type `kMTMathAtom.boundary`.
    /// - parameter index: The index where the atom is to be inserted. The index should be less than or equal to the
    ///  number of elements in the math list.
    /// - throws NSException if the atom is of type kMTMathAtomBoundary
    public func insert(_ atom: MTMathAtom?, at index: Int) {
        // NSParamException(atom)
        guard let atom = atom else { return }
        guard self.atoms.indices.contains(index) || index == self.atoms.endIndex else { return }
        // guard self.atoms.endIndex >= index else { NSIndexException(); return }
        if self.isAtomAllowed(atom) {
            // NSIndexException(self.atoms, index: index)
            self.atoms.insert(atom, at: index)
        } else {
            NSException(name: NSExceptionName(rawValue: "Error"), reason: "Cannot add atom of type \(atom.type.rawValue) into mathlist").raise()
        }
    }
    
    /// Append the given list to the end of the current list.
    /// - parameter list: The list to append.
    public func append(_ list: MTMathList?) {
        guard let list = list else { return }
        self.atoms += list.atoms
    }
    
    /** Removes the last atom from the math list. If there are no atoms in the list this does nothing. */
    public func removeLastAtom() {
        if !self.atoms.isEmpty {
            self.atoms.removeLast()
        }
    }
    
    /// Removes the atom at the given index.
    /// - parameter index: The index at which to remove the atom. Must be less than the number of atoms
    /// in the list.
    public func removeAtom(at index: Int) {
        NSIndexException(self.atoms, index:index)
        self.atoms.remove(at: index)
    }
    
    /** Removes all the atoms within the given range. */
    public func removeAtoms(in range: ClosedRange<Int>) {
        NSIndexException(self.atoms, index: range.lowerBound)
        NSIndexException(self.atoms, index: range.upperBound)
        self.atoms.removeSubrange(range)
    }
    
    func isAtomAllowed(_ atom: MTMathAtom?) -> Bool { atom?.type != .boundary }
}
