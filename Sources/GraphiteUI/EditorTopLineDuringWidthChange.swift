/**
 * File: EditorTopLineDuringWidthChange.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The row of text the iPad's and iPhone's note editor keeps at its top while its width changes (the sidebar
 *              opening, a split dragged, a rotation).
 *
 * Authors: Bahey Shalash
 * Version: 0.02
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit

/// The text at the top of the editor before its width began to change. A paragraph wraps into other rows at another width,
/// so the row is named by its first character, not by its distance from the paragraph's top.
struct EditorTopLineDuringWidthChange {
    /// The first character of the paragraph at the top, in the note.
    let paragraphLocation: Int
    /// The first character of the row at the top, in the paragraph.
    let rowLocationInParagraph: Int
    /// How far past the row's top the view is scrolled, as inside a rendered block, which is one tall row.
    let distanceIntoRow: CGFloat
    /// The text column's width before the change.
    private(set) var columnWidth: CGFloat
    /// The column took another width since: the row is put at the top until the width settles.
    var isHeld = false

    init(paragraphLocation: Int, distanceIntoParagraph: CGFloat, fragment: NSTextLayoutFragment, columnWidth: CGFloat) {
        self.paragraphLocation = paragraphLocation
        self.columnWidth = columnWidth
        let row = fragment.textLineFragments.last { row in row.typographicBounds.minY <= distanceIntoParagraph + 1 }
        rowLocationInParagraph = row?.characterRange.location ?? 0
        distanceIntoRow = max(0, distanceIntoParagraph - (row?.typographicBounds.minY ?? 0))
    }

    /// The same row as the next change of width begins, from a column of another width.
    func beforeChange(fromColumnWidth columnWidth: CGFloat) -> Self {
        var row = self
        row.columnWidth = columnWidth
        row.isHeld = false
        return row
    }

    /// How far below the paragraph's top the view starts, in the paragraph as it is wrapped now.
    func distanceIntoParagraph(in fragment: NSTextLayoutFragment) -> CGFloat {
        let row = fragment.textLineFragments.last { row in row.characterRange.location <= rowLocationInParagraph }
        guard let row else { return 0 }
        // A row's own height can shrink, as a picture's does in a narrower column.
        return row.typographicBounds.minY + min(distanceIntoRow, max(0, row.typographicBounds.height - 1))
    }
}
#endif
