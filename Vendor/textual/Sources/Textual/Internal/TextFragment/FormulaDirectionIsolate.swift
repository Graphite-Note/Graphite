/**
 * File: FormulaDirectionIsolate.swift
 * -----------------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 63: keeps the pieces of a formula in their order, from left to right, in text
 *              that runs from right to left.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI

/// A formula drawn in pieces (`InlineMathLineBreaks`) is several placeholders side by side, which have no
/// direction of their own. In Arabic or Hebrew they were laid out from right to left with the words around
/// them, so `$x^2 + 1$` read "1 x² +". Unicode's isolates around the pieces keep them from left to right,
/// also where the formula goes on in the next line.
enum FormulaDirectionIsolate {
  static let leftToRightStart = "\u{2066}"
  static let end = "\u{2069}"
}

extension AttributedStringProtocol {
  /// Whether a formula in pieces stands in text that has letters written from right to left, or in a block that runs
  /// so. Other text needs no isolates, and gets none.
  func needsFormulaIsolates(in layoutDirection: LayoutDirection) -> Bool {
    runs.contains { run in run.textual.attachment?.continuesFormula == true }
      && (layoutDirection == .rightToLeft || unicodeScalars.contains(where: \.isWrittenFromRightToLeft))
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION
  extension NSMutableAttributedString {
    /// Takes the isolates beside formulas out of a selection's text, which a copy then has as the note does.
    func removeFormulaDirectionIsolates() {
      let isolates = CharacterSet(charactersIn: FormulaDirectionIsolate.leftToRightStart + FormulaDirectionIsolate.end)
      var searchEnd = length
      while true {
        let isolate = (string as NSString).rangeOfCharacter(from: isolates, options: .backwards, range: NSRange(location: 0, length: searchEnd))
        guard isolate.location != NSNotFound else { return }
        searchEnd = isolate.location
        if isFormula(at: isolate.location - 1) || isFormula(at: isolate.location + 1) { deleteCharacters(in: isolate) }
      }
    }

    private func isFormula(at location: Int) -> Bool {
      guard location >= 0, location < length else { return false }
      return (attribute(.textual.attachment, at: location, effectiveRange: nil) as? AnyAttachment)?.isMathematics == true
    }
  }
#endif
