/**
 * File: HeldTextPosition.swift
 * ----------------------------
 * Layer: Vendor (Textual)
 * Description: Graphite patch 67: a place in a text that stays the same place while the text is laid out anew.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // A `TextPosition` names a line, a run and a slice of a text's layout, so it is only good for the layout it was
  // told by. A cell of a big table loses its lines and runs when it is scrolled out of sight (`UndrawnTableText`), while
  // a drag, a selection made with the keys and UIKit go on with positions they were given before: such a position
  // named a line that was no longer there, which ended the app.
  //
  // Whoever keeps a position holds it by its character instead, and asks for the position it has now.

  /// A position in one of a view's texts, with the character of the text it is at.
  struct HeldTextPosition: Hashable {
    fileprivate let position: TextPosition
    fileprivate let localCharacterIndex: Int

    /// Whether the two are at the same character of the same text, whatever the layout they were told by.
    func isSamePlace(as other: HeldTextPosition) -> Bool {
      position.indexPath.layout == other.position.indexPath.layout && localCharacterIndex == other.localCharacterIndex
    }
  }

  extension TextLayoutCollection {
    func hold(_ position: TextPosition) -> HeldTextPosition {
      HeldTextPosition(position: position, localCharacterIndex: hasRunSlice(at: position.indexPath) ? localCharacterIndex(at: position) : 0)
    }

    /// Where the held place is in these layouts; nil when its text is gone.
    func position(of held: HeldTextPosition) -> TextPosition? {
      let indexPath = held.position.indexPath
      guard layouts.indices.contains(indexPath.layout) else { return nil }
      if hasRunSlice(at: indexPath), localCharacterIndex(at: held.position) == held.localCharacterIndex { return held.position }
      return position(at: indexPath.layout, localCharacterIndex: held.localCharacterIndex)
    }

    private func hasRunSlice(at indexPath: IndexPath) -> Bool {
      guard layouts.indices.contains(indexPath.layout) else { return false }
      let lines = layouts[indexPath.layout].lines
      guard lines.indices.contains(indexPath.line) else { return false }
      let runs = lines[indexPath.line].runs
      return runs.indices.contains(indexPath.run) && runs[indexPath.run].slices.indices.contains(indexPath.runSlice)
    }
  }
#endif
