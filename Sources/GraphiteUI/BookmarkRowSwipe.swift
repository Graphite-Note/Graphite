/**
 * File: BookmarkRowSwipe.swift
 * ----------------------------
 * Layer: UI
 * Description: A bookmark's row swiped away on the iPad and the iPhone, as a file's row is, and the identities the rows
 *              keep as bookmarks come and go.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// A bookmark as a row of a list: known by what it points to, so the row that is removed is the one that leaves the list.
struct IdentifiedBookmark: Identifiable {
    let id: String
    let bookmark: Bookmark

    /// Two identical bookmarks could share an identity: each later one is counted.
    static func rows(of bookmarks: [Bookmark]) -> [IdentifiedBookmark] {
        var seenCounts: [String: Int] = [:]
        return bookmarks.map { bookmark in
            let identifier = bookmark.id
            let count = seenCounts[identifier, default: 0]
            seenCounts[identifier] = count + 1
            return IdentifiedBookmark(id: "\(count)/\(identifier)", bookmark: bookmark)
        }
    }
}

/// Swiping a bookmark's row to the left removes it, and the Undo bar brings it back.
struct BookmarkRowSwipe: ViewModifier {
    let remove: () -> Void

    func body(content: Content) -> some View {
        content.swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if FileRowSwipePlan.isOffered(on: SettingsDevice.current) {
                // Not a destructive role: that makes the list remove the row itself at once, before the bookmark is gone.
                Button("Remove Bookmark", systemImage: "bookmark.slash", action: remove)
                .tint(.red)
            }
        }
    }
}
