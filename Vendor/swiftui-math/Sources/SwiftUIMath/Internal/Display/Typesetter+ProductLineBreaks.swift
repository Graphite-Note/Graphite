/**
 * File: Typesetter+ProductLineBreaks.swift
 * ----------------------------------------
 * Layer: Vendor (SwiftUIMath)
 * Description: Graphite patch: a formula drawn on several lines keeps a product on one of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation

extension Math.Typesetter {
  /// How wide a space has to be to end a product, in mu: a `\quad`.
  private static let spaceBetweenProducts: CGFloat = 18
  /// The operators that go on with a product: `⋅`, `×`, `∗`, `*` and `÷`.
  private static let multiplications: Set<String> = ["\u{22C5}", "\u{00D7}", "\u{2217}", "*", "\u{00F7}"]

  /// Graphite patch 28: begins a new line before the product that starts at `index` when it does not fit what is left of
  /// the current line, but fits a line of its own. True when it did.
  ///
  /// The line was filled up to its last atom first, so `… + a_3 / x^3` broken before `x^3` had a product on two lines
  /// although the line could have ended after the `+`.
  func beginLineForProduct(at index: Int, of atoms: [Math.Atom], after previousAtom: Math.Atom?) -> Bool {
    guard maxWidth > 0, index > 0, currentLineHoldsAnything, Self.mayEndLine(atoms[index - 1]),
      let product = measuredProduct(at: index, of: atoms),
      // Letters after a `⋅` stay on the line for now: `breakCurrentLine` can still end it before the `+` in front of both.
      !product.isPlainText || !Self.multiplications.contains(atoms[index - 1].nucleus)
    else { return false }
    let space = previousAtom.map { previousAtom in getInterElementSpace(previousAtom.type, right: atoms[index].type) } ?? 0
    guard currentPosition.x + getCurrentLineWidth() + space + product.width > maxWidth else { return false }
    performLineBreak()
    return true
  }

  /// Whether a line may end after `atom`: after an operator, a relation or a comma, and after a wide space.
  private static func mayEndLine(_ atom: Math.Atom) -> Bool {
    switch atom.type {
    case .binaryOperator, .relation, .punctuation: true
    case .space: ((atom as? Math.Space)?.amount ?? 0) >= spaceBetweenProducts
    default: false
    }
  }

  /// The width of the atoms from `index` up to the next place a line may end, and whether they are letters without
  /// scripts. Nil when that is one character or one fraction, which is never cut, when it is wider than a line, and when it
  /// holds words, a color or a change of style.
  private func measuredProduct(at index: Int, of atoms: [Math.Atom]) -> (width: CGFloat, isPlainText: Bool)? {
    var width: CGFloat = 0
    var isPlainText = true
    var characterCount = 0
    var previousAtom: Math.Atom?
    product: for atom in atoms[index...] {
      switch atom.type {
      case .binaryOperator, .relation, .punctuation:
        break product
      case .space:
        if Self.mayEndLine(atom) { break product }
        width += ((atom as? Math.Space)?.amount ?? 0) * styleFont.metrics.mathUnit
        continue
      case .ordinary where !(atom is Math.DecoratedList), .placeholder, .open, .close:
        guard !atom.nucleus.contains(" ") else { return nil }
        width += calculateAtomWidth(atom, prevNode: previousAtom)
        if atom.superscript != nil || atom.`subscript` != nil { isPlainText = false }
      case .ordinary, .fraction, .radical, .accent, .underline, .overline, .horizontalBrace, .largeOperator, .inner:
        // Typesetting changes an atom, so a copy is measured.
        guard
          let display = Self.createLineForMathList(
            Math.AtomList(atom: atom.copy()), font: font, style: style, cramped: cramped)
        else { return nil }
        width += display.width
        isPlainText = false
        if let previousAtom { width += getInterElementSpace(previousAtom.type, right: atom.type) }
      case .number, .variable, .unaryOperator, .boundary, .style, .color, .textColor, .colorBox, .table:
        return nil
      }
      guard width <= maxWidth else { return nil }
      characterCount += max(1, atom.nucleus.count)
      previousAtom = atom
    }
    return characterCount > 1 ? (width, isPlainText) : nil
  }
}
