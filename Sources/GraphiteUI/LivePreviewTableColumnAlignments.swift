/**
 * File: LivePreviewTableColumnAlignments.swift
 * --------------------------------------------
 * Layer: UI
 * Description: The column alignment a Live Preview table's edited cell keeps, so its text stays where the cell draws it
 *              while it is typed in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

import GraphiteCore

extension LivePreviewTableEditor {
    /// The alignment of the edited cell's column, which its field keeps: the text stays where the cell draws it.
    var editingCellAlignment: MarkdownTable.ColumnAlignment {
        guard let cell = editingCell, cell.column < columnAlignments.count else { return .none }
        return columnAlignments[cell.column]
    }

    /// The table's column alignments as the field follows them, changed after the view's update, which this runs in, so
    /// an Align command shows in the edited cell at once.
    func followColumnAlignments() {
        let alignments = table?.alignments ?? []
        guard alignments != columnAlignments else { return }
        Task { @MainActor [weak self] in
            guard let self, self.columnAlignments != alignments, (self.table?.alignments ?? []) == alignments else { return }
            self.columnAlignments = alignments
        }
    }
}
