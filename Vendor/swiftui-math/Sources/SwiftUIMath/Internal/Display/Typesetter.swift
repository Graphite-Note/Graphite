/**
 * File: Typesetter.swift
 * ----------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Lays out a parsed formula as displays, following TeX's rules.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 24/12/2026
 */

import CoreGraphics
import CoreText
import Foundation

// MARK: - Inter Element Spacing

private enum InterElementSpaceType: Int {
  case invalid = -1
  case none = 0
  case thin
  case nsThin  // Thin but not in script mode
  case nsMedium
  case nsThick
}

// Graphite patch: a fraction has its own row and column, apart from `\left…\right`. MathJax spaces it
// as an ordinary symbol, and with no space beside `\left…\right`; upstream gave it thin spaces beside
// ordinary symbols, which with its side room would be 0.39 em where MathJax has 0.22 em.
private let interElementSpaceArray: [[InterElementSpaceType]] =
  //   ordinary   operator   binary     relation  open       close     punct     inner    fraction
  [
    [.none, .thin, .nsMedium, .nsThick, .none, .none, .none, .nsThin, .none],  // ordinary
    [.thin, .thin, .invalid, .nsThick, .none, .none, .none, .nsThin, .thin],  // operator
    [.nsMedium, .nsMedium, .invalid, .invalid, .nsMedium, .invalid, .invalid, .nsMedium, .nsMedium],  // binary
    [.nsThick, .nsThick, .invalid, .none, .nsThick, .none, .none, .nsThick, .nsThick],  // relation
    [.none, .none, .invalid, .none, .none, .none, .none, .none, .none],  // open
    [.none, .thin, .nsMedium, .nsThick, .none, .none, .none, .nsThin, .none],  // close
    [.nsThin, .nsThin, .invalid, .nsThin, .nsThin, .nsThin, .nsThin, .nsThin, .nsThin],  // punct
    [.nsThin, .thin, .nsMedium, .nsThick, .nsThin, .none, .nsThin, .nsThin, .none],  // inner
    [.nsMedium, .nsThin, .nsMedium, .nsThick, .none, .none, .none, .nsThin, .none],  // radical
    [.none, .thin, .nsMedium, .nsThick, .none, .none, .none, .none, .none],  // fraction
  ]

private func getInterElementSpaces() -> [[InterElementSpaceType]] {
  return interElementSpaceArray
}

// Get's the index for the given type. If row is true, the index is for the row (i.e. left element) otherwise it is for the column (right element)
func getInterElementSpaceArrayIndexForType(_ type: Math.AtomType, row: Bool) -> Int {
  switch type {
  case .color, .textColor, .colorBox, .ordinary, .placeholder:  // A placeholder is treated as ordinary
    return 0
  case .largeOperator:
    return 1
  case .binaryOperator:
    return 2
  case .relation:
    return 3
  case .open:
    return 4
  case .close:
    return 5
  case .punctuation:
    return 6
  case .inner:
    return 7
  case .fraction:
    return row ? 9 : 8
  case .radical:
    if row {
      // Radicals have inter element spaces only when on the left side.
      // Note: This is a departure from latex but we don't want \sqrt{4}4 to look weird so we put a space in between.
      // They have the same spacing as ordinary except with ordinary.
      return 8
    } else {
      // Treat radical as ordinary on the right side
      return 0
    }
  // Numbers, variables, and unary operators are treated as ordinary
  case .number, .variable, .unaryOperator:
    return 0
  // Decorative types (accent, underline, overline) are treated as ordinary
  case .accent, .underline, .overline, .horizontalBrace:
    return 0
  // Special types that don't typically participate in spacing are treated as ordinary
  case .boundary, .space, .style, .table:
    return 0
  }
}

// MARK: - Italics
// mathit
func getItalicized(_ ch: Character) -> UTF32Char {
  var unicode = ch.utf32

  // Special cases for italics
  if ch == "h" { return UTF32Char.planksConstant }

  if ch.isUpperEnglish {
    unicode = UTF32Char.capitalItalicStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    unicode = UTF32Char.lowerItalicStart + (ch.utf32 - Character("a").utf32)
  } else if ch.isCapitalGreek {
    // Capital Greek characters
    unicode = UTF32Char.greekCapitalItalicStart + (ch.utf32 - UTF32Char.capitalGreekStart)
  } else if ch.isLowerGreek {
    // Greek characters
    unicode = UTF32Char.greekLowerItalicStart + (ch.utf32 - UTF32Char.lowerGreekStart)
  } else if ch.isGreekSymbol {
    return UTF32Char.greekSymbolItalicStart + ch.greekSymbolOrder!
  }
  // Note there are no italicized numbers in unicode so we don't support italicizing numbers.
  return unicode
}

// mathbf
func getBold(_ ch: Character) -> UTF32Char {
  var unicode = ch.utf32
  if ch.isUpperEnglish {
    unicode = UTF32Char.mathCapitalBoldStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    unicode = UTF32Char.mathLowerBoldStart + (ch.utf32 - Character("a").utf32)
  } else if ch.isCapitalGreek {
    // Capital Greek characters
    unicode = UTF32Char.greekCapitalBoldStart + (ch.utf32 - UTF32Char.capitalGreekStart)
  } else if ch.isLowerGreek {
    // Greek characters
    unicode = UTF32Char.greekLowerBoldStart + (ch.utf32 - UTF32Char.lowerGreekStart)
  } else if ch.isGreekSymbol {
    return UTF32Char.greekSymbolBoldStart + ch.greekSymbolOrder!
  } else if ch.isNumber {
    unicode = UTF32Char.numberBoldStart + (ch.utf32 - Character("0").utf32)
  }
  return unicode
}

// mathbfit
func getBoldItalic(_ ch: Character) -> UTF32Char {
  var unicode = ch.utf32
  if ch.isUpperEnglish {
    unicode = UTF32Char.mathCapitalBoldItalicStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    unicode = UTF32Char.mathLowerBoldItalicStart + (ch.utf32 - Character("a").utf32)
  } else if ch.isCapitalGreek {
    // Capital Greek characters
    unicode = UTF32Char.greekCapitalBoldItalicStart + (ch.utf32 - UTF32Char.capitalGreekStart)
  } else if ch.isLowerGreek {
    // Greek characters
    unicode = UTF32Char.greekLowerBoldItalicStart + (ch.utf32 - UTF32Char.lowerGreekStart)
  } else if ch.isGreekSymbol {
    return UTF32Char.greekSymbolBoldItalicStart + ch.greekSymbolOrder!
  } else if ch.isNumber {
    // No bold italic for numbers so we just bold them.
    unicode = getBold(ch)
  }
  return unicode
}

// LaTeX default
func getDefaultStyle(_ ch: Character) -> UTF32Char {
  if ch.isLowerEnglish || ch.isUpperEnglish || ch.isLowerGreek || ch.isGreekSymbol {
    return getItalicized(ch)
  } else if ch.isNumber || ch.isCapitalGreek {
    // In the default style numbers and capital greek is roman
    return ch.utf32
  } else if ch == "." {
    // . is treated as a number in our code, but it doesn't change fonts.
    return ch.utf32
  } else {
    NSException(
      name: NSExceptionName("IllegalCharacter"),
      reason: "Unknown character \(ch) for default style."
    ).raise()
  }
  return ch.utf32
}

// mathcal/mathscr (caligraphic or script)
func getCaligraphic(_ ch: Character) -> UTF32Char {
  // Caligraphic has lots of exceptions:
  switch ch {
  case "B":
    return 0x212C  // Script B (bernoulli)
  case "E":
    return 0x2130  // Script E (emf)
  case "F":
    return 0x2131  // Script F (fourier)
  case "H":
    return 0x210B  // Script H (hamiltonian)
  case "I":
    return 0x2110  // Script I
  case "L":
    return 0x2112  // Script L (laplace)
  case "M":
    return 0x2133  // Script M (M-matrix)
  case "R":
    return 0x211B  // Script R (Riemann integral)
  case "e":
    return 0x212F  // Script e (Natural exponent)
  case "g":
    return 0x210A  // Script g (real number)
  case "o":
    return 0x2134  // Script o (order)
  default:
    break
  }
  var unicode: UTF32Char
  if ch.isUpperEnglish {
    unicode = UTF32Char.mathCapitalScriptStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    // Latin Modern Math does not have lower case caligraphic characters, so we use
    // the default style instead of showing a ?
    unicode = getDefaultStyle(ch)
  } else {
    // Caligraphic characters don't exist for greek or numbers, we give them the
    // default treatment.
    unicode = getDefaultStyle(ch)
  }
  return unicode
}

// mathtt (monospace)
func getTypewriter(_ ch: Character) -> UTF32Char {
  if ch.isUpperEnglish {
    return UTF32Char.mathCapitalTTStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    return UTF32Char.mathLowerTTStart + (ch.utf32 - Character("a").utf32)
  } else if ch.isNumber {
    return UTF32Char.numberTTStart + (ch.utf32 - Character("0").utf32)
  }
  // Monospace characters don't exist for greek, we give them the
  // default treatment.
  return getDefaultStyle(ch)
}

// mathsf
func getSansSerif(_ ch: Character) -> UTF32Char {
  if ch.isUpperEnglish {
    return UTF32Char.mathCapitalSansSerifStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    return UTF32Char.mathLowerSansSerifStart + (ch.utf32 - Character("a").utf32)
  } else if ch.isNumber {
    return UTF32Char.numberSansSerifStart + (ch.utf32 - Character("0").utf32)
  }
  // Sans-serif characters don't exist for greek, we give them the
  // default treatment.
  return getDefaultStyle(ch)
}

// mathfrak
func getFraktur(_ ch: Character) -> UTF32Char {
  // Fraktur has exceptions:
  switch ch {
  case "C":
    return 0x212D  // C Fraktur
  case "H":
    return 0x210C  // Hilbert space
  case "I":
    return 0x2111  // Imaginary
  case "R":
    return 0x211C  // Real
  case "Z":
    return 0x2128  // Z Fraktur
  default:
    break
  }
  if ch.isUpperEnglish {
    return UTF32Char.mathCapitalFrakturStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    return UTF32Char.mathLowerFrakturStart + (ch.utf32 - Character("a").utf32)
  }
  // Fraktur characters don't exist for greek & numbers, we give them the
  // default treatment.
  return getDefaultStyle(ch)
}

// mathbb (double struck)
func getBlackboard(_ ch: Character) -> UTF32Char {
  // Blackboard has lots of exceptions:
  switch ch {
  case "C":
    return 0x2102  // Complex numbers
  case "H":
    return 0x210D  // Quarternions
  case "N":
    return 0x2115  // Natural numbers
  case "P":
    return 0x2119  // Primes
  case "Q":
    return 0x211A  // Rationals
  case "R":
    return 0x211D  // Reals
  case "Z":
    return 0x2124  // Integers
  default:
    break
  }
  if ch.isUpperEnglish {
    return UTF32Char.mathCapitalBlackboardStart + (ch.utf32 - Character("A").utf32)
  } else if ch.isLowerEnglish {
    return UTF32Char.mathLowerBlackboardStart + (ch.utf32 - Character("a").utf32)
  } else if ch.isNumber {
    return UTF32Char.numberBlackboardStart + (ch.utf32 - Character("0").utf32)
  }
  // Blackboard characters don't exist for greek, we give them the
  // default treatment.
  return getDefaultStyle(ch)
}

func styleCharacter(_ ch: Character, fontStyle: Math.Atom.FontStyle) -> UTF32Char {
  switch fontStyle {
  case .default:
    return getDefaultStyle(ch)
  case .roman:
    return ch.utf32
  case .bold:
    return getBold(ch)
  case .italic:
    return getItalicized(ch)
  case .boldItalic:
    return getBoldItalic(ch)
  case .caligraphic:
    return getCaligraphic(ch)
  case .typewriter:
    return getTypewriter(ch)
  case .sansSerif:
    return getSansSerif(ch)
  case .fraktur:
    return getFraktur(ch)
  case .blackboard:
    return getBlackboard(ch)
  }
}

func changeFont(_ str: String, fontStyle: Math.Atom.FontStyle) -> String {
  var retval = ""
  // Graphite patch 27: one scalar at a time: a letter struck out by `\not` is a letter and a slash.
  for scalar in str.unicodeScalars {
    guard scalar.properties.canonicalCombiningClass == .notReordered else {
      retval.unicodeScalars.append(scalar)
      continue
    }
    var unicode = styleCharacter(Character(scalar), fontStyle: fontStyle)
    unicode = NSSwapHostIntToLittle(unicode)
    let charStr = String(UnicodeScalar(unicode)!)
    retval.append(charStr)
  }
  return retval
}

func getBboxDetails(_ bbox: CGRect, ascent: inout CGFloat, descent: inout CGFloat) {
  ascent = max(0, CGRectGetMaxY(bbox) - 0)

  // Descent is how much the line goes below the origin. However if the line is all above the origin, then descent can't be negative.
  descent = max(0, 0 - CGRectGetMinY(bbox))
}

// MARK: - Typesetter

extension Math {
  final class Typesetter {
    var font: PlatformFont!
    var displayAtoms = [DisplayNode]()
    var currentPosition = CGPoint.zero
    var currentLine: NSMutableAttributedString!
    var currentAtoms = [Atom]()  // List of atoms that make the line
    var currentLineIndexRange = NSMakeRange(0, 0)
    var style: Style.Level { didSet { _styleFont = nil } }
    /// Graphite patch 27: the style a group in braces goes back to at its end.
    private let beginningStyle: Style.Level
    private var _styleFont: PlatformFont?
    var styleFont: PlatformFont {
      if _styleFont == nil {
        _styleFont = font.withSize(Self.getStyleSize(style, font: font))
      }
      return _styleFont!
    }
    var cramped = false
    var spaced = false
    var maxWidth: CGFloat = 0  // Maximum width for line breaking, 0 means no constraint
    var currentLineStartIndex: Int = 0  // Index in displayAtoms where current line starts
    var minimumLineSpacing: CGFloat = 0  // Minimum spacing between lines (will be set based on fontSize)
    /// Graphite patch 27: the lowest place the lines before the current one reach; nil on the first line.
    private var previousLinesBottom: CGFloat?

    static func createLineForMathList(
      _ mathList: AtomList?, font: PlatformFont?, style: Style.Level
    ) -> DisplayList? {
      let finalizedList = mathList?.finalized
      // default is not cramped, no width constraint
      return self.createLineForMathList(
        finalizedList, font: font, style: style, cramped: false, maxWidth: 0)
    }

    static func createLineForMathList(
      _ mathList: AtomList?, font: PlatformFont?, style: Style.Level, maxWidth: CGFloat
    ) -> DisplayList? {
      let finalizedList = mathList?.finalized
      // default is not cramped
      return self.createLineForMathList(
        finalizedList, font: font, style: style, cramped: false, maxWidth: maxWidth)
    }

    // Internal
    static func createLineForMathList(
      _ mathList: AtomList?, font: PlatformFont?, style: Style.Level, cramped: Bool
    ) -> DisplayList? {
      return self.createLineForMathList(
        mathList, font: font, style: style, cramped: cramped, spaced: false, maxWidth: 0)
    }

    // Internal
    static func createLineForMathList(
      _ mathList: AtomList?, font: PlatformFont?, style: Style.Level, cramped: Bool,
      maxWidth: CGFloat
    ) -> DisplayList? {
      return self.createLineForMathList(
        mathList, font: font, style: style, cramped: cramped, spaced: false, maxWidth: maxWidth)
    }

    // Internal
    static func createLineForMathList(
      _ mathList: AtomList?, font: PlatformFont?, style: Style.Level, cramped: Bool, spaced: Bool
    ) -> DisplayList? {
      return self.createLineForMathList(
        mathList, font: font, style: style, cramped: cramped, spaced: spaced, maxWidth: 0)
    }

    // Internal
    static func createLineForMathList(
      _ mathList: AtomList?, font: PlatformFont?, style: Style.Level, cramped: Bool, spaced: Bool,
      maxWidth: CGFloat
    ) -> DisplayList? {
      assert(font != nil)
      let preprocessedAtoms = self.preprocessMathList(mathList)
      let typesetter = Typesetter(
        withFont: font, style: style, cramped: cramped, spaced: spaced, maxWidth: maxWidth)
      typesetter.createDisplayAtoms(preprocessedAtoms)
      let lastAtom = mathList!.atoms.last
      let last = lastAtom?.indexRange ?? NSMakeRange(0, 0)
      let line = DisplayList(
        children: typesetter.displayAtoms, range: NSMakeRange(0, NSMaxRange(last)))
      // Graphite patch: a space at the end of a formula counts in its width, as in TeX.
      // Textual ends a piece of inline math with its operator's space (`a +\>`).
      line.width = max(line.width, typesetter.currentPosition.x)
      return line
    }

    static var placeholderColor: CGColor {
      CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    }

    init(
      withFont font: PlatformFont?, style: Style.Level, cramped: Bool, spaced: Bool,
      maxWidth: CGFloat = 0
    ) {
      self.font = font
      self.displayAtoms = [DisplayNode]()
      self.currentPosition = CGPoint.zero
      self.cramped = cramped
      self.spaced = spaced
      self.maxWidth = maxWidth
      self.currentLine = NSMutableAttributedString()
      self.currentAtoms = [Atom]()
      self.style = style
      self.beginningStyle = style
      self.currentLineIndexRange = NSMakeRange(NSNotFound, NSNotFound)
      self.currentLineStartIndex = 0
      // Set minimum line spacing to 20% of fontSize for some breathing room
      self.minimumLineSpacing = (font?.font.size ?? 0) * 0.2
    }

    static func preprocessMathList(_ ml: AtomList?) -> [Atom] {
      // Note: Some of the preprocessing described by the TeX algorithm is done in the finalize method of AtomList.
      // Specifically rules 5 & 6 in Appendix G are handled by finalize.
      // This function does not do a complete preprocessing as specified by TeX either. It removes any special atom types
      // that are not included in TeX and applies Rule 14 to merge ordinary characters.
      var preprocessed = [Atom]()  //  arrayWithCapacity:ml.atoms.count)
      var prevNode: Atom! = nil
      preprocessed.reserveCapacity(ml!.atoms.count)
      for atom in ml!.atoms {
        if atom.type == .ordinary, let boldSymbol = boldOrdinarySymbol(atom.nucleus, fontStyle: atom.fontStyle) {
          // Graphite patch: `\boldsymbol{\nabla}`, `\mathbf{\phi}`.
          atom.nucleus = boldSymbol
        }
        if atom.type == .variable || atom.type == .number {
          // This is not a TeX type node. TeX does this during parsing the input.
          // switch to using the italic math font
          // We convert it to ordinary
          let newFont = changeFont(atom.nucleus, fontStyle: atom.fontStyle)  // mathItalicize(atom.nucleus)
          atom.type = .ordinary
          atom.nucleus = newFont
        } else if atom.type == .unaryOperator {
          // Neither of these are TeX nodes. TeX treats these as Ordinary. So will we.
          atom.type = .ordinary
        }

        // Graphite patch: a decorated list is never merged; it is ordinary only as a class.
        if atom.type == .ordinary, !(atom is DecoratedList) {
          // This is Rule 14 to merge ordinary characters.
          // combine ordinary atoms together
          if prevNode != nil && prevNode.type == .ordinary && prevNode.`subscript` == nil
            && prevNode.superscript == nil && !(prevNode is DecoratedList)
          {
            prevNode.fuse(with: atom)
            // skip the current node, we are done here.
            continue
          }
        }

        // TODO: add italic correction here or in second pass?
        prevNode = atom
        preprocessed.append(atom)
      }
      return preprocessed
    }

    // returns the size of the font in this style
    static func getStyleSize(_ style: Style.Level, font: PlatformFont?) -> CGFloat {
      let original = font!.font.size
      switch style {
      case .display, .text:
        return original
      case .script:
        return original * font!.metrics.scriptScaleDown
      case .scriptOfScript:
        return original * font!.metrics.scriptScriptScaleDown
      }
    }

    func addInterElementSpace(_ prevNode: Atom?, currentType type: AtomType) {
      var interElementSpace = CGFloat(0)
      if prevNode != nil {
        interElementSpace = getInterElementSpace(prevNode!.type, right: type)
      } else if self.spaced {
        // For the first atom of a spaced list, treat it as if it is preceded by an open.
        interElementSpace = getInterElementSpace(.open, right: type)
      }
      self.currentPosition.x += interElementSpace
    }

    // MARK: - Interatom Line Breaking

    // Calculate the width that would result from adding this atom to the current line
    // Returns the approximate width including inter-element spacing
    func calculateAtomWidth(_ atom: Atom, prevNode: Atom?) -> CGFloat {
      // Skip atoms that don't participate in normal width calculation
      // These are handled specially in the rendering code
      if atom.type == .space || atom.type == .style {
        return 0
      }

      // Calculate inter-element spacing (only for types that have defined spacing)
      var interElementSpace: CGFloat = 0
      if prevNode != nil && prevNode!.type != .space && prevNode!.type != .style {
        interElementSpace = getInterElementSpace(prevNode!.type, right: atom.type)
      } else if self.spaced && prevNode?.type != .space {
        interElementSpace = getInterElementSpace(.open, right: atom.type)
      }

      // Calculate the width of the atom's nucleus
      let atomString = NSAttributedString(
        string: atom.nucleus,
        attributes: [
          kCTFontAttributeName as NSAttributedString.Key: styleFont.ctFont as Any
        ])
      let ctLine = CTLineCreateWithAttributedString(atomString as CFAttributedString)
      let atomWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))

      return interElementSpace + atomWidth + widthOfScripts(of: atom)
    }

    /// Graphite patch 27: the room an atom's scripts take after it, which its line needs too. They are typeset in a copy:
    /// typesetting changes a list.
    private func widthOfScripts(of atom: Atom) -> CGFloat {
      let widths = [atom.superscript, atom.`subscript`].compactMap { script in
        script.flatMap { script in
          Typesetter.createLineForMathList(AtomList(script), font: font, style: scriptStyle(), cramped: true)?.width
        }
      }
      return widths.max().map { width in width + styleFont.metrics.spaceAfterScript } ?? 0
    }

    // Calculate the current line width
    func getCurrentLineWidth() -> CGFloat {
      if currentLine.length == 0 {
        return 0
      }
      let attrString = currentLine.mutableCopy() as! NSMutableAttributedString
      attrString.addAttribute(
        kCTFontAttributeName as NSAttributedString.Key, value: styleFont.ctFont as Any,
        range: NSMakeRange(0, attrString.length))
      let ctLine = CTLineCreateWithAttributedString(attrString)
      return CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
    }

    /// Graphite patch 27: whether anything is drawn on the current line; the space a `cases` begins with left an empty line
    /// above its rows.
    var currentLineHoldsAnything: Bool { currentLine.length > 0 || currentLineStartIndex < displayAtoms.count }

    // Check if we should break to a new line before adding this atom
    // Uses look-ahead to find better break points aesthetically
    // Returns true if a line break was performed
    @discardableResult
    func checkAndPerformInteratomLineBreak(_ atom: Atom, prevNode: Atom?, nextAtoms: [Atom] = [])
      -> Bool
    {
      // Only perform interatom breaking when maxWidth is set
      guard maxWidth > 0 else { return false }

      // Don't break if current line is empty. Graphite patch 27: a line that ends in scripts has no current text.
      guard currentLineHoldsAnything else { return false }

      // CRITICAL: Don't break in the middle of words
      // When "équivaut" is decomposed as "é" (accent) + "quivaut" (ordinary),
      // we must not break between them even if the line exceeds maxWidth.
      // Check if currentLine ends with a letter and next atom starts with a letter
      // This prevents breaking mid-word (like "é|quivaut")
      if atom.type == .ordinary && !atom.nucleus.isEmpty {
        let lineText = currentLine.string
        if !lineText.isEmpty {
          let lastChar = lineText.last!
          let firstChar = atom.nucleus.first!

          // If line ends with a letter (no trailing space/punctuation) and next atom
          // starts with a letter, they're part of the same word - don't break!
          // Example: "...é" + "quivaut" should not break
          // But "...km " + "équivaut" can break (has space)
          // IMPORTANT: Only apply this to multi-character atoms (text words), not single
          // letters (math variables). In math "4ac" splits as "4","a","c" - these are
          // separate and CAN be broken between.
          // Graphite patch 27: a single upright letter is one of a word as well, the `e` after the `é` of "donnée".
          if lastChar.isLetter && firstChar.isLetter && (atom.nucleus.count > 1 || atom.fontStyle == .roman) {
            // Don't break - this would split a word
            return false
          }
        }
      }

      // Calculate what the width would be if we add this atom
      // IMPORTANT: Use currentPosition.x instead of getCurrentLineWidth()
      // because currentLine only measures the current text segment, but after
      // superscripts/subscripts, the line may be split into multiple segments.
      // currentPosition.x tracks the actual visual horizontal position.
      let currentLineWidth = getCurrentLineWidth()
      let visualLineWidth = currentPosition.x + currentLineWidth
      let atomWidth = calculateAtomWidth(atom, prevNode: prevNode)
      let projectedWidth = visualLineWidth + atomWidth

      // If we're well within the limit, no need to break
      if projectedWidth <= maxWidth {
        return false
      }

      // We've exceeded the width. Now use break quality scoring to find the best break point.

      // If we're far over the limit (>20% excess), break immediately regardless of quality.
      // Graphite patch 27: so does an atom with scripts, which no later break can take to the next line.
      if projectedWidth > maxWidth * 1.2 || atom.superscript != nil || atom.`subscript` != nil {
        performLineBreak()
        return true
      }

      // We're slightly over the limit. Look ahead to see if there's a better break point coming soon.
      let currentPenalty = calculateBreakPenalty(afterAtom: prevNode, beforeAtom: atom)

      // Look ahead up to 3 atoms to find better break points
      var bestBreakOffset = 0  // 0 = break now (before current atom)
      var bestPenalty = currentPenalty

      var cumulativeWidth = projectedWidth
      var lookAheadPrev = atom

      for (offset, nextAtom) in nextAtoms.prefix(3).enumerated() {
        // Calculate width if we continue to this atom
        let nextAtomWidth = calculateAtomWidth(nextAtom, prevNode: lookAheadPrev)
        cumulativeWidth += nextAtomWidth

        // If we'd be way over the limit, stop looking ahead
        if cumulativeWidth > maxWidth * 1.3 {
          break
        }

        // Calculate penalty for breaking before this next atom
        let penalty = calculateBreakPenalty(afterAtom: lookAheadPrev, beforeAtom: nextAtom)

        // If this is a better break point (lower penalty), remember it
        if penalty < bestPenalty {
          bestPenalty = penalty
          bestBreakOffset = offset + 1  // +1 because we want to break before nextAtom
        }

        // If we found a perfect break point (penalty = 0), use it
        if penalty == 0 {
          break
        }

        lookAheadPrev = nextAtom
      }

      // If best break point is not at current position, defer the break
      if bestBreakOffset > 0 {
        // Don't break yet - continue adding atoms to find the better break point
        return false
      }

      // Break at current position (best option available)
      performLineBreak()
      return true
    }

    // Check if we should break before adding a complex display (fraction, radical, etc.)
    // Returns true if breaking is needed
    // Graphite patch 27: `atom` is what the display was made for, when its scripts, which stand after it, are not in it.
    func shouldBreakBeforeDisplay(
      _ display: DisplayNode, prevNode: Atom?, displayType: AtomType = .ordinary, scriptsOf atom: Atom? = nil
    ) -> Bool {
      // No breaking if no width constraint
      guard maxWidth > 0 else { return false }

      // No breaking if line is empty. Graphite patch: a line holding only earlier displays
      // (a fraction, then a space) has no current text but is not empty.
      guard currentLineHoldsAnything else { return false }

      // Calculate spacing between current content and new display
      var interElementSpace: CGFloat = 0
      if prevNode != nil {
        interElementSpace = getInterElementSpace(prevNode!.type, right: displayType)
      }

      // Calculate projected width. Graphite patch: from where the line's current text
      // starts, as the interatom check measures, not from the start of the line. The text
      // since the last display was measured alone, so a fraction late in a long line went
      // past the width.
      let currentWidth = currentPosition.x + getCurrentLineWidth()
      let projectedWidth = currentWidth + interElementSpace + display.width + (atom.map(widthOfScripts) ?? 0)

      // Break only if it would exceed max width
      return projectedWidth > maxWidth
    }

    /// Graphite patch 27: moves the line that has just ended below everything on the lines before it. How tall a line is
    /// is known only now: a sum with its limits or the rows of a `cases` stood over the line above. What the displays hold
    /// follows their positions.
    private func moveEndedLineClearOfPreviousLines() {
      let displays = displayAtoms[currentLineStartIndex...]
      guard let top = displays.map({ display in display.position.y + display.ascent }).max() else { return }
      if let previousLinesBottom {
        let overlap = top - (previousLinesBottom - minimumLineSpacing / 2)
        if overlap > 0 {
          for display in displays { display.position.y -= overlap }
          currentPosition.y -= overlap
        }
      }
      let bottoms = displays.map { display in display.position.y - display.descent }
      previousLinesBottom = bottoms.min().map { bottom in min(bottom, previousLinesBottom ?? bottom) }
    }

    // Perform line break for complex displays
    func performLineBreak() {
      if currentLine.length > 0 {
        self.addDisplayLine()
      }
      moveEndedLineClearOfPreviousLines()

      // Calculate dynamic line height based on actual content
      let lineHeight = calculateCurrentLineHeight()

      // Move down for new line using dynamic height
      currentPosition.y -= lineHeight
      currentPosition.x = 0

      // Update line start index for next line
      currentLineStartIndex = displayAtoms.count
    }

    // Calculate the height of the current line based on actual display heights
    // Returns the distance to the next line's baseline. Graphite patch 27: what the line has below its own baseline and room
    // for a line of letters; a taller next line is moved down when it has ended. The line's ascent counted too, which left
    // the height of a fraction or a bracket empty below it.
    func calculateCurrentLineHeight() -> CGFloat {
      // If no displays added for current line, use default spacing
      guard currentLineStartIndex < displayAtoms.count else {
        return styleFont.font.size * 1.5
      }

      let maxDescent = displayAtoms[currentLineStartIndex...].reduce(0) { deepest, display in
        max(deepest, currentPosition.y - display.position.y + display.descent)
      }
      let ascentOfLetters = styleFont.font.size * 0.75
      let lineHeight = maxDescent + minimumLineSpacing + ascentOfLetters

      // Ensure we have at least the baseline fontSize spacing for readability
      return max(lineHeight, styleFont.font.size * 1.2)
    }

    // Calculate break penalty score for breaking after a given atom type
    // Lower scores indicate better break points (0 = best, higher = worse)
    func calculateBreakPenalty(afterAtom: Atom?, beforeAtom: Atom?) -> Int {
      // No atom context - neutral penalty
      guard let after = afterAtom else { return 50 }

      let afterType = after.type
      let beforeType = beforeAtom?.type

      // Best break points (penalty = 0): After binary operators, relations, punctuation
      if afterType == .binaryOperator {
        return 0  // Great: break after +, -, ×, ÷
      }
      if afterType == .relation {
        return 0  // Great: break after =, <, >, ≤, ≥
      }
      if afterType == .punctuation {
        return 0  // Great: break after commas, semicolons
      }

      // Good break points (penalty = 10): After ordinary atoms (variables, numbers)
      if afterType == .ordinary {
        return 10  // Good: break after variables like a, b, c
      }

      // Bad break points (penalty = 100): After open brackets or before close brackets
      if afterType == .open {
        return 100  // Bad: don't break immediately after (
      }
      if beforeType == .close {
        return 100  // Bad: don't break immediately before )
      }

      // Worse break points (penalty = 150): Would break operator-operand pairing
      if afterType == .unaryOperator || afterType == .largeOperator {
        return 150  // Worse: don't break after operators like ∑, ∫
      }

      // Neutral default
      return 50
    }

    func createDisplayAtoms(_ preprocessed: [Atom]) {
      // items should contain all the nodes that need to be layed out.
      // convert to a list of DisplayAtoms
      var prevNode: Atom? = nil
      var lastType: AtomType!
      for (index, atom) in preprocessed.enumerated() {
        // Get next atoms for look-ahead (up to 3 atoms ahead)
        let nextAtoms = Array(
          preprocessed.suffix(from: min(index + 1, preprocessed.count)).prefix(3))
        // Graphite patch 28: a product is not cut when the line can end before it. The space before it ends with the line.
        if beginLineForProduct(at: index, of: preprocessed, after: prevNode) { prevNode = nil }
        if let decorated = atom as? DecoratedList {
          // Graphite patch: a decorated list, laid out as one atom of its class and broken
          // before like other complex displays.
          let display = self.makeDecoratedList(decorated)
          let shouldBreak = shouldBreakBeforeDisplay(
            display, prevNode: prevNode, displayType: decorated.type, scriptsOf: decorated)
          if currentLine.length > 0 {
            self.addDisplayLine()
          }
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: decorated.type)
          }
          display.position = currentPosition
          displayAtoms.append(display)
          currentPosition.x += display.width
          if decorated.`subscript` != nil || decorated.superscript != nil {
            self.makeScripts(
              decorated, display: display, index: UInt(decorated.indexRange.location), delta: 0)
          }
          lastType = decorated.type
          prevNode = decorated
          continue
        }
        switch atom.type {
        case .number, .variable, .unaryOperator:
          // These should never appear as they should have been removed by preprocessing
          assertionFailure(
            "These types should never show here as they are removed by preprocessing.")

        case .boundary:
          assertionFailure("A boundary atom should never be inside a mathlist.")

        case .space:
          // stash the existing layout
          if currentLine.length > 0 {
            self.addDisplayLine()
          }
          let space = atom as! Space
          // add the desired space
          currentPosition.x += space.amount * styleFont.metrics.mathUnit
          // Since this is extra space, the desired interelement space between the prevAtom
          // and the next node is still preserved. To avoid resetting the prevAtom and lastType
          // we skip to the next node.
          continue

        case .style:
          // stash the existing layout
          if currentLine.length > 0 {
            self.addDisplayLine()
          }
          let style = atom as! Style
          self.style = style.level ?? beginningStyle
          // We need to preserve the prevNode for any interelement space changes.
          // so we skip to the next node.
          continue

        case .color:
          // Create the colored display first (pass maxWidth for inner breaking)
          let colorAtom = atom as! Color
          let display = Typesetter.createLineForMathList(
            colorAtom.innerList, font: font, style: style, maxWidth: maxWidth)
          display!.setTextColor(forArgument: colorAtom.colorString)

          // Check if we need to break before adding this colored content
          let shouldBreak = shouldBreakBeforeDisplay(
            display!, prevNode: prevNode, displayType: .ordinary)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: .ordinary)
          }

          display!.position = currentPosition
          currentPosition.x += display!.width
          displayAtoms.append(display!)

        case .textColor:
          // Create the text colored display first (pass maxWidth for inner breaking)
          let colorAtom = atom as! TextColor
          // Graphite patch 27: the list is finalized with the atoms around it, and is spaced as they are: a color
          // is no atom of its own, as in MathJax.
          guard let coloredList = colorAtom.innerList,
            let display = Typesetter.createLineForMathList(
              coloredList, font: font, style: style, cramped: cramped, maxWidth: maxWidth)
          else { continue }
          display.setTextColor(forArgument: colorAtom.colorString)

          // Check if we need to break before adding this colored content
          let shouldBreak = shouldBreakBeforeDisplay(
            display, prevNode: prevNode, displayType: coloredList.firstAtomWithClass?.type ?? .ordinary)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else if let firstAtom = coloredList.firstAtomWithClass {
            self.addInterElementSpace(prevNode, currentType: firstAtom.type)
          }

          display.position = currentPosition
          currentPosition.x += display.width
          displayAtoms.append(display)
          if let lastAtom = coloredList.lastAtomWithClass {
            lastType = lastAtom.type
            prevNode = lastAtom
          }
          continue

        case .colorBox:
          // Create the colorbox display first (pass maxWidth for inner breaking)
          let colorboxAtom = atom as! ColorBox
          let display = Typesetter.createLineForMathList(
            colorboxAtom.innerList, font: font, style: style, maxWidth: maxWidth)

          display!.localBackgroundColor = FormulaColor.color(forArgument: colorboxAtom.colorString)

          // Check if we need to break before adding this colorbox
          let shouldBreak = shouldBreakBeforeDisplay(
            display!, prevNode: prevNode, displayType: .ordinary)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: .ordinary)
          }

          display!.position = currentPosition
          currentPosition.x += display!.width
          displayAtoms.append(display!)

        case .radical:
          // Create the radical display first
          let rad = atom as! Radical
          let displayRad = self.makeRadical(rad.radicand, range: rad.indexRange)
          if rad.degree != nil {
            // add the degree to the radical
            let degree = Typesetter.createLineForMathList(
              rad.degree, font: font, style: .scriptOfScript)
            displayRad!.setDegree(degree, fontMetrics: styleFont.metrics)
          }

          // Check if we need to break before adding this radical
          // Radicals are considered as Ord in rule 16.
          let shouldBreak = shouldBreakBeforeDisplay(
            displayRad!, prevNode: prevNode, displayType: .ordinary, scriptsOf: atom)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: .ordinary)
          }

          // Position and add the radical display
          displayRad!.position = currentPosition
          displayAtoms.append(displayRad!)

          currentPosition.x += displayRad!.width

          // add super scripts || subscripts
          if atom.`subscript` != nil || atom.superscript != nil {
            self.makeScripts(
              atom, display: displayRad, index: UInt(rad.indexRange.location), delta: 0)
          }
        // change type to ordinary
        //atom.type = .ordinary;

        case .fraction:
          // Create the fraction display first
          let frac = atom as! Fraction?
          let display = self.makeFraction(frac)

          // Check if we need to break before adding this fraction
          let shouldBreak = shouldBreakBeforeDisplay(
            display!, prevNode: prevNode, displayType: atom.type, scriptsOf: atom)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: atom.type)
          }

          // Position and add the fraction display
          display!.position = currentPosition
          displayAtoms.append(display!)

          currentPosition.x += display!.width

          // add super scripts || subscripts
          if atom.`subscript` != nil || atom.superscript != nil {
            self.makeScripts(
              atom, display: display, index: UInt(frac!.indexRange.location), delta: 0)
          }

        case .largeOperator:
          // Graphite patch 27: broken before like other displays; `\cos` and `\sum` ran past the column. It is measured
          // in a copy, with its limits or scripts, since the display made below is placed as it is made.
          let measuredDisplay =
            maxWidth > 0
            ? Typesetter.createLineForMathList(AtomList(atom: atom.copy()), font: font, style: style, cramped: cramped) : nil
          let shouldBreak =
            measuredDisplay.map { display in shouldBreakBeforeDisplay(display, prevNode: prevNode, displayType: atom.type) } ?? false

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Add inter-element spacing before operator
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: atom.type)
          }

          // Create and position the large operator display
          // makeLargeOp sets position, advances currentPosition.x, and adds scripts
          let op = atom as! LargeOperator?
          let display = self.makeLargeOp(op)
          displayAtoms.append(display!)

        case .inner:
          // Create the inner display first
          let inner = atom as! Inner?
          var display: DisplayNode? = nil
          if inner!.leftBoundary != nil || inner!.rightBoundary != nil {
            // Pass maxWidth to delimited content so it can also break
            // Graphite patch 28: a pair on a line of its own leaves room for its scripts, which it ran past the column by.
            display = self.makeLeftRight(inner, maxWidth: maxWidth > 0 ? max(maxWidth - widthOfScripts(of: atom), maxWidth / 2) : 0)
          } else {
            // Pass maxWidth to inner content so it can also break
            display = Typesetter.createLineForMathList(
              inner!.innerList, font: font, style: style, cramped: cramped, maxWidth: maxWidth)
          }

          // Check if we need to break before adding this inner content
          let shouldBreak = shouldBreakBeforeDisplay(
            display!, prevNode: prevNode, displayType: .inner, scriptsOf: atom)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: atom.type)
          }

          // Position and add the inner display
          display!.position = currentPosition
          currentPosition.x += display!.width
          displayAtoms.append(display!)

          // add super scripts || subscripts
          if atom.`subscript` != nil || atom.superscript != nil {
            self.makeScripts(
              atom, display: display, index: UInt(atom.indexRange.location), delta: 0)
          }

        case .underline:
          let under = atom as! Underline?
          let display = self.makeUnderline(under)
          // Graphite patch 27: broken before like other displays.
          let shouldBreak = shouldBreakBeforeDisplay(display!, prevNode: prevNode, scriptsOf: atom)
          // stash the existing layout
          if currentLine.length > 0 {
            self.addDisplayLine()
          }
          if shouldBreak {
            performLineBreak()
          } else {
            // Underline is considered as Ord in rule 16.
            self.addInterElementSpace(prevNode, currentType: .ordinary)
          }
          atom.type = .ordinary

          display!.position = currentPosition
          displayAtoms.append(display!)
          currentPosition.x += display!.width
          // add super scripts || subscripts
          if atom.`subscript` != nil || atom.superscript != nil {
            self.makeScripts(
              atom, display: display, index: UInt(atom.indexRange.location), delta: 0)
          }

        case .horizontalBrace:
          // Graphite patch: a brace under or over its argument, with its label beyond it.
          // Considered as Ord in rule 16, and broken before like other complex displays.
          let brace = atom as! HorizontalBrace
          let display = self.makeHorizontalBrace(brace)

          let shouldBreak = shouldBreakBeforeDisplay(
            display, prevNode: prevNode, displayType: .ordinary)
          if currentLine.length > 0 {
            self.addDisplayLine()
          }
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: .ordinary)
          }
          atom.type = .ordinary

          display.position = currentPosition
          displayAtoms.append(display)
          currentPosition.x += display.width

          // The script that is not the label is set as an ordinary script.
          let remainingScripts = Atom(type: .ordinary, nucleus: "")
          remainingScripts.indexRange = atom.indexRange
          remainingScripts.superscript = brace.isOver ? nil : atom.superscript
          remainingScripts.subscript = brace.isOver ? atom.subscript : nil
          if remainingScripts.subscript != nil || remainingScripts.superscript != nil {
            self.makeScripts(
              remainingScripts, display: display, index: UInt(atom.indexRange.location), delta: 0)
          }

        case .overline:
          let over = atom as! Overline?
          let display = self.makeOverline(over)
          // Graphite patch 27: broken before like other displays.
          let shouldBreak = shouldBreakBeforeDisplay(display!, prevNode: prevNode, scriptsOf: atom)
          // stash the existing layout
          if currentLine.length > 0 {
            self.addDisplayLine()
          }
          if shouldBreak {
            performLineBreak()
          } else {
            // Overline is considered as Ord in rule 16.
            self.addInterElementSpace(prevNode, currentType: .ordinary)
          }
          atom.type = .ordinary

          display!.position = currentPosition
          displayAtoms.append(display!)
          currentPosition.x += display!.width
          // add super scripts || subscripts
          if atom.`subscript` != nil || atom.superscript != nil {
            self.makeScripts(
              atom, display: display, index: UInt(atom.indexRange.location), delta: 0)
          }

        case .accent:
          if maxWidth > 0, let accentedLetter = Self.accentedTextLetter(atom as! Accent) {
            // When line wrapping is enabled, an accented letter of a word is drawn inline
            // to avoid premature line flushing

            // Add inter-element spacing
            if prevNode != nil {
              let interElementSpace = self.getInterElementSpace(prevNode!.type, right: .ordinary)
              if currentLine.length > 0 {
                if interElementSpace > 0 {
                  currentLine.addAttribute(
                    kCTKernAttributeName as NSAttributedString.Key,
                    value: NSNumber(floatLiteral: interElementSpace),
                    range: currentLine.mutableString.rangeOfComposedCharacterSequence(
                      at: currentLine.length - 1))
                }
              } else {
                currentPosition.x += interElementSpace
              }
            }

            // Add the properly composed accented character
            let current = NSAttributedString(string: accentedLetter)
            currentLine.append(current)

            // Don't check for line breaks here - accented characters are part of words
            // and breaking after each one would split words like "équivaut" into "é" + "quivaut"
            // Line breaking is handled in the regular .ordinary case below

            // Add to atom list
            if currentLineIndexRange.location == NSNotFound {
              currentLineIndexRange = atom.indexRange
            } else {
              currentLineIndexRange.length += atom.indexRange.length
            }
            currentAtoms.append(atom)

            // Treat accent as ordinary for spacing purposes
            atom.type = .ordinary
          } else {
            // Check if we need to break the line due to width constraints
            self.checkAndBreakLine()
            // Graphite patch 27: broken before like a radical when it does not fit.
            let display = self.makeAccent(atom as! Accent?)
            let shouldBreak = shouldBreakBeforeDisplay(display!, prevNode: prevNode, scriptsOf: atom)
            // stash the existing layout
            if currentLine.length > 0 {
              self.addDisplayLine()
            }
            if shouldBreak {
              performLineBreak()
            } else {
              // Accent is considered as Ord in rule 16.
              self.addInterElementSpace(prevNode, currentType: .ordinary)
            }
            atom.type = .ordinary

            display!.position = currentPosition
            displayAtoms.append(display!)
            currentPosition.x += display!.width

            // add super scripts || subscripts
            if atom.`subscript` != nil || atom.superscript != nil {
              self.makeScripts(
                atom, display: display, index: UInt(atom.indexRange.location), delta: 0)
            }
          }

        case .table:
          // Create the table display first
          let table = atom as! Table?
          let display = self.makeTable(table)

          // Check if we need to break before adding this table
          // We will consider tables as inner
          let shouldBreak = shouldBreakBeforeDisplay(
            display!, prevNode: prevNode, displayType: .inner)

          // Flush current line to convert accumulated text to displays
          if currentLine.length > 0 {
            self.addDisplayLine()
          }

          // Perform line break if needed
          if shouldBreak {
            performLineBreak()
          } else {
            self.addInterElementSpace(prevNode, currentType: .inner)
          }
          atom.type = .inner

          display!.position = currentPosition
          displayAtoms.append(display!)
          currentPosition.x += display!.width
        // A table doesn't have subscripts or superscripts

        case .ordinary, .binaryOperator, .relation, .open, .close, .placeholder, .punctuation:
          // the rendering for all the rest is pretty similar
          // All we need is render the character and set the interelement space.

          // INTERATOM LINE BREAKING: Check if we need to break before adding this atom
          // Pass nextAtoms for look-ahead to find better break points
          checkAndPerformInteratomLineBreak(atom, prevNode: prevNode, nextAtoms: nextAtoms)
          // Graphite patch 27: the space around an operator, or between words, ends with its line.
          let beginsLine = currentLineStartIndex > 0 && currentLine.length == 0 && currentPosition.x == 0

          if prevNode != nil, !beginsLine {
            let interElementSpace = self.getInterElementSpace(prevNode!.type, right: atom.type)
            if currentLine.length > 0 {
              if interElementSpace > 0 {
                // add a kerning of that space to the previous character
                currentLine.addAttribute(
                  kCTKernAttributeName as NSAttributedString.Key,
                  value: NSNumber(floatLiteral: interElementSpace),
                  range: currentLine.mutableString.rangeOfComposedCharacterSequence(
                    at: currentLine.length - 1))
              }
            } else {
              // increase the space
              currentPosition.x += interElementSpace
            }
          }
          var current: NSAttributedString? = nil
          if atom.type == .placeholder {
            let color = Typesetter.placeholderColor
            current = NSAttributedString(
              string: atom.nucleus,
              attributes: [kCTForegroundColorAttributeName as NSAttributedString.Key: color]
            )
          } else {
            current = NSAttributedString(
              string: beginsLine ? String(atom.nucleus.drop { character in character == " " }) : atom.nucleus)
          }

          currentLine.append(current!)

          // Universal line breaking: only for simple atoms (no scripts)
          // This works for text, mixed text+math, and simple equations
          let isSimpleAtom = (atom.`subscript` == nil && atom.superscript == nil)

          if isSimpleAtom && maxWidth > 0 {
            // Measure the current line width
            let attrString = currentLine.mutableCopy() as! NSMutableAttributedString
            attrString.addAttribute(
              kCTFontAttributeName as NSAttributedString.Key, value: styleFont.ctFont as Any,
              range: NSMakeRange(0, attrString.length))
            let ctLine = CTLineCreateWithAttributedString(attrString)
            let segmentWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))

            // IMPORTANT: Account for currentPosition.x to get the true visual line width
            // After superscripts/subscripts, currentPosition.x > 0 because previous segments
            // have been rendered and flushed
            let visualLineWidth = currentPosition.x + segmentWidth

            if visualLineWidth > maxWidth {
              // Line is too wide - need to find a break point
              // IMPORTANT: Use remaining width, not full maxWidth, because currentPosition.x
              // may be > 0 if we've already rendered segments on this visual line
              breakCurrentLine(toFit: max(0, maxWidth - currentPosition.x))
              // If no break point found, let it overflow (better than breaking mid-word)
            }
          }

          // add the atom to the current range
          if currentLineIndexRange.location == NSNotFound {
            currentLineIndexRange = atom.indexRange
          } else {
            currentLineIndexRange.length += atom.indexRange.length
          }
          // add the fused atoms
          if !atom.fusedAtoms.isEmpty {
            currentAtoms.append(contentsOf: atom.fusedAtoms)  //.addObjectsFromArray:atom.fusedAtoms)
          } else {
            currentAtoms.append(atom)
          }

          // add super scripts || subscripts
          if atom.`subscript` != nil || atom.superscript != nil {
            // stash the existing line
            // We don't check currentLine.length here since we want to allow empty lines with super/sub scripts.
            let line = self.addDisplayLine()
            var delta = CGFloat(0)
            if !atom.nucleus.isEmpty {
              // Use the italic correction of the last character.
              let index = atom.nucleus.index(before: atom.nucleus.endIndex)
              let glyph = self.findGlyphForCharacterAtIndex(index, inString: atom.nucleus)
              delta = styleFont.metrics.italicCorrection(forGlyph: glyph)
            }
            if delta > 0 && atom.`subscript` == nil {
              // Add a kern of delta
              currentPosition.x += delta
            }
            self.makeScripts(
              atom, display: line, index: UInt(NSMaxRange(atom.indexRange) - 1), delta: delta)
          }
        }  // switch
        lastType = atom.type
        prevNode = atom
      }  // node loop
      if currentLine.length > 0 {
        self.addDisplayLine()
      }
      if maxWidth > 0 { moveEndedLineClearOfPreviousLines() }
      if spaced && lastType != nil {
        // If spaced then add an interelement space between the last type and close
        let display = displayAtoms.last
        let interElementSpace = self.getInterElementSpace(lastType, right: .close)
        display?.width += interElementSpace
      }
    }

    // MARK: - Unicode-aware Line Breaking

    // Find the best break point using Core Text, with conservative number protection
    func findBestBreakPoint(in line: NSAttributedString, maxWidth: CGFloat) -> String.Index? {
      let text = line.string
      let typesetter = CTTypesetterCreateWithAttributedString(line as CFAttributedString)
      let suggestedBreak = CTTypesetterSuggestLineBreak(typesetter, 0, Double(maxWidth))

      guard suggestedBreak > 0 else {
        return nil
      }

      // IMPORTANT: CTTypesetterSuggestLineBreak returns a UTF-16 code unit offset,
      // but Swift String.Index works with Unicode extended grapheme clusters.
      // We must convert from UTF-16 space to String.Index properly to avoid
      // breaking in the middle of Unicode characters (like "é" in "équivaut").

      // Convert UTF-16 offset to String.Index
      guard
        let utf16Index = text.utf16.index(
          text.utf16.startIndex, offsetBy: suggestedBreak, limitedBy: text.utf16.endIndex),
        let breakIndex = String.Index(utf16Index, within: text)
      else {
        return nil
      }

      // Conservative check: verify we're not breaking within a number
      if isBreakingSafeForNumbers(text: text, breakIndex: breakIndex) {
        return breakIndex
      }

      // If the suggested break would split a number, find the previous safe break point
      return findPreviousSafeBreak(in: text, before: breakIndex)
    }

    // Check if breaking at this index would split a number
    func isBreakingSafeForNumbers(text: String, breakIndex: String.Index) -> Bool {
      guard breakIndex > text.startIndex && breakIndex < text.endIndex else {
        return true
      }

      // Check a small window around the break point
      let beforeIndex = text.index(before: breakIndex)
      let charBefore = text[beforeIndex]
      let charAfter = text[breakIndex]

      // Number separators in various locales
      let numberSeparators: Set<Character> = [
        ".", ",",  // Decimal/thousands (EN/FR)
        "'",  // Thousands (CH)
        "\u{00A0}",  // Non-breaking space (FR thousands)
        "\u{2009}",  // Thin space (sometimes used)
        "\u{202F}",  // Narrow no-break space (FR)
      ]

      // Pattern 1: digit + separator + digit (e.g., "3.14" or "3,14")
      if charBefore.isNumber && numberSeparators.contains(charAfter) {
        // Check if there's a digit after the separator
        let nextIndex = text.index(after: breakIndex)
        if nextIndex < text.endIndex && text[nextIndex].isNumber {
          return false  // Don't break: this looks like "3.|14"
        }
      }

      // Pattern 2: separator + digit, check if previous is digit
      if numberSeparators.contains(charBefore) && charAfter.isNumber {
        // Check if there's a digit before the separator
        if beforeIndex > text.startIndex {
          let prevIndex = text.index(before: beforeIndex)
          if text[prevIndex].isNumber {
            return false  // Don't break: this looks like "3,|14"
          }
        }
      }

      // Pattern 3: digit + digit (shouldn't happen with CTTypesetter, but be safe)
      if charBefore.isNumber && charAfter.isNumber {
        return false  // Don't break within consecutive digits
      }

      // Pattern 4: digit + space + digit (French: "1 000 000")
      if charBefore.isNumber && charAfter.isWhitespace {
        let nextIndex = text.index(after: breakIndex)
        if nextIndex < text.endIndex && text[nextIndex].isNumber {
          return false  // Don't break: this looks like "1 |000"
        }
      }

      return true  // Safe to break
    }

    // Find previous safe break point before the given index
    func findPreviousSafeBreak(in text: String, before breakIndex: String.Index) -> String.Index? {
      var currentIndex = breakIndex

      // Walk backwards to find a space or safe break
      while currentIndex > text.startIndex {
        currentIndex = text.index(before: currentIndex)

        // Prefer breaking at whitespace (safest option)
        if text[currentIndex].isWhitespace {
          return text.index(after: currentIndex)  // Break after the space
        }

        // Check if this would be safe
        if isBreakingSafeForNumbers(text: text, breakIndex: currentIndex) {
          return currentIndex
        }
      }

      return nil
    }

    // Check if the current line exceeds maxWidth and break if needed
    func checkAndBreakLine() {
      guard maxWidth > 0 && currentLine.length > 0 else { return }

      // Measure the current line width
      let attrString = currentLine.mutableCopy() as! NSMutableAttributedString
      attrString.addAttribute(
        kCTFontAttributeName as NSAttributedString.Key, value: styleFont.ctFont as Any,
        range: NSMakeRange(0, attrString.length))
      let ctLine = CTLineCreateWithAttributedString(attrString)
      let lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))

      guard lineWidth > maxWidth else { return }

      breakCurrentLine(toFit: maxWidth)
    }

    /// Graphite patch 27: ends the line at the last place that fits `width`, and goes on with what follows it on the next.
    /// Both parts are cut out of the attributed line, whose attributes are the spaces around operators; without a place
    /// to break the line overflows.
    private func breakCurrentLine(toFit width: CGFloat) {
      let line = NSMutableAttributedString(attributedString: currentLine)
      line.addAttribute(
        kCTFontAttributeName as NSAttributedString.Key, value: styleFont.ctFont as Any,
        range: NSRange(location: 0, length: line.length))
      guard let breakIndex = findBestBreakPoint(in: line, maxWidth: width) else { return }
      let breakOffset = breakIndex.utf16Offset(in: line.string)
      guard breakOffset > 0 else { return }

      let firstLine = NSMutableAttributedString(
        attributedString: line.attributedSubstring(from: NSRange(location: 0, length: breakOffset)))
      // The space after the operator that ends a line belongs to neither line.
      firstLine.removeAttribute(
        kCTKernAttributeName as NSAttributedString.Key,
        range: firstLine.mutableString.rangeOfComposedCharacterSequence(at: breakOffset - 1))
      let drawnLine = CTLineCreateWithAttributedString(firstLine)
      let firstLineWidth = CTLineGetTypographicBounds(drawnLine, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(drawnLine)
      if currentPosition.x > 0, firstLineWidth > width {
        // Nothing fits after what stands on the line already.
        currentLine = NSMutableAttributedString()
        performLineBreak()
        currentLine = line
        return
      }
      currentLine = firstLine
      performLineBreak()

      currentLine = NSMutableAttributedString(
        attributedString: line.attributedSubstring(from: NSRange(location: breakOffset, length: line.length - breakOffset)))
    }

    @discardableResult
    func addDisplayLine() -> DisplayTextRun? {
      // add the font
      currentLine.addAttribute(
        kCTFontAttributeName as NSAttributedString.Key, value: styleFont.ctFont as Any,
        range: NSMakeRange(0, currentLine.length))
      currentLine.addAttribute(
        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String),
        value: true,
        range: NSMakeRange(0, currentLine.length))
      /*assert(currentLineIndexRange.length == numCodePoints(currentLine.string),
       "The length of the current line: %@ does not match the length of the range (%d, %d)",
       currentLine, currentLineIndexRange.location, currentLineIndexRange.length);*/

      setGlyphsOfPrimesAndSlashes()

      let attributedString = currentLine.copy() as! NSAttributedString
      let line = CTLineCreateWithAttributedString(attributedString)
      let displayAtom = DisplayTextRun(
        attributedString: attributedString,
        font: styleFont.font,
        position: currentPosition,
        range: currentLineIndexRange,
        atoms: currentAtoms
      )
      let width = CTLineGetTypographicBounds(line, nil, nil, nil)
      let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
      displayAtom.width = width
      displayAtom.ascent = max(0, bounds.maxY)
      displayAtom.descent = max(0, 0 - bounds.minY)
      self.displayAtoms.append(displayAtom)
      // update the position
      currentPosition.x += displayAtom.width
      // clear the string and the range
      currentLine = NSMutableAttributedString()
      currentAtoms = [Atom]()
      currentLineIndexRange = NSMakeRange(NSNotFound, NSNotFound)
      return displayAtom
    }

    /// Graphite patch 27: a script's prime is the font's glyph for one, which is large and stands low, as in TeX: the
    /// text's is small and already raised. The slash of `\not` stands in the middle of what it strikes out.
    private func setGlyphsOfPrimesAndSlashes() {
      let text = currentLine.string
      guard text.unicodeScalars.contains(where: { scalar in scalar == "\u{2032}" || scalar == "\u{2035}" || scalar == "\u{0338}" })
      else { return }
      for (offset, unit) in text.utf16.enumerated() {
        let range = NSRange(location: offset, length: 1)
        if unit == 0x0338 {
          let struckOutRange = (text as NSString).rangeOfComposedCharacterSequence(at: offset)
          let baseRange = NSRange(location: struckOutRange.location, length: offset - struckOutRange.location)
          guard baseRange.length > 0 else { continue }
          let base = Array(text.utf16)[baseRange.location..<offset]
          var glyphs = [CGGlyph](repeating: 0, count: base.count)
          CTFontGetGlyphsForCharacters(styleFont.ctFont, Array(base), &glyphs, base.count)
          var units: [UniChar] = [unit]
          var slash = CGGlyph()
          CTFontGetGlyphsForCharacters(styleFont.ctFont, &units, &slash, 1)
          let baseWidth = CTFontGetAdvancesForGlyphs(styleFont.ctFont, .horizontal, &glyphs, nil, 1)
          let slashMiddle = CTFontGetBoundingRectsForGlyphs(styleFont.ctFont, .horizontal, &slash, nil, 1).midX
          let shift = baseWidth / 2 + slashMiddle
          let kernKey = kCTKernAttributeName as NSAttributedString.Key
          let spaceAfter = currentLine.attribute(kernKey, at: offset, effectiveRange: nil) as? CGFloat ?? 0
          currentLine.addAttribute(kernKey, value: -shift, range: baseRange)
          currentLine.addAttribute(kernKey, value: spaceAfter + shift, range: range)
        } else if style.isScript, unit == 0x2032 || unit == 0x2035 {
          let name = (unit == 0x2032 ? "minute" : "primereversed") + (style == .script ? ".st" : ".sts")
          let character = (text as NSString).substring(with: range)
          guard let glyph = CTGlyphInfoCreateWithGlyphName(name as CFString, styleFont.ctFont, character as CFString) else { continue }
          currentLine.addAttribute(kCTGlyphInfoAttributeName as NSAttributedString.Key, value: glyph, range: range)
          // Two primes side by side would be one range, which gets no glyph: the offset keeps them apart.
          currentLine.addAttribute(NSAttributedString.Key("primeOffset"), value: offset, range: range)
        }
      }
    }

    // MARK: - Spacing

    // Returned in units of mu = 1/18 em.
    private func getSpacingInMu(_ type: InterElementSpaceType) -> Int {
      // let valid = [Style.Level.display, .text]
      switch type {
      case .invalid: return -1
      case .none: return 0
      case .thin: return 3
      case .nsThin: return style.isNotScript ? 3 : 0
      case .nsMedium: return style.isNotScript ? 4 : 0
      case .nsThick: return style.isNotScript ? 5 : 0
      }
    }

    func getInterElementSpace(_ left: AtomType, right: AtomType) -> CGFloat {
      let leftIndex = getInterElementSpaceArrayIndexForType(left, row: true)
      let rightIndex = getInterElementSpaceArrayIndexForType(right, row: false)
      let spaceArray = getInterElementSpaces()[Int(leftIndex)]
      let spaceTypeObj = spaceArray[Int(rightIndex)]
      let spaceType = spaceTypeObj
      assert(spaceType != .invalid, "Invalid space between \(left) and \(right)")

      let spaceMultipler = self.getSpacingInMu(spaceType)
      if spaceMultipler > 0 {
        // 1 em = size of font in pt. space multipler is in multiples mu or 1/18 em
        return CGFloat(spaceMultipler) * styleFont.metrics.mathUnit
      }
      return 0
    }

    // MARK: - Subscript/Superscript

    func scriptStyle() -> Style.Level {
      switch style {
      case .display, .text: return .script
      case .script, .scriptOfScript: return .scriptOfScript
      }
    }

    // subscript is always cramped
    func subscriptCramped() -> Bool { true }

    // superscript is cramped only if the current style is cramped
    func superScriptCramped() -> Bool { cramped }

    func superScriptShiftUp() -> CGFloat {
      if cramped {
        return styleFont.metrics.superscriptShiftUpCramped
      } else {
        return styleFont.metrics.superscriptShiftUp
      }
    }

    // make scripts for the last atom
    // index is the index of the element which is getting the sub/super scripts.
    func makeScripts(_ atom: Atom?, display: DisplayNode?, index: UInt, delta: CGFloat) {
      assert(atom!.`subscript` != nil || atom!.superscript != nil)

      var superScriptShiftUp = 0.0
      var subscriptShiftDown = 0.0

      display?.hasScript = true
      if !(display is DisplayTextRun) {
        // get the font in script style
        let scriptFontSize = Self.getStyleSize(self.scriptStyle(), font: font)
        let scriptFont = font.withSize(scriptFontSize)
        let scriptFontMetrics = scriptFont.metrics

        // if it is not a simple line then
        superScriptShiftUp = display!.ascent - scriptFontMetrics.superscriptBaselineDropMax
        subscriptShiftDown = display!.descent + scriptFontMetrics.subscriptBaselineDropMin
      }

      if atom!.superscript == nil {
        assert(atom!.`subscript` != nil)
        let _subscript = Typesetter.createLineForMathList(
          atom!.`subscript`, font: font, style: self.scriptStyle(), cramped: self.subscriptCramped()
        )
        _subscript?.linePosition = .`subscript`
        _subscript?.index = Int(index)

        subscriptShiftDown = fmax(subscriptShiftDown, styleFont.metrics.subscriptShiftDown)
        subscriptShiftDown = fmax(
          subscriptShiftDown, _subscript!.ascent - styleFont.metrics.subscriptTopMax)
        // add the subscript
        _subscript?.position = CGPointMake(
          currentPosition.x, currentPosition.y - subscriptShiftDown)
        displayAtoms.append(_subscript!)
        // update the position
        currentPosition.x += _subscript!.width + styleFont.metrics.spaceAfterScript
        return
      }

      let superscript = Typesetter.createLineForMathList(
        atom!.superscript, font: font, style: self.scriptStyle(), cramped: self.superScriptCramped()
      )
      superscript!.linePosition = .superscript
      superscript!.index = Int(index)
      superScriptShiftUp = fmax(superScriptShiftUp, self.superScriptShiftUp())
      superScriptShiftUp = fmax(
        superScriptShiftUp, superscript!.descent + styleFont.metrics.superscriptBottomMin)

      if atom!.`subscript` == nil {
        superscript!.position = CGPointMake(
          currentPosition.x, currentPosition.y + superScriptShiftUp)
        displayAtoms.append(superscript!)
        // update the position
        currentPosition.x += superscript!.width + styleFont.metrics.spaceAfterScript
        return
      }
      let ssubscript = Typesetter.createLineForMathList(
        atom!.`subscript`, font: font, style: self.scriptStyle(), cramped: self.subscriptCramped())
      ssubscript!.linePosition = .`subscript`
      ssubscript!.index = Int(index)
      subscriptShiftDown = fmax(subscriptShiftDown, styleFont.metrics.subscriptShiftDown)

      // joint positioning of subscript & superscript
      let subSuperScriptGap =
        (superScriptShiftUp - superscript!.descent) + (subscriptShiftDown - ssubscript!.ascent)
      if subSuperScriptGap < styleFont.metrics.subSuperscriptGapMin {
        // Set the gap to atleast as much
        subscriptShiftDown += styleFont.metrics.subSuperscriptGapMin - subSuperScriptGap
        let superscriptBottomDelta =
          styleFont.metrics.superscriptBottomMaxWithSubscript
          - (superScriptShiftUp - superscript!.descent)
        if superscriptBottomDelta > 0 {
          // superscript is lower than the max allowed by the font with a subscript.
          superScriptShiftUp += superscriptBottomDelta
          subscriptShiftDown -= superscriptBottomDelta
        }
      }
      // The delta is the italic correction above that shift superscript position
      superscript?.position = CGPointMake(
        currentPosition.x + delta, currentPosition.y + superScriptShiftUp)
      displayAtoms.append(superscript!)
      ssubscript?.position = CGPointMake(currentPosition.x, currentPosition.y - subscriptShiftDown)
      displayAtoms.append(ssubscript!)
      currentPosition.x +=
        max(superscript!.width + delta, ssubscript!.width) + styleFont.metrics.spaceAfterScript
    }

    // MARK: - Fractions

    func numeratorShiftUp(_ hasRule: Bool) -> CGFloat {
      if hasRule {
        if style == .display {
          return styleFont.metrics.fractionNumeratorDisplayStyleShiftUp
        } else {
          return styleFont.metrics.fractionNumeratorShiftUp
        }
      } else {
        if style == .display {
          return styleFont.metrics.stackTopDisplayStyleShiftUp
        } else {
          return styleFont.metrics.stackTopShiftUp
        }
      }
    }

    func numeratorGapMin() -> CGFloat {
      if style == .display {
        return styleFont.metrics.fractionNumeratorDisplayStyleGapMin
      } else {
        return styleFont.metrics.fractionNumeratorGapMin
      }
    }

    func denominatorShiftDown(_ hasRule: Bool) -> CGFloat {
      if hasRule {
        if style == .display {
          return styleFont.metrics.fractionDenominatorDisplayStyleShiftDown
        } else {
          return styleFont.metrics.fractionDenominatorShiftDown
        }
      } else {
        if style == .display {
          return styleFont.metrics.stackBottomDisplayStyleShiftDown
        } else {
          return styleFont.metrics.stackBottomShiftDown
        }
      }
    }

    func denominatorGapMin() -> CGFloat {
      if style == .display {
        return styleFont.metrics.fractionDenominatorDisplayStyleGapMin
      } else {
        return styleFont.metrics.fractionDenominatorGapMin
      }
    }

    func stackGapMin() -> CGFloat {
      if style == .display {
        return styleFont.metrics.stackDisplayStyleGapMin
      } else {
        return styleFont.metrics.stackGapMin
      }
    }

    func fractionDelimiterHeight() -> CGFloat {
      if style == .display {
        return styleFont.metrics.fractionDelimiterDisplayStyleSize
      } else {
        return styleFont.metrics.fractionDelimiterSize
      }
    }

    // Graphite patch: a fraction's parts are one style smaller than the fraction, as in TeX and
    // MathJax. Upstream kept them in the style around the fraction.
    func fractionStyle() -> Style.Level {
      switch style {
      case .display: return .text
      case .text: return .script
      case .script, .scriptOfScript: return .scriptOfScript
      }
    }

    /// Graphite patch: what MathJax's `mfrac` leaves at a fraction's sides, in em of the fraction's
    /// own style. TeX's `\nulldelimiterspace` stays empty where no delimiter takes its place, and a
    /// fraction's rule reaches past its wider part.
    static let nullDelimiterSpaceInEm: CGFloat = 0.12
    static let fractionRuleOverhangInEm: CGFloat = 0.1
    /// Graphite patch: MathJax's `\strut`, the least room of each part of a `\cfrac`.
    static let strutAscentInEm: CGFloat = 0.86
    static let strutDescentInEm: CGFloat = 0.3

    func makeFraction(_ frac: Fraction?) -> DisplayNode? {
      // lay out the parts of the fraction
      let numeratorStyle: Style.Level
      let denominatorStyle: Style.Level

      // Graphite patch: \dfrac and \tfrac set the whole fraction in their style, as TeX does, for
      // its shifts, gaps and delimiters too, and the parts one style smaller.
      let surroundingStyle = style
      if let wholeStyle = frac!.wholeStyle { style = wholeStyle }
      defer { style = surroundingStyle }

      if frac!.isContinuedFraction {
        // Graphite patch: `\strut\textstyle` in each part, as in MathJax's `AmsMethods.CFrac`.
        numeratorStyle = .text
        denominatorStyle = .text
      } else {
        let fractionStyle = self.fractionStyle
        numeratorStyle = fractionStyle()
        denominatorStyle = fractionStyle()
      }

      let numeratorDisplay = Typesetter.createLineForMathList(
        frac!.numerator, font: font, style: numeratorStyle, cramped: false)
      let denominatorDisplay = Typesetter.createLineForMathList(
        frac!.denominator, font: font, style: denominatorStyle, cramped: true)
      if frac!.isContinuedFraction {
        // MathJax's `\strut` stands before the `\textstyle`, so it is the size of a plain fraction's part.
        let strutEm = Self.getStyleSize(fractionStyle(), font: font)
        for part in [numeratorDisplay, denominatorDisplay] {
          part!.ascent = max(part!.ascent, Self.strutAscentInEm * strutEm)
          part!.descent = max(part!.descent, Self.strutDescentInEm * strutEm)
        }
      }

      // determine the location of the numerator
      var numeratorShiftUp = self.numeratorShiftUp(frac!.hasRule)
      var denominatorShiftDown = self.denominatorShiftDown(frac!.hasRule)
      let barLocation = styleFont.metrics.axisHeight
      let ownRuleThickness = frac!.ruleThicknessInEm.map { thickness in thickness * styleFont.font.size }
      let barThickness = frac!.hasRule ? ownRuleThickness ?? styleFont.metrics.fractionRuleThickness : 0

      if frac!.hasRule {
        // This is the difference between the lowest edge of the numerator and the top edge of the fraction bar
        let distanceFromNumeratorToBar =
          (numeratorShiftUp - numeratorDisplay!.descent) - (barLocation + barThickness / 2)
        // The distance should at least be displayGap
        let minNumeratorGap = self.numeratorGapMin
        if distanceFromNumeratorToBar < minNumeratorGap() {
          // This makes the distance between the bottom of the numerator and the top edge of the fraction bar
          // at least minNumeratorGap.
          numeratorShiftUp += (minNumeratorGap() - distanceFromNumeratorToBar)
        }

        // Do the same for the denominator
        // This is the difference between the top edge of the denominator and the bottom edge of the fraction bar
        let distanceFromDenominatorToBar =
          (barLocation - barThickness / 2) - (denominatorDisplay!.ascent - denominatorShiftDown)
        // The distance should at least be denominator gap
        let minDenominatorGap = self.denominatorGapMin
        if distanceFromDenominatorToBar < minDenominatorGap() {
          // This makes the distance between the top of the denominator and the bottom of the fraction bar to be exactly
          // minDenominatorGap
          denominatorShiftDown += (minDenominatorGap() - distanceFromDenominatorToBar)
        }
      } else {
        // This is the distance between the numerator and the denominator
        let clearance =
          (numeratorShiftUp - numeratorDisplay!.descent)
          - (denominatorDisplay!.ascent - denominatorShiftDown)
        // This is the minimum clearance between the numerator and denominator.
        let minGap = self.stackGapMin()
        if clearance < minGap {
          numeratorShiftUp += (minGap - clearance) / 2
          denominatorShiftDown += (minGap - clearance) / 2
        }
      }

      let display = DisplayFraction(
        numerator: numeratorDisplay, denominator: denominatorDisplay, position: currentPosition,
        range: frac!.indexRange)

      display.numeratorUp = numeratorShiftUp
      display.denominatorDown = denominatorShiftDown
      display.lineThickness = barThickness
      display.linePosition = barLocation
      let em = styleFont.font.size
      display.ruleOverhang = frac!.hasRule ? Self.fractionRuleOverhangInEm * em : 0
      if frac!.leftDelimiter.isEmpty && frac!.rightDelimiter.isEmpty {
        display.nullDelimiterSpace = Self.nullDelimiterSpaceInEm * em
        return display
      } else {
        return self.addDelimitersToFractionDisplay(display, forFraction: frac)
      }
    }

    func addDelimitersToFractionDisplay(_ display: DisplayFraction?, forFraction frac: Fraction?)
      -> DisplayNode?
    {
      assert(
        !frac!.leftDelimiter.isEmpty || !frac!.rightDelimiter.isEmpty,
        "Fraction should have a delimiters to call this function")

      var innerElements = [DisplayNode]()
      let glyphHeight = self.fractionDelimiterHeight
      var position = CGPoint.zero
      if !frac!.leftDelimiter.isEmpty {
        let leftGlyph = self.findGlyphForBoundary(frac!.leftDelimiter, withHeight: glyphHeight())
        leftGlyph!.position = position
        position.x += leftGlyph!.width
        innerElements.append(leftGlyph!)
      }

      display!.position = position
      position.x += display!.width
      innerElements.append(display!)

      if !frac!.rightDelimiter.isEmpty {
        let rightGlyph = self.findGlyphForBoundary(frac!.rightDelimiter, withHeight: glyphHeight())
        rightGlyph!.position = position
        position.x += rightGlyph!.width
        innerElements.append(rightGlyph!)
      }
      let innerDisplay = DisplayList(children: innerElements, range: frac!.indexRange)
      innerDisplay.position = currentPosition
      return innerDisplay
    }

    // MARK: - Radicals

    func radicalVerticalGap() -> CGFloat {
      if style == .display {
        return styleFont.metrics.radicalDisplayStyleVerticalGap
      } else {
        return styleFont.metrics.radicalVerticalGap
      }
    }

    func getRadicalGlyphWithHeight(_ radicalHeight: CGFloat) -> DisplayShiftedNode? {
      var glyphAscent = CGFloat(0)
      var glyphDescent = CGFloat(0)
      var glyphWidth = CGFloat(0)

      let radicalGlyph = self.findGlyphForCharacterAtIndex(
        "\u{221A}".startIndex, inString: "\u{221A}")
      let glyph = self.findGlyph(
        radicalGlyph, withHeight: radicalHeight, glyphAscent: &glyphAscent,
        glyphDescent: &glyphDescent, glyphWidth: &glyphWidth)

      var glyphDisplay: DisplayShiftedNode?
      if glyphAscent + glyphDescent < radicalHeight {
        // the glyphs is not as large as required. A glyph needs to be constructed using the extenders.
        glyphDisplay = self.constructGlyph(radicalGlyph, withHeight: radicalHeight)
      }

      if glyphDisplay == nil {
        // No constructed display so use the glyph we got.
        glyphDisplay = DisplayGlyph(
          glyph: glyph, font: styleFont.font, range: NSMakeRange(NSNotFound, 0))
        glyphDisplay!.ascent = glyphAscent
        glyphDisplay!.descent = glyphDescent
        glyphDisplay!.width = glyphWidth
      }
      return glyphDisplay
    }

    func makeRadical(_ radicand: AtomList?, range: NSRange) -> DisplayRadical? {
      let innerDisplay = Typesetter.createLineForMathList(
        radicand, font: font, style: style, cramped: true)!
      var clearance = self.radicalVerticalGap()
      let radicalRuleThickness = styleFont.metrics.radicalRuleThickness
      let radicalHeight =
        innerDisplay.ascent + innerDisplay.descent + clearance + radicalRuleThickness

      let glyph = self.getRadicalGlyphWithHeight(radicalHeight)!

      // Note this is a departure from Latex. Latex assumes that glyphAscent == thickness.
      // Open type math makes no such assumption, and ascent and descent are independent of the thickness.
      // Latex computes delta as descent - (h(inner) + d(inner) + clearance)
      // but since we may not have ascent == thickness, we modify the delta calculation slightly.
      // If the font designer followes Latex conventions, it will be identical.
      let delta =
        (glyph.descent + glyph.ascent)
        - (innerDisplay.ascent + innerDisplay.descent + clearance + radicalRuleThickness)
      if delta > 0 {
        clearance += delta / 2  // increase the clearance to center the radicand inside the sign.
      }

      // we need to shift the radical glyph up, to coincide with the baseline of inner.
      // The new ascent of the radical glyph should be thickness + adjusted clearance + h(inner)
      let radicalAscent = radicalRuleThickness + clearance + innerDisplay.ascent
      let shiftUp = radicalAscent - glyph.ascent  // Note: if the font designer followed latex conventions, this is the same as glyphAscent == thickness.
      glyph.shiftDown = -shiftUp

      let radical = DisplayRadical(
        radicand: innerDisplay, glyph: glyph, position: currentPosition, range: range)
      radical.ascent = radicalAscent + styleFont.metrics.radicalExtraAscender
      radical.topKern = styleFont.metrics.radicalExtraAscender
      radical.lineThickness = radicalRuleThickness
      // Note: Until we have radical construction from parts, it is possible that glyphAscent+glyphDescent is less
      // than the requested height of the glyph (i.e. radicalHeight), so in the case the innerDisplay has a larger
      // descent we use the innerDisplay's descent.
      radical.descent = max(glyph.ascent + glyph.descent - radicalAscent, innerDisplay.descent)
      radical.width = glyph.width + innerDisplay.width
      return radical
    }

    // MARK: - Glyphs

    func findGlyph(
      _ glyph: CGGlyph, withHeight height: CGFloat, glyphAscent: inout CGFloat,
      glyphDescent: inout CGFloat, glyphWidth: inout CGFloat
    ) -> CGGlyph {
      let variants = styleFont.metrics.verticalVariants(forGlyph: glyph)
      let numVariants = variants.count
      var glyphs = [CGGlyph]()  // numVariants)
      glyphs.reserveCapacity(numVariants)
      for i in 0..<numVariants {
        glyphs.append(variants[i])
      }

      var bboxes = [CGRect](repeating: CGRect.zero, count: numVariants)
      var advances = [CGSize](repeating: CGSize.zero, count: numVariants)

      // Get the bounds for these glyphs
      CTFontGetBoundingRectsForGlyphs(styleFont.ctFont, .horizontal, glyphs, &bboxes, numVariants)
      CTFontGetAdvancesForGlyphs(styleFont.ctFont, .horizontal, glyphs, &advances, numVariants)
      var ascent = CGFloat(0)
      var descent = CGFloat(0)
      var width = CGFloat(0)
      for i in 0..<numVariants {
        let bounds = bboxes[i]
        width = advances[i].width
        getBboxDetails(bounds, ascent: &ascent, descent: &descent)

        if ascent + descent >= height {
          glyphAscent = ascent
          glyphDescent = descent
          glyphWidth = width
          return glyphs[i]
        }
      }
      glyphAscent = ascent
      glyphDescent = descent
      glyphWidth = width
      return glyphs[numVariants - 1]
    }

    func constructGlyph(_ glyph: CGGlyph, withHeight glyphHeight: CGFloat) -> DisplayGlyphRun? {
      let parts = styleFont.metrics.verticalAssembly(forGlyph: glyph)
      if parts.count == 0 {
        return nil
      }
      var glyphs = [UInt16]()
      var offsets = [CGFloat]()
      var height: CGFloat = 0
      self.constructGlyphWithParts(
        parts, glyphHeight: glyphHeight, glyphs: &glyphs, offsets: &offsets, height: &height)
      var first = glyphs[0]
      let width = CTFontGetAdvancesForGlyphs(styleFont.ctFont, .horizontal, &first, nil, 1)
      let display = DisplayGlyphRun(glyphs: glyphs, offsets: offsets, font: styleFont.font)
      display.width = width
      display.ascent = height
      display.descent = 0  // it's upto the rendering to adjust the display up or down.
      return display
    }

    func constructGlyphWithParts(
      _ parts: [FontMetrics.GlyphPart], glyphHeight: CGFloat, glyphs: inout [UInt16],
      offsets: inout [CGFloat], height: inout CGFloat
    ) {
      // Loop forever until the glyph height is valid
      for numExtenders in 0..<Int.max {
        var glyphsRv = [UInt16]()
        var offsetsRv = [CGFloat]()

        var prev: FontMetrics.GlyphPart? = nil
        let minDistance = styleFont.metrics.minConnectorOverlap
        var minOffset = CGFloat(0)
        var maxDelta = CGFloat.greatestFiniteMagnitude  // the maximum amount we can increase the offsets by

        for part in parts {
          var repeats = 1
          if part.isExtender {
            repeats = numExtenders
          }
          // add the extender num extender times
          for _ in 0..<repeats {
            glyphsRv.append(part.glyph)
            if prev != nil {
              let maxOverlap = min(prev!.endConnectorLength, part.startConnectorLength)
              // the minimum amount we can add to the offset
              let minOffsetDelta = prev!.fullAdvance - maxOverlap
              // The maximum amount we can add to the offset.
              let maxOffsetDelta = prev!.fullAdvance - minDistance
              // we can increase the offsets by at most max - min.
              maxDelta = min(maxDelta, maxOffsetDelta - minOffsetDelta)
              minOffset += minOffsetDelta
            }
            offsetsRv.append(minOffset)
            prev = part
          }
        }

        assert(glyphsRv.count == offsetsRv.count, "Offsets should match the glyphs")
        if prev == nil {
          continue  // maybe only extenders
        }
        let minHeight = minOffset + prev!.fullAdvance
        let maxHeight = minHeight + maxDelta * CGFloat(glyphsRv.count - 1)
        if minHeight >= glyphHeight {
          // we are done
          glyphs = glyphsRv
          offsets = offsetsRv
          height = minHeight
          return
        } else if glyphHeight <= maxHeight {
          // spread the delta equally between all the connectors
          let delta = glyphHeight - minHeight
          let deltaIncrease = delta / CGFloat(glyphsRv.count - 1)
          var lastOffset = CGFloat(0)
          for i in 0..<offsetsRv.count {
            let offset = offsetsRv[i] + CGFloat(i) * deltaIncrease
            offsetsRv[i] = offset
            lastOffset = offset
          }
          // we are done
          glyphs = glyphsRv
          offsets = offsetsRv
          height = lastOffset + prev!.fullAdvance
          return
        }
      }
    }

    func findGlyphForCharacterAtIndex(_ index: String.Index, inString str: String) -> CGGlyph {
      // Get the character at index taking into account UTF-32 characters
      var chars = Array(str[index].utf16)

      // Get the glyph from the font
      var glyph = [CGGlyph](repeating: CGGlyph.zero, count: chars.count)
      let found = CTFontGetGlyphsForCharacters(styleFont.ctFont, &chars, &glyph, chars.count)
      if !found {
        // the font did not contain a glyph for our character, so we just return 0 (notdef)
        return 0
      }
      return glyph[0]
    }

    // MARK: - Large Operators

    // Graphite patch: as in TeX and MathJax, an operator's limits stack in display style, and in
    // every style after `\limits`. Upstream stacked them in text style too, and never in a script.
    func stacksLimits(of op: LargeOperator) -> Bool {
      op.limits && (style == .display || op.stacksLimitsInEveryStyle)
    }

    func makeLargeOp(_ op: LargeOperator!) -> DisplayNode? {
      if let base = op.base {
        // Graphite patch: `\mathop{…}`, any list with an operator's limits.
        let display = Typesetter.createLineForMathList(base, font: font, style: style, cramped: cramped)
          ?? DisplayList(children: [], range: op.indexRange)
        display.position = currentPosition
        return self.addLimitsToDisplay(display, forOperator: op, delta: 0)
      }
      let limits = stacksLimits(of: op)
      var delta = CGFloat(0)
      if op.nucleus.count == 1 {
        var glyph = self.findGlyphForCharacterAtIndex(op.nucleus.startIndex, inString: op.nucleus)
        if style == .display && glyph != 0 {
          // Enlarge the character in display style.
          glyph = styleFont.metrics.largerGlyph(forGlyph: glyph)
        }
        // This is be the italic correction of the character.
        delta = styleFont.metrics.italicCorrection(forGlyph: glyph)

        // vertically center
        let bbox = CTFontGetBoundingRectsForGlyphs(styleFont.ctFont, .horizontal, &glyph, nil, 1)
        let width = CTFontGetAdvancesForGlyphs(styleFont.ctFont, .horizontal, &glyph, nil, 1)
        var ascent = CGFloat(0)
        var descent = CGFloat(0)
        getBboxDetails(bbox, ascent: &ascent, descent: &descent)
        let shiftDown = 0.5 * (ascent - descent) - styleFont.metrics.axisHeight
        let glyphDisplay = DisplayGlyph(glyph: glyph, font: styleFont.font, range: op.indexRange)
        glyphDisplay.ascent = ascent
        glyphDisplay.descent = descent
        glyphDisplay.width = width
        if (op.`subscript` != nil) && !limits {
          // Remove italic correction from the width of the glyph if
          // there is a subscript and limits is not set.
          glyphDisplay.width -= delta
        }
        glyphDisplay.shiftDown = shiftDown
        glyphDisplay.position = currentPosition
        return self.addLimitsToDisplay(glyphDisplay, forOperator: op, delta: delta)
      } else {
        // Create a regular node
        let line = NSMutableAttributedString(string: op.nucleus)
        // add the font
        line.addAttribute(
          kCTFontAttributeName as NSAttributedString.Key, value: styleFont.ctFont,
          range: NSMakeRange(0, line.length))
        line.addAttribute(
          NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String),
          value: true,
          range: NSMakeRange(0, line.length))
        let attributedString = line.copy() as! NSAttributedString
        let ctLine = CTLineCreateWithAttributedString(attributedString)
        let displayAtom = DisplayTextRun(
          attributedString: attributedString,
          font: styleFont.font,
          position: currentPosition,
          range: op.indexRange,
          atoms: [op]
        )
        let width = CTLineGetTypographicBounds(ctLine, nil, nil, nil)
        let bounds = CTLineGetBoundsWithOptions(ctLine, .useGlyphPathBounds)
        displayAtom.width = width
        displayAtom.ascent = max(0, bounds.maxY)
        displayAtom.descent = max(0, 0 - bounds.minY)
        return self.addLimitsToDisplay(displayAtom, forOperator: op, delta: 0)
      }
    }

    func addLimitsToDisplay(_ display: DisplayNode?, forOperator op: LargeOperator, delta: CGFloat)
      -> DisplayNode?
    {
      // If there is no subscript or superscript, just return the current display
      if op.`subscript` == nil && op.superscript == nil {
        currentPosition.x += display!.width
        return display
      }
      if stacksLimits(of: op) {
        // make limits
        var superscript: DisplayList? = nil
        var `subscript`: DisplayList? = nil
        if op.superscript != nil {
          superscript = Typesetter.createLineForMathList(
            op.superscript, font: font, style: self.scriptStyle(),
            cramped: self.superScriptCramped())
        }
        if op.`subscript` != nil {
          `subscript` = Typesetter.createLineForMathList(
            op.`subscript`, font: font, style: self.scriptStyle(), cramped: self.subscriptCramped())
        }
        assert(
          (superscript != nil) || (`subscript` != nil),
          "At least one of superscript or subscript should have been present.")
        let opsDisplay = DisplayLargeOperator(
          nucleus: display, upperLimit: superscript, lowerLimit: `subscript`, limitShift: delta / 2,
          extraPadding: 0)
        if superscript != nil {
          let upperLimitGap = max(
            styleFont.metrics.upperLimitGapMin,
            styleFont.metrics.upperLimitBaselineRiseMin - superscript!.descent)
          opsDisplay.upperLimitGap = upperLimitGap
        }
        if `subscript` != nil {
          let lowerLimitGap = max(
            styleFont.metrics.lowerLimitGapMin,
            styleFont.metrics.lowerLimitBaselineDropMin - `subscript`!.ascent)
          opsDisplay.lowerLimitGap = lowerLimitGap
        }
        opsDisplay.position = currentPosition
        opsDisplay.range = op.indexRange
        currentPosition.x += opsDisplay.width
        return opsDisplay
      } else {
        currentPosition.x += display!.width
        self.makeScripts(op, display: display, index: UInt(op.indexRange.location), delta: delta)
        return display
      }
    }

    // MARK: - Large delimiters

    // Delimiter shortfall from plain.tex
    static let kDelimiterFactor = CGFloat(901)
    static let kDelimiterShortfallPoints = CGFloat(5)
    /// Graphite patch 27: what the delimiters around a list on two lines take of its column.
    static let delimiterRoomInEm = CGFloat(1.5)

    /// - Parameter delimiterRoom: Graphite patch 28: what the delimiters of a broken pair take of the column, when that is known.
    func makeLeftRight(_ inner: Inner?, maxWidth: CGFloat = 0, delimiterRoom: CGFloat? = nil) -> DisplayNode? {
      assert(
        inner!.leftBoundary != nil || inner!.rightBoundary != nil,
        "Inner should have a boundary to call this function")

      // Graphite patch 27: a pair that fits a line of its own is not broken, and one that does not leaves room for its
      // delimiters: around two lines a parenthesis is three quarters of an em wide. Its list was given the whole column,
      // which the delimiters then ran past.
      let columnWidth = maxWidth
      var maxWidth = maxWidth
      var wholePair: DisplayNode?
      var untypesetPair: Inner?
      if maxWidth > 0 {
        if delimiterRoom == nil {
          wholePair = makeLeftRight(inner?.copy() as? Inner)
          if let wholePair, wholePair.width <= maxWidth { return wholePair }
          // Typesetting changes a list. Each pair inside a pair may double the work, so only a few are typeset again.
          if let inner, inner.pairDepth(upTo: 4) < 4 { untypesetPair = inner.copy() as? Inner }
        }
        maxWidth = max(maxWidth - (delimiterRoom ?? Self.delimiterRoomInEm * styleFont.font.size), maxWidth / 2)
      }

      // Graphite patch: a `\middle` delimiter is as tall as the pair, which needs the height of
      // the list without it; the list is measured in a copy, since typesetting changes it.
      let middleDelimiters = (inner!.innerList?.atoms ?? []).compactMap { atom in
        (atom as? DecoratedList).flatMap { decorated in
          if case .middleDelimiter = decorated.decoration { decorated } else { nil }
        }
      }
      if !middleDelimiters.isEmpty, let innerList = inner!.innerList {
        let measured = Typesetter.createLineForMathList(
          AtomList(innerList), font: font, style: style, cramped: cramped, spaced: true)
        let axisHeight = styleFont.metrics.axisHeight
        let delta = max((measured?.ascent ?? 0) - axisHeight, (measured?.descent ?? 0) + axisHeight)
        let height = max((delta / 500) * Typesetter.kDelimiterFactor, 2 * delta - Typesetter.kDelimiterShortfallPoints)
        for middle in middleDelimiters { middle.stretchedHeight = height }
      }

      let innerListDisplay = Typesetter.createLineForMathList(
        inner!.innerList, font: font, style: style, cramped: cramped, spaced: true,
        maxWidth: maxWidth)
      let axisHeight = styleFont.metrics.axisHeight
      // Graphite patch 27: a list on several lines stands around the axis, as an array does. All its lines but the first
      // hung below it, and the delimiters, as tall above the axis as below, were twice too tall and half empty.
      let riseToAxis = maxWidth > 0 ? (innerListDisplay!.descent - innerListDisplay!.ascent) / 2 + axisHeight : 0
      let listBaseline = riseToAxis > styleFont.font.size / 2 ? riseToAxis : 0
      // delta is the max distance from the axis
      let delta = max(innerListDisplay!.ascent + listBaseline - axisHeight, innerListDisplay!.descent - listBaseline + axisHeight)
      let d1 = (delta / 500) * Typesetter.kDelimiterFactor  // This represents atleast 90% of the formula
      let d2 = 2 * delta - Typesetter.kDelimiterShortfallPoints  // This represents a shortfall of 5pt
      // The size of the delimiter glyph should cover at least 90% of the formula or
      // be at most 5pt short.
      let glyphHeight = max(d1, d2)

      var innerElements = [DisplayNode]()
      var position = CGPoint.zero
      if inner!.leftBoundary != nil && !inner!.leftBoundary!.nucleus.isEmpty {
        let leftGlyph = self.findGlyphForBoundary(
          inner!.leftBoundary!.nucleus, withHeight: glyphHeight)
        leftGlyph!.position = position
        position.x += leftGlyph!.width
        innerElements.append(leftGlyph!)
      }

      innerListDisplay!.position = CGPoint(x: position.x, y: listBaseline)
      position.x += innerListDisplay!.width
      innerElements.append(innerListDisplay!)

      if inner!.rightBoundary != nil && !inner!.rightBoundary!.nucleus.isEmpty {
        let rightGlyph = self.findGlyphForBoundary(
          inner!.rightBoundary!.nucleus, withHeight: glyphHeight)
        rightGlyph!.position = position
        position.x += rightGlyph!.width
        innerElements.append(rightGlyph!)
      }
      var innerDisplay: DisplayNode = DisplayList(children: innerElements, range: inner!.indexRange)
      // Graphite patch 28: around three lines or more a parenthesis is wider than was left for it, and ran past the column.
      if let untypesetPair, innerDisplay.width > columnWidth,
        let narrowerDisplay = makeLeftRight(
          untypesetPair, maxWidth: columnWidth, delimiterRoom: innerDisplay.width - innerListDisplay!.width),
        narrowerDisplay.width < innerDisplay.width - 1
      {
        innerDisplay = narrowerDisplay
      }
      // Graphite patch 28: broken in the narrowest columns a short pair is wider than whole, as its delimiters grow.
      if let wholePair, innerDisplay.width >= wholePair.width { return wholePair }
      return innerDisplay
    }

    func findGlyphForBoundary(_ delimiter: String, withHeight glyphHeight: CGFloat) -> DisplayNode?
    {
      var glyphAscent = CGFloat(0)
      var glyphDescent = CGFloat(0)
      var glyphWidth = CGFloat(0)
      let leftGlyph = self.findGlyphForCharacterAtIndex(delimiter.startIndex, inString: delimiter)
      let glyph = self.findGlyph(
        leftGlyph, withHeight: glyphHeight, glyphAscent: &glyphAscent, glyphDescent: &glyphDescent,
        glyphWidth: &glyphWidth)

      // Graphite patch 31: the font has no moustaches, which are built of the hooks of its braces.
      var glyphDisplay: DisplayShiftedNode? = self.moustache(delimiter, withHeight: glyphHeight)
      if glyphDisplay == nil, glyphAscent + glyphDescent < glyphHeight {
        // we didn't find a pre-built glyph that is large enough
        glyphDisplay = self.constructGlyph(leftGlyph, withHeight: glyphHeight)
      }

      if glyphDisplay == nil {
        // Create a glyph display
        glyphDisplay = DisplayGlyph(
          glyph: glyph, font: styleFont.font, range: NSMakeRange(NSNotFound, 0))
        glyphDisplay!.ascent = glyphAscent
        glyphDisplay!.descent = glyphDescent
        glyphDisplay!.width = glyphWidth
      }
      // Center the glyph on the axis
      let shiftDown =
        0.5 * (glyphDisplay!.ascent - glyphDisplay!.descent) - styleFont.metrics.axisHeight
      glyphDisplay!.shiftDown = shiftDown
      return glyphDisplay
    }

    // MARK: - Underline/Overline

    func makeUnderline(_ under: Underline?) -> DisplayNode? {
      let innerListDisplay = Typesetter.createLineForMathList(
        under!.innerList, font: font, style: style, cramped: cramped)
      let underDisplay = DisplayLine(
        inner: innerListDisplay, position: currentPosition, range: under!.indexRange)
      // Move the line down by the vertical gap.
      underDisplay.lineShiftUp =
        -(innerListDisplay!.descent + styleFont.metrics.underbarVerticalGap)
      underDisplay.lineThickness = styleFont.metrics.underbarRuleThickness
      underDisplay.ascent = innerListDisplay!.ascent
      underDisplay.descent =
        innerListDisplay!.descent + styleFont.metrics.underbarVerticalGap
        + styleFont.metrics.underbarRuleThickness + styleFont.metrics.underbarExtraDescender
      underDisplay.width = innerListDisplay!.width
      return underDisplay
    }

    func makeOverline(_ over: Overline?) -> DisplayNode? {
      let innerListDisplay = Typesetter.createLineForMathList(
        over!.innerList, font: font, style: style, cramped: true)
      let overDisplay = DisplayLine(
        inner: innerListDisplay, position: currentPosition, range: over!.indexRange)
      overDisplay.lineShiftUp = innerListDisplay!.ascent + styleFont.metrics.overbarVerticalGap
      overDisplay.lineThickness = styleFont.metrics.underbarRuleThickness
      overDisplay.ascent =
        innerListDisplay!.ascent + styleFont.metrics.overbarVerticalGap
        + styleFont.metrics.overbarRuleThickness + styleFont.metrics.overbarExtraAscender
      overDisplay.descent = innerListDisplay!.descent
      overDisplay.width = innerListDisplay!.width
      return overDisplay
    }

    // MARK: - Horizontal braces

    /// Graphite patch: `\underbrace` and `\overbrace`. The brace is about as tall and as
    /// thick as Latin Modern's own brace glyphs (0.32 and 0.06 em), and stands 0.2 em
    /// from what it spans, as MathJax sets it. The label is placed as an operator's limit.
    func makeHorizontalBrace(_ brace: HorizontalBrace) -> DisplayNode {
      let em = styleFont.font.size
      let inner =
        Typesetter.createLineForMathList(
          brace.innerList, font: font, style: style, cramped: brace.isOver ? true : cramped)
        ?? DisplayList(children: [], range: brace.indexRange)
      let gap = 0.2 * em
      let braceDisplay = DisplayHorizontalBrace(
        width: inner.width, height: min(0.32 * em, max(inner.width, 0) / 2),
        thickness: 0.06 * em, isOver: brace.isOver, range: brace.indexRange)
      inner.position = .zero
      braceDisplay.position =
        brace.isOver
        ? CGPoint(x: 0, y: inner.ascent + gap)
        : CGPoint(x: 0, y: -(inner.descent + gap + braceDisplay.ascent))
      let nucleus = DisplayList(children: [inner, braceDisplay], range: brace.indexRange)

      let labelList = brace.isOver ? brace.superscript : brace.`subscript`
      guard let labelList else { return nucleus }
      let label = Typesetter.createLineForMathList(
        labelList, font: font, style: self.scriptStyle(),
        cramped: brace.isOver ? self.superScriptCramped() : self.subscriptCramped())
      let display = DisplayLargeOperator(
        nucleus: nucleus, upperLimit: brace.isOver ? label : nil,
        lowerLimit: brace.isOver ? nil : label, limitShift: 0, extraPadding: 0)
      if let label {
        if brace.isOver {
          display.upperLimitGap = max(
            styleFont.metrics.upperLimitGapMin,
            styleFont.metrics.upperLimitBaselineRiseMin - label.descent)
        } else {
          display.lowerLimitGap = max(
            styleFont.metrics.lowerLimitGapMin,
            styleFont.metrics.lowerLimitBaselineDropMin - label.ascent)
        }
      }
      display.range = brace.indexRange
      return display
    }

    // MARK: - Accents

    /// Graphite patch 27: the letter of a word that `accent` is, such as `é`, as one character; nil for the accents of math,
    /// which are drawn above their list. Upstream wrote any accent of a formula that breaks as text, which left out its
    /// scripts and drew the source of what it did not know (`\hat{\theta}`).
    private static func accentedTextLetter(_ accent: Accent) -> String? {
      guard accent.superscript == nil, accent.subscript == nil, let letters = accent.innerList?.atoms, letters.count == 1,
        type(of: letters[0]) == Atom.self, letters[0].fontStyle == .roman, letters[0].superscript == nil,
        letters[0].subscript == nil
      else { return nil }
      let letter = (letters[0].nucleus + accent.nucleus).precomposedStringWithCanonicalMapping
      return letter.unicodeScalars.count == 1 ? letter : nil
    }

    func isSingleCharAccentee(_ accent: Accent?) -> Bool {
      guard let accent = accent else { return false }
      if accent.innerList!.atoms.count != 1 {
        // Not a single char list.
        return false
      }
      let innerAtom = accent.innerList!.atoms[0]
      // Graphite patch 27: the letter under two accents is not the inner accent's sign.
      if type(of: innerAtom) != Atom.self || innerAtom.nucleus.count != 1 {
        // A complex atom, not a simple char.
        return false
      }
      if innerAtom.`subscript` != nil || innerAtom.superscript != nil {
        return false
      }
      return true
    }

    // The distance the accent must be moved from the beginning.
    func getSkew(_ accent: Accent?, accenteeWidth width: CGFloat, accentGlyph: CGGlyph) -> CGFloat {
      guard let accent = accent else { return 0 }
      if accent.nucleus.isEmpty {
        // No accent
        return 0
      }
      let accentAdjustment = styleFont.metrics.topAccentAdjustment(forGlyph: accentGlyph)
      var accenteeAdjustment = CGFloat(0)
      if !self.isSingleCharAccentee(accent) {
        // use the center of the accentee
        accenteeAdjustment = width / 2
      } else {
        let innerAtom = accent.innerList!.atoms[0]
        let accenteeGlyph = self.findGlyphForCharacterAtIndex(
          innerAtom.nucleus.index(innerAtom.nucleus.endIndex, offsetBy: -1),
          inString: innerAtom.nucleus)
        accenteeAdjustment = styleFont.metrics.topAccentAdjustment(forGlyph: accenteeGlyph)
      }
      // The adjustments need to aligned, so skew is just the difference.
      return (accenteeAdjustment - accentAdjustment)
    }

    // Find the largest horizontal variant if exists, with width less than max width.
    func findVariantGlyph(
      _ glyph: CGGlyph, withMaxWidth maxWidth: CGFloat, maxWidth glyphAscent: inout CGFloat,
      glyphDescent: inout CGFloat, glyphWidth: inout CGFloat
    ) -> CGGlyph {
      let variants = styleFont.metrics.horizontalVariants(forGlyph: glyph)
      let numVariants = variants.count
      assert(
        numVariants > 0, "A glyph is always it's own variant, so number of variants should be > 0")
      var glyphs = [CGGlyph]()
      glyphs.reserveCapacity(numVariants)
      for i in 0..<numVariants {
        glyphs.append(variants[i])
      }

      var curGlyph = glyphs[0]  // if no other glyph is found, we'll return the first one.
      var bboxes = [CGRect](repeating: CGRect.zero, count: numVariants)  // [numVariants)
      var advances = [CGSize](repeating: CGSize.zero, count: numVariants)
      // Get the bounds for these glyphs
      CTFontGetBoundingRectsForGlyphs(styleFont.ctFont, .horizontal, &glyphs, &bboxes, numVariants)
      CTFontGetAdvancesForGlyphs(styleFont.ctFont, .horizontal, &glyphs, &advances, numVariants)
      for i in 0..<numVariants {
        let bounds = bboxes[i]
        var ascent = CGFloat(0)
        var descent = CGFloat(0)
        let width = CGRectGetMaxX(bounds)
        getBboxDetails(bounds, ascent: &ascent, descent: &descent)

        if width > maxWidth {
          if i == 0 {
            // glyph dimensions are not yet set
            glyphWidth = advances[i].width
            glyphAscent = ascent
            glyphDescent = descent
          }
          return curGlyph
        } else {
          curGlyph = glyphs[i]
          glyphWidth = advances[i].width
          glyphAscent = ascent
          glyphDescent = descent
        }
      }
      // We exhausted all the variants and none was larger than the width, so we return the largest
      return curGlyph
    }

    func makeAccent(_ accent: Accent?) -> DisplayNode? {
      var accentee = Typesetter.createLineForMathList(
        accent!.innerList, font: font, style: style, cramped: true)
      if accent!.nucleus.isEmpty {
        // no accent!
        return accentee
      }
      let end = accent!.nucleus.index(before: accent!.nucleus.endIndex)
      var accentGlyph = self.findGlyphForCharacterAtIndex(end, inString: accent!.nucleus)
      let accenteeWidth = accentee!.width
      var glyphAscent = CGFloat(0)
      var glyphDescent = CGFloat(0)
      var glyphWidth = CGFloat(0)
      accentGlyph = self.findVariantGlyph(
        accentGlyph, withMaxWidth: accent!.isStretchy ? accenteeWidth : 0, maxWidth: &glyphAscent,
        glyphDescent: &glyphDescent, glyphWidth: &glyphWidth)
      let delta = min(accentee!.ascent, styleFont.metrics.accentBaseHeight)
      let skew = self.getSkew(accent, accenteeWidth: accenteeWidth, accentGlyph: accentGlyph)
      let height = accentee!.ascent - delta  // This is always positive since delta <= height.
      let accentPosition = CGPointMake(skew, height)
      let accentGlyphDisplay = DisplayGlyph(
        glyph: accentGlyph, font: styleFont.font, range: accent!.indexRange)
      accentGlyphDisplay.ascent = glyphAscent
      accentGlyphDisplay.descent = glyphDescent
      accentGlyphDisplay.width = glyphWidth
      accentGlyphDisplay.position = accentPosition

      if self.isSingleCharAccentee(accent)
        && (accent!.`subscript` != nil || accent!.superscript != nil)
      {
        // Attach the super/subscripts to the accentee instead of the accent.
        let innerAtom = accent!.innerList!.atoms[0]
        innerAtom.superscript = accent!.superscript
        innerAtom.`subscript` = accent!.`subscript`
        accent?.superscript = nil
        accent?.`subscript` = nil
        // Remake the accentee (now with sub/superscripts)
        // Note: Latex adjusts the heights in case the height of the char is different in non-cramped mode. However this shouldn't be the case since cramping
        // only affects fractions and superscripts. We skip adjusting the heights.
        accentee = Typesetter.createLineForMathList(
          accent!.innerList, font: font, style: style, cramped: cramped)
      }

      let display = DisplayAccent(
        accent: accentGlyphDisplay, accentee: accentee, range: accent!.indexRange)
      display.width = accentee!.width
      display.descent = accentee!.descent
      let ascent = accentee!.ascent - delta + glyphAscent
      display.ascent = max(accentee!.ascent, ascent)
      display.position = currentPosition

      return display
    }

    // MARK: - Table

    let kBaseLineSkipMultiplier = CGFloat(1.2)  // default base line stretch is 12 pt for 10pt font.
    let kLineSkipMultiplier = CGFloat(0.1)  // default is 1pt for 10pt font.
    let kLineSkipLimitMultiplier = CGFloat(0)
    let kJotMultiplier = CGFloat(0.3)  // A jot is 3pt for a 10pt font.

    func makeTable(_ table: Table?) -> DisplayNode? {
      let numColumns = table!.numberOfColumns
      if numColumns == 0 || table!.numberOfRows == 0 {
        // Empty table
        return DisplayList(children: [DisplayNode](), range: table!.indexRange)
      }

      var columnWidths = [CGFloat](repeating: 0, count: numColumns)
      let displays = self.typesetCells(table, columnWidths: &columnWidths)

      // Position all the columns in each row
      var rowDisplays = [DisplayNode]()
      for row in displays {
        let rowDisplay = self.makeRowWithColumns(row, forTable: table, columnWidths: columnWidths)
        rowDisplays.append(rowDisplay!)
      }

      // Position all the rows
      self.positionRows(rowDisplays, forTable: table)
      // Graphite patch: `\hline` and an array's `|`.
      let rules = self.makeTableRules(table!, rows: rowDisplays, columnWidths: columnWidths)
      let tableDisplay = DisplayList(children: rowDisplays + rules, range: table!.indexRange)
      tableDisplay.position = currentPosition
      return tableDisplay
    }

    // Typeset every cell in the table. As a side-effect calculate the max column width of each column.
    func typesetCells(_ table: Table?, columnWidths: inout [CGFloat]) -> [[DisplayNode]] {
      var displays = [[DisplayNode]]()
      for row in table!.cells {
        var colDisplays = [DisplayNode]()
        for i in 0..<row.count {
          let disp = Typesetter.createLineForMathList(row[i], font: font, style: style)
          columnWidths[i] = max(disp!.width, columnWidths[i])
          colDisplays.append(disp!)
        }
        displays.append(colDisplays)
      }
      return displays
    }

    func makeRowWithColumns(_ cols: [DisplayNode], forTable table: Table?, columnWidths: [CGFloat])
      -> DisplayList?
    {
      var columnStart = CGFloat(0)
      var rowRange = NSMakeRange(NSNotFound, 0)
      for i in 0..<cols.count {
        let col = cols[i]
        let colWidth = columnWidths[i]
        let alignment = table?.alignment(forColumn: i)
        var cellPos = columnStart
        switch alignment {
        case .right:
          cellPos += colWidth - col.width
        case .center:
          cellPos += (colWidth - col.width) / 2
        case .left, .none:
          // No changes if left aligned
          cellPos += 0  // no op
        }
        if rowRange.location != NSNotFound {
          rowRange = NSUnionRange(rowRange, col.range)
        } else {
          rowRange = col.range
        }

        col.position = CGPointMake(cellPos, 0)
        columnStart += colWidth + table!.interColumnSpacing * styleFont.metrics.mathUnit
      }
      // Create a display for the row
      let rowDisplay = DisplayList(children: cols, range: rowRange)
      return rowDisplay
    }

    func positionRows(_ rows: [DisplayNode], forTable table: Table?) {
      // Position the rows
      // We will first position the rows starting from 0 and then in the second pass center the whole table vertically.
      var currPos = CGFloat(0)
      let openup = table!.interRowAdditionalSpacing * kJotMultiplier * styleFont.font.size
      let baselineSkip = openup + kBaseLineSkipMultiplier * styleFont.font.size
      let lineSkip = openup + kLineSkipMultiplier * styleFont.font.size
      let lineSkipLimit = openup + kLineSkipLimitMultiplier * styleFont.font.size
      var prevRowDescent = CGFloat(0)
      var ascent = CGFloat(0)
      var first = true
      for (rowIndex, row) in rows.enumerated() {
        if first {
          row.position = CGPointZero
          ascent += row.ascent
          first = false
        } else {
          var skip = baselineSkip
          if skip - (prevRowDescent + row.ascent) < lineSkipLimit {
            // rows are too close to each other. Space them apart further
            skip = prevRowDescent + row.ascent + lineSkip
          }
          // We are going down so we decrease the y value.
          currPos -= skip
          // Graphite patch: the height `\\[2pt]` adds.
          currPos -= (table!.extraHeightsAboveRowsInEm[rowIndex] ?? 0) * styleFont.font.size
          row.position = CGPointMake(0, currPos)
        }
        prevRowDescent = row.descent
      }

      // Vertically center the whole structure around the axis
      // The descent of the structure is the position of the last row
      // plus the descent of the last row.
      let descent = -currPos + prevRowDescent
      let shiftDown = 0.5 * (ascent - descent) - styleFont.metrics.axisHeight

      for row in rows {
        row.position = CGPointMake(row.position.x, row.position.y - shiftDown)
      }
    }
  }
}
