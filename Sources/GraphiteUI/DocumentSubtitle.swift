/**
 * File: DocumentSubtitle.swift
 * ----------------------------
 * Layer: UI
 * Description: The line under the window's title, a note's word count or a PDF's page, given by the document in focus.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import SwiftUI

/// What the documents beside each other give for the line under the title: the one in focus a text, the others none.
private struct DocumentSubtitleKey: PreferenceKey {
    static let defaultValue = ""

    static func reduce(value: inout String, nextValue: () -> String) {
        if value.isEmpty { value = nextValue() }
    }
}

extension View {
    /// Shows `subtitle` under the window's title; an empty one leaves the line to the document beside this one. With a
    /// `navigationSubtitle` in each document, the empty one of a document out of focus took the place of the other's, and
    /// a window with two notes side by side showed no word count.
    func documentSubtitle(_ subtitle: String) -> some View {
        preference(key: DocumentSubtitleKey.self, value: subtitle)
    }
}

/// Writes the documents' subtitle under the window's title. It keeps the text itself, so a new count or page does not
/// build the window's view again.
struct WindowSubtitle: ViewModifier {
    @State private var subtitle = ""

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(DocumentSubtitleKey.self) { newSubtitle in subtitle = newSubtitle }
            .navigationSubtitle(Text(subtitle))
            #if os(macOS)
            .background { WindowsMenuTitle(subtitle: subtitle) }
            #endif
    }
}
