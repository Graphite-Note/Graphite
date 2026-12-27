/**
 * File: NoteTextFollower.swift
 * ----------------------------
 * Layer: UI
 * Description: A view of nothing that follows a note's text for the panel in front of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import SwiftUI

/// Runs `textChanged` for each new text of the note, in a task the next one cancels. A panel puts it behind itself
/// instead of reading the text: a view that reads it is made and laid out again at every letter typed.
struct NoteTextFollower: View {
    let session: MarkdownSession
    /// Whether the panel is shown; one out of sight reads nothing until it is again.
    let isFollowing: Bool
    let textChanged: @MainActor () async -> Void

    var body: some View {
        Color.clear.task(id: isFollowing ? NoteTextSource(path: session.path, text: session.exactText) : nil) {
            if isFollowing { await textChanged() }
        }
    }
}
