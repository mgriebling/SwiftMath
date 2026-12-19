//
//  Created by Mike Griebling on 2022-12-31.
//  Translated from an Objective-C implementation by Kostub Deshmukh.
//
//  This software may be modified and distributed under the terms of the
//  MIT license. See the LICENSE file for details.
//

import Foundation
import QuartzCore
import CoreText
import SwiftUI

func isIos6Supported() -> Bool {
    if !MTDisplay.initialized {
#if os(iOS) || os(visionOS) || os(watchOS) || os(tvOS)
        let reqSysVer = "6.0"
        let currSysVer = UIDevice.current.systemVersion
        if currSysVer.compare(reqSysVer, options: .numeric) != .orderedAscending {
            MTDisplay.supported = true
        }
#else
        MTDisplay.supported = true
#endif
        MTDisplay.initialized = true
    }
    return MTDisplay.supported
}

// The Downshift protocol allows an MTDisplay to be shifted down by a given amount.
protocol DownShift {
    var shiftDown:CGFloat { set get }
}

// MARK: - MTDisplay

/// The base class for rendering a math equation.
public class MTDisplay:NSObject {
    
    // needed for isIos6Supported() func above
    static var initialized = false
    static var supported = false
    
    /// Draws itself in the given graphics context.
    public func draw(_ context:CGContext) {
        if self.localBackgroundColor != nil {
            context.saveGState()
            context.setBlendMode(.normal)
            context.setFillColor(self.localBackgroundColor!.cgColor)
            context.fill(self.displayBounds())
            context.restoreGState()
        }
    }
    
    /// Gets the bounding rectangle for the MTDisplay
    func displayBounds() -> CGRect {
        CGRectMake(self.position.x, self.position.y - self.descent, self.width, self.ascent + self.descent)
    }
    
    /// For debugging. Shows the object in quick look in Xcode.
#if os(iOS) || os(visionOS)
    func debugQuickLookObject() -> Any {
        let size = CGSizeMake(self.width, self.ascent + self.descent);
        UIGraphicsBeginImageContext(size);
        
        // get a reference to that context we created
        let context = UIGraphicsGetCurrentContext()!
        // translate/flip the graphics context (for transforming from CG* coords to UI* coords
        context.translateBy(x: 0, y: size.height);
        context.scaleBy(x: 1.0, y: -1.0);
        // move the position to (0,0)
        context.translateBy(x: -self.position.x, y: -self.position.y);
        
        // Move the line up by self.descent
        context.translateBy(x: 0, y: self.descent);
        // Draw self on context
        self.draw(context)
        
        // generate a new UIImage from the graphics context we drew onto
        let img = UIGraphicsGetImageFromCurrentImageContext()
        return img as Any
    }
#endif
    
    /// The distance from the axis to the top of the display
    public var ascent:CGFloat = 0
    /// The distance from the axis to the bottom of the display
    public var descent:CGFloat = 0
    /// The width of the display
    public var width:CGFloat = 0
    /// Position of the display with respect to the parent view or display.
    var position = CGPoint.zero
    /// The range of characters supported by this item
    public var range:NSRange=NSMakeRange(0, 0)
    /// Whether the display has a subscript/superscript following it.
    public var hasScript:Bool = false
    /// The text color for this display
    var textColor: MTColor?
    /// The local color, if the color was mutated local with the color command
    var localTextColor: MTColor?
    /// The background color for this display
    var localBackgroundColor: MTColor?
    
}

/// Special class to be inherited from that implements the DownShift protocol
class MTDisplayDS : MTDisplay, DownShift {
    
    var shiftDown: CGFloat = 0
    
}

// MARK: - MTCTLineDisplay

/// A rendering of a single CTLine as an MTDisplay
public class MTCTLineDisplay : MTDisplay {
    
    /// The CTLine being displayed
    public var line:CTLine!
    /// The attributed string used to generate the CTLineRef. Note setting this does not reset the dimensions of
    /// the display. So set only when
    var attributedString:NSAttributedString? {
        didSet {
            line = CTLineCreateWithAttributedString(attributedString!)
        }
    }
    
    /// An array of MTMathAtoms that this CTLine displays. Used for indexing back into the MTMathList
    public fileprivate(set) var atoms = [MTMathAtom]()
    
    init(withString attrString:NSAttributedString?, position:CGPoint, range:NSRange, font:MTFont?, atoms:[MTMathAtom]) {
        super.init()
        self.position = position
        self.attributedString = attrString
        self.line = CTLineCreateWithAttributedString(attrString!)
        self.range = range
        self.atoms = atoms
        // We can't use typographic bounds here as the ascent and descent returned are for the font and not for the line.
        // CRITICAL FIX for accented character clipping:
        // Use the MAXIMUM of typographic width and visual width to account for glyph overhang.
        // - Typographic width = advance width (how far the cursor moves)
        // - Visual width = actual glyph extent (CGRectGetMaxX of glyph path bounds)
        // Some glyphs (especially italic/oblique accented characters) extend beyond their advance width.
        // Using max() ensures we account for overhang while maintaining proper spacing for normal glyphs.
        let typographicWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if isIos6Supported() {
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            self.ascent = max(0, CGRectGetMaxY(bounds) - 0);
            self.descent = max(0, 0 - CGRectGetMinY(bounds));
            // Use the maximum of visual and typographic width to handle both:
            // 1. Overhanging glyphs (visual > typographic) - prevents clipping
            // 2. Normal glyphs (typographic >= visual) - maintains correct spacing
            let visualWidth = CGRectGetMaxX(bounds)
            self.width = max(typographicWidth, visualWidth);
        } else {
            // Our own implementation of the ios6 function to get glyph path bounds.
            self.computeDimensions(font, typographicWidth: typographicWidth)
        }
    }
    
    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            let attrStr = attributedString!.mutableCopy() as! NSMutableAttributedString
            let foregroundColor = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
            attrStr.addAttribute(foregroundColor, value:self.textColor!.cgColor, range:NSMakeRange(0, attrStr.length))
            self.attributedString = attrStr
        }
        get { super.textColor }
    }

    func computeDimensions(_ font:MTFont?, typographicWidth: CGFloat) {
        let runs = CTLineGetGlyphRuns(line) as NSArray
        var maxVisualWidth: CGFloat = 0
        var currentX: CGFloat = 0

        for obj in runs {
            let run = obj as! CTRun?
            let numGlyphs = CTRunGetGlyphCount(run!)
            var glyphs = [CGGlyph]()
            glyphs.reserveCapacity(numGlyphs)
            CTRunGetGlyphs(run!, CFRangeMake(0, numGlyphs), &glyphs);
            let bounds = CTFontGetBoundingRectsForGlyphs(font!.ctFont, .horizontal, glyphs, nil, numGlyphs);
            let ascent = max(0, CGRectGetMaxY(bounds) - 0);
            // Descent is how much the line goes below the origin. However if the line is all above the origin, then descent can't be negative.
            let descent = max(0, 0 - CGRectGetMinY(bounds));
            if (ascent > self.ascent) {
                self.ascent = ascent;
            }
            if (descent > self.descent) {
                self.descent = descent;
            }

            // Calculate visual width using glyph extent
            // Get the rightmost edge of this run's glyphs
            let runVisualWidth = CGRectGetMaxX(bounds)
            let runRightEdge = currentX + runVisualWidth

            // Get advances to know where next run starts
            var advances = [CGSize](repeating: CGSize.zero, count: numGlyphs)
            CTRunGetAdvances(run!, CFRangeMake(0, numGlyphs), &advances)
            for advance in advances {
                currentX += advance.width
            }

            if (runRightEdge > maxVisualWidth) {
                maxVisualWidth = runRightEdge
            }
        }

        // Use maximum of typographic and visual width
        self.width = max(typographicWidth, maxVisualWidth)
    }
    
    override public func draw(_ context: CGContext) {
        super.draw(context)
        context.saveGState()
        
        context.textPosition = self.position
        CTLineDraw(line, context)
        
        context.restoreGState()
    }
    
}

// MARK: - MTMathListDisplay

/// An MTLine is a rendered form of MTMathList in one line.
/// It can render itself using the draw method.
public class MTMathListDisplay : MTDisplay {

    /**
          The type of position for a line, i.e. subscript/superscript or regular.
     */
    public enum LinePosition : Int {
        /// Regular
        case regular
        /// Positioned at a subscript
        case ssubscript
        /// Positioned at a superscript
        case superscript
    }
    
    /// Where the line is positioned
    public var type:LinePosition = .regular
    /// An array of MTDisplays which are positioned relative to the position of the
    /// the current display.
    public fileprivate(set) var subDisplays = [MTDisplay]()
    /// If a subscript or superscript this denotes the location in the parent MTList. For a
    /// regular list this is NSNotFound
    public var index: Int = 0
    
    init(withDisplays displays:[MTDisplay], range:NSRange) {
        super.init()
        self.subDisplays = displays
        self.position = CGPoint.zero
        self.type = .regular 
        self.index = NSNotFound
        self.range = range
        self.recomputeDimensions()
    }
  
    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            for displayAtom in self.subDisplays {
                if displayAtom.localTextColor == nil {
                    displayAtom.textColor = newValue
                } else {
                    displayAtom.textColor = displayAtom.localTextColor
                }
            }
        }
        get { super.textColor }
    }

    override public func draw(_ context: CGContext) {
        super.draw(context)
        context.saveGState()
        
        // Make the current position the origin as all the positions of the sub atoms are relative to the origin.
        context.translateBy(x: self.position.x, y: self.position.y)
        context.textPosition = CGPoint.zero
      
        // draw each atom separately
        for displayAtom in self.subDisplays {
            displayAtom.draw(context)
        }
        
        context.restoreGState()
    }

    func recomputeDimensions() {
        var max_ascent:CGFloat = 0
        var max_descent:CGFloat = 0
        var max_width:CGFloat = 0
        for atom in self.subDisplays {
            let ascent = max(0, atom.position.y + atom.ascent);
            if (ascent > max_ascent) {
                max_ascent = ascent;
            }

            let descent = max(0, 0 - (atom.position.y - atom.descent));
            if (descent > max_descent) {
                max_descent = descent;
            }
            let width = atom.width + atom.position.x;
            if (width > max_width) {
                max_width = width;
            }
        }
        self.ascent = max_ascent;
        self.descent = max_descent;
        self.width = max_width;
    }
    
}

// MARK: - MTFractionDisplay

/// Rendering of an MTFraction as an MTDisplay
public class MTFractionDisplay : MTDisplay {
    
    /** A display representing the numerator of the fraction. Its position is relative
     to the parent and is not treated as a sub-display.
     */
    public fileprivate(set) var numerator:MTMathListDisplay?
    /** A display representing the denominator of the fraction. Its position is relative
     to the parent is not treated as a sub-display.
     */
    public fileprivate(set) var denominator:MTMathListDisplay?
    
    var numeratorUp:CGFloat=0 { didSet { self.updateNumeratorPosition() } }
    var denominatorDown:CGFloat=0 { didSet { self.updateDenominatorPosition() } }
    var linePosition:CGFloat=0
    var lineThickness:CGFloat=0
    
    init(withNumerator numerator:MTMathListDisplay?, denominator:MTMathListDisplay?, position:CGPoint, range:NSRange) {
        super.init()
        self.numerator = numerator;
        self.denominator = denominator;
        self.position = position;

        // CRITICAL FIX: Handle invalid ranges gracefully
        // When table cells are typeset independently with maxWidth, atoms may have
        // ranges that are invalid in the cell's context (e.g., (0,0) or other issues)
        // Instead of crashing with assertion, normalize the range
        if range.length == 0 {
            // Create a dummy range with length 1 at the given location
            self.range = NSMakeRange(range.location, 1)
        } else {
            self.range = range;
            // Still assert for debugging if range length is something unexpected
            assert(self.range.length == 1, "Fraction range length not 1 - range (\(range.location), \(range.length)")
        }
    }

    override public var ascent:CGFloat {
        set { super.ascent = newValue }
        get { (numerator?.ascent ?? 0) + self.numeratorUp }
    }

    override public var descent:CGFloat {
        set { super.descent = newValue }
        get { (denominator?.descent ?? 0) + self.denominatorDown }
    }

    override public var width:CGFloat {
        set { super.width = newValue }
        get { max(numerator?.width ?? 0, denominator?.width ?? 0) }
    }

    func updateDenominatorPosition() {
        guard denominator != nil else { return }
        denominator!.position = CGPointMake(self.position.x + (self.width - denominator!.width)/2, self.position.y - self.denominatorDown)
    }

    func updateNumeratorPosition() {
        guard numerator != nil else { return }
        numerator!.position = CGPointMake(self.position.x + (self.width - numerator!.width)/2, self.position.y + self.numeratorUp)
    }

    override var position: CGPoint {
        set {
            super.position = newValue
            self.updateDenominatorPosition()
            self.updateNumeratorPosition()
        }
        get { super.position }
    }
    
    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            numerator?.textColor = newValue
            denominator?.textColor = newValue
        }
        get { super.textColor }
    }

    override public func draw(_ context:CGContext) {
        super.draw(context)
        numerator?.draw(context)
        denominator?.draw(context)

        context.saveGState()
        
        self.textColor?.setStroke()
        
        // draw the horizontal line
        // Note: line thickness of 0 draws the thinnest possible line - we want no line so check for 0s
        if self.lineThickness > 0 {
            let path = MTBezierPath()
            path.move(to: CGPointMake(self.position.x, self.position.y + self.linePosition))
            path.addLine(to: CGPointMake(self.position.x + self.width, self.position.y + self.linePosition))
            path.lineWidth = self.lineThickness
            path.stroke()
        }
        
        context.restoreGState()
    }
    
}

// MARK: - MTRadicalDisplay

/// Rendering of an MTRadical as an MTDisplay
class MTRadicalDisplay : MTDisplay {
    
    /** A display representing the radicand of the radical. Its position is relative
     to the parent is not treated as a sub-display.
     */
    public fileprivate(set) var radicand:MTMathListDisplay?
    /** A display representing the degree of the radical. Its position is relative
     to the parent is not treated as a sub-display.
     */
    public fileprivate(set) var degree:MTMathListDisplay?
    
    override var position: CGPoint {
        set {
            super.position = newValue
            self.updateRadicandPosition()
            self.updateDegreePosition()
        }
        get { super.position }
    }

    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            self.radicand?.textColor = newValue
            self.degree?.textColor = newValue
        }
        get { super.textColor }
    }

    private var _radicalGlyph:MTDisplay?
    private var _radicalShift:CGFloat=0
    // Offset of the degree relative to the radical's origin. Cached so the degree can be
    // repositioned whenever the radical itself is moved (e.g. by inter-element spacing or
    // line-wrap adjustments). `raise` depends only on ascent/descent, which are fixed before
    // the degree is set, so caching it is safe.
    private var _degreeKernBefore:CGFloat=0
    private var _degreeRaise:CGFloat=0
    
    var topKern:CGFloat=0
    var lineThickness:CGFloat=0
    
    init(withRadicand radicand:MTMathListDisplay?, glyph:MTDisplay, position:CGPoint, range:NSRange) {
        super.init()
        self.radicand = radicand
        _radicalGlyph = glyph
        _radicalShift = 0

        self.position = position
        self.range = range
    }

    func setDegree(_ degree:MTMathListDisplay?, fontMetrics:MTFontMathTable?) {
        // sets up the degree of the radical
        let degree = degree ?? MTMathListDisplay(withDisplays: [], range: NSMakeRange(0, 0))
        var kernBefore = fontMetrics!.radicalKernBeforeDegree;
        let kernAfter = fontMetrics!.radicalKernAfterDegree;
        let raise = fontMetrics!.radicalDegreeBottomRaisePercent * (self.ascent - self.descent);

        // The layout is:
        // kernBefore, raise, degree, kernAfter, radical
        self.degree = degree;

        // the radical is now shifted by kernBefore + degree.width + kernAfter
        _radicalShift = kernBefore + degree.width + kernAfter;
        if _radicalShift < 0 {
            // we can't have the radical shift backwards, so instead we increase the kernBefore such
            // that _radicalShift will be 0.
            kernBefore -= _radicalShift;
            _radicalShift = 0;
        }
        
        // Cache the degree's offset relative to the radical origin so it tracks the radical
        // if the radical is later repositioned, then place it.
        _degreeKernBefore = kernBefore;
        _degreeRaise = raise;
        self.updateDegreePosition()
        // Update the width by the _radicalShift
        self.width = _radicalShift + _radicalGlyph!.width + self.radicand!.width;
        // update the position of the radicand
        self.updateRadicandPosition()
    }

    func updateDegreePosition() {
        guard let degree = self.degree else { return }
        // Note: position of degree is relative to parent.
        degree.position = CGPointMake(self.position.x + _degreeKernBefore, self.position.y + _degreeRaise);
    }

    func updateRadicandPosition() {
        // The position of the radicand includes the position of the MTRadicalDisplay
        // This is to make the positioning of the radical consistent with fractions and
        // have the cursor position finding algorithm work correctly.
        // move the radicand by the width of the radical sign
        self.radicand!.position = CGPointMake(self.position.x + _radicalShift + _radicalGlyph!.width, self.position.y);
    }

    override public func draw(_ context: CGContext) {
        super.draw(context)
        
        // draw the radicand & degree at its position
        self.radicand?.draw(context)
        self.degree?.draw(context)

        context.saveGState();
        self.textColor?.setStroke()
        self.textColor?.setFill()

        // Make the current position the origin as all the positions of the sub atoms are relative to the origin.
        context.translateBy(x: self.position.x + _radicalShift, y: self.position.y);
        context.textPosition = CGPoint.zero

        // Draw the glyph.
        _radicalGlyph?.draw(context)

        // Draw the VBOX
        // for the kern of, we don't need to draw anything.
        let heightFromTop = topKern;

        // draw the horizontal line with the given thickness
        let path = MTBezierPath()
        let lineStart = CGPointMake(_radicalGlyph!.width, self.ascent - heightFromTop - self.lineThickness / 2); // subtract half the line thickness to center the line
        let lineEnd = CGPointMake(lineStart.x + self.radicand!.width, lineStart.y);
        path.move(to: lineStart)
        path.addLine(to: lineEnd)
        path.lineWidth = lineThickness
        path.lineCapStyle = .round
        path.stroke()

        context.restoreGState();
    }
}

// MARK: - MTGlyphDisplay

/// Rendering a glyph as a display
class MTGlyphDisplay : MTDisplayDS {

    var glyph:CGGlyph!
    var font:MTFont?
    /// Horizontal scale factor for stretching glyphs (1.0 = no scaling)
    var scaleX: CGFloat = 1.0

    init(withGlpyh glyph:CGGlyph, range:NSRange, font:MTFont?) {
        super.init()
        self.font = font
        self.glyph = glyph

        self.position = CGPoint.zero
        self.range = range
    }

    override public func draw(_ context: CGContext) {
        super.draw(context)
        context.saveGState()

        self.textColor?.setFill()

        // Make the current position the origin as all the positions of the sub atoms are relative to the origin.

        context.translateBy(x: self.position.x, y: self.position.y - self.shiftDown);

        // Apply horizontal scaling if needed (for stretchy arrows)
        if scaleX != 1.0 {
            context.scaleBy(x: scaleX, y: 1.0)
        }

        context.textPosition = CGPoint.zero

        var pos = CGPoint.zero
        CTFontDrawGlyphs(font!.ctFont, &glyph, &pos, 1, context);

        context.restoreGState();
    }

    override var ascent:CGFloat {
        set { super.ascent = newValue }
        get { super.ascent - self.shiftDown }
    }

    override var descent:CGFloat {
        set { super.descent = newValue }
        get { super.descent + self.shiftDown }
    }
}

// MARK: - MTGlyphConstructionDisplay

class MTGlyphConstructionDisplay:MTDisplayDS {
    var glyphs = [CGGlyph]()
    var positions = [CGPoint]()
    var font:MTFont?
    var numGlyphs:Int=0
    
    init(withGlyphs glyphs:[NSNumber?], offsets:[NSNumber?], font:MTFont?) {
        super.init()
        assert(glyphs.count == offsets.count, "Glyphs and offsets need to match")
        self.numGlyphs = glyphs.count;
        self.glyphs = [CGGlyph](repeating: CGGlyph(), count: self.numGlyphs)  //malloc(sizeof(CGGlyph) * _numGlyphs);
        self.positions = [CGPoint](repeating: CGPoint.zero, count: self.numGlyphs) //malloc(sizeof(CGPoint) * _numGlyphs);
        for i in 0 ..< self.numGlyphs {
            self.glyphs[i] = glyphs[i]!.uint16Value
            self.positions[i] = CGPointMake(0, CGFloat(offsets[i]!.floatValue))
        }
        self.font = font
        self.position = CGPoint.zero
    }
    
    override public func draw(_ context: CGContext) {
        super.draw(context)
        context.saveGState()
        
        self.textColor?.setFill()
        
        // Make the current position the origin as all the positions of the sub atoms are relative to the origin.
        context.translateBy(x: self.position.x, y: self.position.y - self.shiftDown)
        context.textPosition = CGPoint.zero
        
        // Draw the glyphs.
        CTFontDrawGlyphs(font!.ctFont, glyphs, positions, numGlyphs, context)
        
        context.restoreGState()
    }
    
    override var ascent:CGFloat {
        set { super.ascent = newValue }
        get { super.ascent - self.shiftDown }
    }

    override var descent:CGFloat {
        set { super.descent = newValue }
        get { super.descent + self.shiftDown }
    }
    
}

// MARK: - MTLargeOpLimitsDisplay

/// Rendering a large operator with limits as an MTDisplay
class MTLargeOpLimitsDisplay : MTDisplay {
    
    /** A display representing the upper limit of the large operator. Its position is relative
     to the parent is not treated as a sub-display.
     */
    var upperLimit:MTMathListDisplay?
    /** A display representing the lower limit of the large operator. Its position is relative
     to the parent is not treated as a sub-display.
     */
    var lowerLimit:MTMathListDisplay?
    
    var limitShift:CGFloat=0
    var upperLimitGap:CGFloat=0 { didSet { self.updateUpperLimitPosition() } }
    var lowerLimitGap:CGFloat=0 { didSet { self.updateLowerLimitPosition() } }
    var extraPadding:CGFloat=0

    var nucleus:MTDisplay?
    
    init(withNucleus nucleus:MTDisplay?, upperLimit:MTMathListDisplay?, lowerLimit:MTMathListDisplay?, limitShift:CGFloat, extraPadding:CGFloat) {
        super.init()
        self.upperLimit = upperLimit;
        self.lowerLimit = lowerLimit;
        self.nucleus = nucleus;
        
        var maxWidth = max(nucleus!.width, upperLimit?.width ?? 0)
        maxWidth = max(maxWidth, lowerLimit?.width ?? 0)
        
        self.limitShift = limitShift;
        self.upperLimitGap = 0;
        self.lowerLimitGap = 0;
        self.extraPadding = extraPadding;  // corresponds to \xi_13 in TeX
        self.width = maxWidth;
    }

    override var ascent:CGFloat {
        set { super.ascent = newValue }
        get {
            if self.upperLimit != nil {
                return nucleus!.ascent + extraPadding + self.upperLimit!.ascent + upperLimitGap + self.upperLimit!.descent
            } else {
                return nucleus!.ascent
            }
        }
    }

    override var descent:CGFloat {
        set { super.descent = newValue }
        get {
            if self.lowerLimit != nil {
                return nucleus!.descent + extraPadding + lowerLimitGap + self.lowerLimit!.descent + self.lowerLimit!.ascent;
            } else {
                return nucleus!.descent;
            }
        }
    }
    
    override var position: CGPoint {
        set {
            super.position = newValue
            self.updateLowerLimitPosition()
            self.updateUpperLimitPosition()
            self.updateNucleusPosition()
        }
        get { super.position }
    }

    func updateLowerLimitPosition() {
        if self.lowerLimit != nil {
            // The position of the lower limit includes the position of the MTLargeOpLimitsDisplay
            // This is to make the positioning of the radical consistent with fractions and radicals
            // Move the starting point to below the nucleus leaving a gap of _lowerLimitGap and subtract
            // the ascent to to get the baseline. Also center and shift it to the left by _limitShift.
            self.lowerLimit!.position = CGPointMake(self.position.x - limitShift + (self.width - lowerLimit!.width)/2,
                                                   self.position.y - nucleus!.descent - lowerLimitGap - self.lowerLimit!.ascent);
        }
    }

    func updateUpperLimitPosition() {
        if self.upperLimit != nil {
            // The position of the upper limit includes the position of the MTLargeOpLimitsDisplay
            // This is to make the positioning of the radical consistent with fractions and radicals
            // Move the starting point to above the nucleus leaving a gap of _upperLimitGap and add
            // the descent to to get the baseline. Also center and shift it to the right by _limitShift.
            self.upperLimit!.position = CGPointMake(self.position.x + limitShift + (self.width - self.upperLimit!.width)/2,
                                                   self.position.y + nucleus!.ascent + upperLimitGap + self.upperLimit!.descent);
        }
    }

    func updateNucleusPosition() {
        // Center the nucleus
        nucleus?.position = CGPointMake(self.position.x + (self.width - nucleus!.width)/2, self.position.y);
    }
    
    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            self.upperLimit?.textColor = newValue
            self.lowerLimit?.textColor = newValue
            nucleus?.textColor = newValue
        }
        get { super.textColor }
    }

    override func draw(_ context:CGContext) {
        super.draw(context)
        // Draw the elements.
        self.upperLimit?.draw(context)
        self.lowerLimit?.draw(context)
        nucleus?.draw(context)
    }
    
}

// MARK: - MTLineDisplay

/// Rendering of an list with an overline or underline
class MTLineDisplay : MTDisplay {
    
    /** A display representing the inner list that is underlined. Its position is relative
     to the parent is not treated as a sub-display.
     */
    var inner:MTMathListDisplay?
    var lineShiftUp:CGFloat=0
    var lineThickness:CGFloat=0
    
    init(withInner inner:MTMathListDisplay?, position:CGPoint, range:NSRange) {
        super.init()
        self.inner = inner;
        
        self.position = position;
        self.range = range;
    }
    
    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            inner?.textColor = newValue
        }
        get { super.textColor }
    }
    
    override var position: CGPoint {
        set {
            super.position = newValue
            self.updateInnerPosition()
        }
        get { super.position }
    }

    override func draw(_ context:CGContext) {
        super.draw(context)
        self.inner?.draw(context)
        
        context.saveGState();
        
        self.textColor?.setStroke()
        
        // draw the horizontal line
        let path = MTBezierPath()
        let lineStart = CGPointMake(self.position.x, self.position.y + self.lineShiftUp);
        let lineEnd = CGPointMake(lineStart.x + self.inner!.width, lineStart.y);
        path.move(to:lineStart)
        path.addLine(to: lineEnd)
        path.lineWidth = self.lineThickness;
        path.stroke()
        
        context.restoreGState();
    }

    func updateInnerPosition() {
        self.inner?.position = CGPointMake(self.position.x, self.position.y);
    }
    
}

// MARK: - MTLineSegmentDisplay

/// A line with a tick across each end, over or under a list (`\overlinesegment`, `\underlinesegment`).
class MTLineSegmentDisplay : MTLineDisplay {

    /// The height of the ticks, centered on the line
    var tickHeight:CGFloat=0

    override func draw(_ context:CGContext) {
        super.draw(context)

        context.saveGState();

        self.textColor?.setStroke()

        // draw a vertical tick inside each end of the line
        let path = MTBezierPath()
        let lineY = self.position.y + self.lineShiftUp
        for x in [self.position.x + self.lineThickness / 2, self.position.x + self.width - self.lineThickness / 2] {
            path.move(to: CGPointMake(x, lineY - self.tickHeight / 2))
            path.addLine(to: CGPointMake(x, lineY + self.tickHeight / 2))
        }
        path.lineWidth = self.lineThickness;
        path.stroke()

        context.restoreGState();
    }
}

// MARK: - MTBoxDisplay

/// Rendering of a list with a frame around it (`\boxed`), or with the lines of `\cancel`,
/// `\enclose` or `\bbox` over or around it
class MTBoxDisplay : MTDisplay {

    /** A display representing the boxed list. Its position is relative to the parent and is
     not treated as a sub-display. */
    var inner: MTMathListDisplay?
    /// Space between the list and the frame
    var padding: CGFloat = 0
    /// Thickness of the frame
    var ruleThickness: CGFloat = 0
    /// The lines drawn: a frame for `\boxed`
    var notation: MTEncloseNotation = .box
    /// Color of the lines, if it is not the text color
    var lineColor: MTColor?
    var lineStyle = MTEncloseLineStyle.solid
    /// Color the box is filled with, if any
    var fillColor: MTColor?
    /// Radius of the corners of a rounded box
    var cornerRadius: CGFloat = 0
    /// How far the list and its box are moved up (`\raisebox`); negative for down. The box keeps no
    /// negative height or depth, like a box TeX packs.
    var shiftUp: CGFloat = 0 {
        didSet {
            ascent = max((inner?.ascent ?? 0) + verticalMargin + shiftUp, 0)
            descent = max((inner?.descent ?? 0) + verticalMargin - shiftUp, 0)
            position = super.position
        }
    }
    /// Distance from the list to the left and right edges of the display
    private(set) var horizontalMargin: CGFloat = 0
    /// Distance from the list to the top and bottom edges of the display
    private(set) var verticalMargin: CGFloat = 0

    convenience init(withInner inner: MTMathListDisplay?, padding: CGFloat, ruleThickness: CGFloat, range: NSRange) {
        self.init(withInner: inner, padding: padding, ruleThickness: ruleThickness, notation: .box, range: range)
    }

    init(withInner inner: MTMathListDisplay?, padding: CGFloat, ruleThickness: CGFloat, notation: MTEncloseNotation, range: NSRange) {
        super.init()
        self.inner = inner
        self.padding = padding
        self.ruleThickness = ruleThickness
        self.notation = notation
        self.range = range
        // Lines around the list take up their thickness; strikes are drawn over it.
        let lines = notation.isDisjoint(with: MTEncloseNotation.frames) ? 0 : ruleThickness
        horizontalMargin = padding + lines
        verticalMargin = padding + lines
        if notation.contains(.circle) {
            // An ellipse through the corners of the padded list, with the proportions of the list
            let innerWidth = (inner?.width ?? 0) + 2 * padding
            let innerHeight = (inner?.ascent ?? 0) + (inner?.descent ?? 0) + 2 * padding
            horizontalMargin += innerWidth * (CGFloat(2).squareRoot() - 1) / 2
            verticalMargin += innerHeight * (CGFloat(2).squareRoot() - 1) / 2
        }
        self.width = (inner?.width ?? 0) + 2 * horizontalMargin
        self.ascent = (inner?.ascent ?? 0) + verticalMargin
        self.descent = (inner?.descent ?? 0) + verticalMargin
    }

    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            inner?.textColor = newValue
        }
        get { super.textColor }
    }

    override var position: CGPoint {
        set {
            super.position = newValue
            inner?.position = CGPointMake(newValue.x + horizontalMargin, newValue.y + shiftUp)
        }
        get { super.position }
    }

    override func draw(_ context: CGContext) {
        super.draw(context)
        let bounds = CGRect(x: position.x, y: position.y + shiftUp - (inner?.descent ?? 0) - verticalMargin, width: width,
                            height: (inner?.ascent ?? 0) + (inner?.descent ?? 0) + 2 * verticalMargin)
        // The frame is drawn inside the box: its outer edge is the edge of the display.
        let frame = bounds.insetBy(dx: ruleThickness / 2, dy: ruleThickness / 2)
        let radius = min(cornerRadius, frame.width / 2, frame.height / 2)

        if let fillColor {
            context.saveGState()
            context.setFillColor(fillColor.cgColor)
            if notation.contains(.circle) {
                context.fillEllipse(in: frame)
            } else if notation.contains(.roundedBox) {
                context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.fillPath()
            } else {
                context.fill(bounds)
            }
            context.restoreGState()
        }

        inner?.draw(context)
        // A line of no thickness is not drawn (Core Graphics would draw it one pixel wide)
        guard ruleThickness > 0 else { return }

        context.saveGState()
        context.setStrokeColor((lineColor ?? textColor ?? MTColor.black).cgColor)
        context.setLineWidth(ruleThickness)
        switch lineStyle {
        case .solid: break
        case .dashed: context.setLineDash(phase: 0, lengths: [3 * ruleThickness, 2 * ruleThickness])
        case .dotted: context.setLineDash(phase: 0, lengths: [ruleThickness, ruleThickness])
        }
        if notation.contains(.box) {
            context.stroke(frame)
        }
        if notation.contains(.roundedBox) {
            context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.strokePath()
        }
        if notation.contains(.circle) {
            context.strokeEllipse(in: frame)
        }

        // Single sides and strikes. The strikes cross the list itself, corner to corner, as in MathLive.
        let content = CGRect(x: position.x + horizontalMargin, y: position.y + shiftUp - (inner?.descent ?? 0),
                             width: inner?.width ?? 0, height: (inner?.ascent ?? 0) + (inner?.descent ?? 0))
        var lines = [(CGPoint, CGPoint)]()
        if notation.contains(.top) { lines.append((CGPoint(x: bounds.minX, y: frame.maxY), CGPoint(x: bounds.maxX, y: frame.maxY))) }
        if notation.contains(.bottom) { lines.append((CGPoint(x: bounds.minX, y: frame.minY), CGPoint(x: bounds.maxX, y: frame.minY))) }
        if notation.contains(.left) { lines.append((CGPoint(x: frame.minX, y: bounds.minY), CGPoint(x: frame.minX, y: bounds.maxY))) }
        if notation.contains(.right) { lines.append((CGPoint(x: frame.maxX, y: bounds.minY), CGPoint(x: frame.maxX, y: bounds.maxY))) }
        if notation.contains(.horizontalStrike) { lines.append((CGPoint(x: content.minX, y: content.midY), CGPoint(x: content.maxX, y: content.midY))) }
        if notation.contains(.verticalStrike) { lines.append((CGPoint(x: content.midX, y: content.minY), CGPoint(x: content.midX, y: content.maxY))) }
        if notation.contains(.upDiagonalStrike) { lines.append((CGPoint(x: content.minX, y: content.minY), CGPoint(x: content.maxX, y: content.maxY))) }
        if notation.contains(.downDiagonalStrike) { lines.append((CGPoint(x: content.minX, y: content.maxY), CGPoint(x: content.maxX, y: content.minY))) }
        for (start, end) in lines {
            context.move(to: start)
            context.addLine(to: end)
        }
        context.strokePath()
        context.restoreGState()
    }
}

// MARK: - MTRuleDisplay

/// Rendering of a filled rectangle (`\rule`) in the text color
class MTRuleDisplay : MTDisplay {

    /// Height of the rectangle
    var height: CGFloat = 0
    /// Distance from the baseline to the bottom of the rectangle
    var raise: CGFloat = 0

    init(width: CGFloat, height: CGFloat, raise: CGFloat, range: NSRange) {
        super.init()
        self.width = max(width, 0)
        self.height = max(height, 0)
        self.raise = raise
        self.range = range
        // Like a box TeX packs, the rule has no negative height or depth
        self.ascent = max(raise + self.height, 0)
        self.descent = max(-raise, 0)
    }

    override func draw(_ context: CGContext) {
        super.draw(context)
        context.saveGState()
        context.setFillColor((textColor ?? MTColor.black).cgColor)
        context.fill(CGRect(x: position.x, y: position.y + raise, width: width, height: height))
        context.restoreGState()
    }
}

// MARK: - MTStretchedGlyphDisplay

/// A glyph stretched to a width, over or under a list or on its own: the curly brace of
/// `\underbrace` and `\overbrace`, the arrow of `\xrightarrow` and the like.
///
/// Math fonts have these glyphs in a few widths and no way to assemble a longer one. When the
/// glyph is wider than needed it is drawn narrower; when it is too short it is cut where it is a
/// straight bar (`bars`, as fractions of its width: a quarter and three quarters for a brace, the
/// shaft for an arrow) and the bars are lengthened, so the hooks, the tip or the arrowhead keep
/// their shape at any width.
class MTStretchedGlyphDisplay : MTDisplay {

    /** A display representing the list under or over the glyph, if any. Its position is relative
     to the parent and is not treated as a sub-display. */
    var inner: MTMathListDisplay?
    var glyph: CGGlyph
    var font: MTFont
    /// The advance of the glyph at its natural size
    var glyphWidth: CGFloat
    /// Where the glyph is a straight bar, as fractions of its width
    var bars: [CGFloat]
    /// Vertical position of the glyph origin relative to the baseline
    var glyphShiftUp: CGFloat = 0

    init(withInner inner: MTMathListDisplay?, glyph: CGGlyph, glyphWidth: CGFloat, bars: [CGFloat], font: MTFont, width: CGFloat, range: NSRange) {
        self.inner = inner
        self.glyph = glyph
        self.glyphWidth = glyphWidth
        self.bars = bars.sorted()
        self.font = font
        super.init()
        self.range = range
        self.width = width
    }

    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            inner?.textColor = newValue
        }
        get { super.textColor }
    }

    override var position: CGPoint {
        set {
            super.position = newValue
            inner?.position = CGPointMake(newValue.x + (width - (inner?.width ?? 0)) / 2, newValue.y)
        }
        get { super.position }
    }

    override func draw(_ context: CGContext) {
        super.draw(context)
        inner?.draw(context)
        guard glyphWidth > 0, width > 0 else { return }

        context.saveGState()
        context.setFillColor((textColor ?? MTColor.black).cgColor)
        context.translateBy(x: position.x, y: position.y + glyphShiftUp)
        context.textPosition = CGPoint.zero
        let extra = width - glyphWidth
        if extra <= 0 || bars.isEmpty {
            context.scaleBy(x: width / glyphWidth, y: 1)
            drawGlyph(context)
        } else {
            // Pieces of the glyph between the bars, each followed by a lengthened bar
            let share = extra / CGFloat(bars.count)
            var from: CGFloat = 0
            var at: CGFloat = 0
            for bar in bars.map({ $0 * glyphWidth }) {
                drawPart(context, from: from, to: bar, at: at)
                at += bar - from
                drawBar(context, around: bar, from: at, length: share)
                at += share
                from = bar
            }
            drawPart(context, from: from, to: glyphWidth, at: at)
        }
        context.restoreGState()
    }

    private func drawGlyph(_ context: CGContext) {
        var glyph = self.glyph
        var origin = CGPoint.zero
        CTFontDrawGlyphs(font.ctFont, &glyph, &origin, 1, context)
    }

    /// Clip rectangle covering the glyph vertically, between two x positions. The pieces overlap
    /// a little so that no hairline gap shows between them.
    private func clip(_ context: CGContext, _ minX: CGFloat, _ maxX: CGFloat) {
        let overlap = font.fontSize * 0.01
        context.clip(to: CGRect(x: minX - overlap, y: -font.fontSize * 2, width: maxX - minX + 2 * overlap, height: font.fontSize * 4))
    }

    /// Draws the part of the glyph between `from` and `to` starting at `x`.
    private func drawPart(_ context: CGContext, from: CGFloat, to: CGFloat, at x: CGFloat) {
        context.saveGState()
        clip(context, x, x + to - from)
        context.translateBy(x: x - from, y: 0)
        drawGlyph(context)
        context.restoreGState()
    }

    /// Draws a straight piece of bar `length` long starting at `x`, made by stretching a thin slice
    /// of the glyph around `bar`.
    private func drawBar(_ context: CGContext, around bar: CGFloat, from x: CGFloat, length: CGFloat) {
        let slice = glyphWidth / 100
        context.saveGState()
        clip(context, x, x + length)
        context.translateBy(x: x, y: 0)
        context.scaleBy(x: length / slice, y: 1)
        context.translateBy(x: -(bar - slice / 2), y: 0)
        drawGlyph(context)
        context.restoreGState()
    }
}

// MARK: - MTAccentDisplay

/// Rendering an accent as a display
class MTAccentDisplay : MTDisplay {
    
    /** A display representing the inner list that is accented. Its position is relative
     to the parent is not treated as a sub-display.
     */
    var accentee:MTMathListDisplay?
    
    /** A display representing the accent. Its position is relative to the current display.
     */
    var accent:MTGlyphDisplay?
    
    init(withAccent glyph:MTGlyphDisplay?, accentee:MTMathListDisplay?, range:NSRange) {
        super.init()
        self.accent = glyph
        self.accentee = accentee
        self.accentee?.position = CGPoint.zero
        self.range = range
    }
    
    override var textColor: MTColor? {
        set {
            super.textColor = newValue
            accentee?.textColor = newValue
            accent?.textColor = newValue
        }
        get { super.textColor }
    }

    override var position: CGPoint {
        set {
            super.position = newValue
            self.updateAccenteePosition()
        }
        get { super.position }
    }

    func updateAccenteePosition() {
        self.accentee?.position = CGPointMake(self.position.x, self.position.y);
    }

    override func draw(_ context:CGContext) {
        super.draw(context)
        self.accentee?.draw(context)

        context.saveGState();
        context.translateBy(x: self.position.x, y: self.position.y);
        context.textPosition = CGPoint.zero

        self.accent?.draw(context)

        context.restoreGState();
    }
    
}
