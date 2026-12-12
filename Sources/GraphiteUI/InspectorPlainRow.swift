/**
 * File: InspectorPlainRow.swift
 * -----------------------------
 * Layer: UI
 * Description: A row of the note's inspector that acts when chosen and reads as a plain row of text (the Outline's
 *              headings and the Tags panel's tags), and the Outline's Bookmark Heading item.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

import SwiftUI
import GraphiteCore

/// A button that fills its row, as Obsidian's and Xcode's outlines do: the default style drew each heading and tag as a
/// grey pill on the Mac. The pointer's hover highlights the whole row.
struct InspectorPlainRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label().frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHoverHighlight()
    }
}

extension NoteLinksInspector {
    /// Obsidian's "Bookmark heading" from the outline.
    @ViewBuilder func headingBookmarkButton(_ heading: OutlineHeading) -> some View {
        let subpath = "#" + heading.text
        if !workspace.preferences.isEnabled(.bookmarks) {
            EmptyView()
        } else if let bookmark = workspace.bookmarks.fileBookmark(for: session.path, subpath: subpath) {
            Button("Remove Bookmark", systemImage: "bookmark.slash") { Task { await workspace.removeBookmark(bookmark) } }
        } else {
            Button("Bookmark Heading", systemImage: "bookmark") {
                let bookmark = Bookmark.file(session.path, subpath: subpath)
                Task { await workspace.updateBookmarks { bookmarks in bookmarks.add(bookmark) } }
            }
        }
    }
}
