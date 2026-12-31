/**
 * File: DocumentTitle.swift
 * -------------------------
 * Layer: UI
 * Description: The document's name in the navigation bar: a plain title in a compact width, the editable title with
 *              its Rename menu elsewhere; on a phone a note's name shows once, without `.md`.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The document's name in the navigation bar. A compact width shows it as a plain title,
/// which truncates to make room for the document's controls; the editable title, with its
/// Rename menu, kept its full width beside a long file name and sent Write, Undo and More
/// into an overflow menu. Rename is in the document's More menu there.
struct DocumentTitle: ViewModifier {
    @Binding var title: String
    let isCompactWidth: Bool
    /// The note open in the window when it shows its name above its text (Obsidian's inline title); nil otherwise.
    var noteNamedInItsText: VaultPath? = nil
    /// The open file, whose name the phone shows without `.md` when it is a note.
    var openFile: VaultPath? = nil
    /// Whether a row of tabs names the open files.
    var isNamedByTabs = false
    @Environment(\.sideBarsEdge) private var sideBarsEdge
    @Environment(\.noteTitleInBar) private var titleInBar

    func body(content: Content) -> some View {
        #if os(macOS)
        content.navigationTitle($title)
        #else
        // Behind the document, not around it: a branch around it made the whole document again when the width class
        // changed, so opening iPhone Duo while typing closed the keyboard and lost the cursor (#542).
        content.background { titleOfTheBar }
        #endif
    }

    #if !os(macOS)
    @ViewBuilder private var titleOfTheBar: some View {
        if isCompactWidth {
            Color.clear.navigationTitle(compactBarTitle)
        } else if sideBarsEdge != nil && (isNamedByTabs || noteNamedInItsText != nil && noteNamedInItsText == openFile) {
            // With the bars on the side the title would be a row of its own, over the tabs or the note that name the file.
            Color.clear.navigationTitle("")
        } else {
            Color.clear.navigationTitle($title)
        }
    }

    /// The bar names nothing while the note names itself, until that title has scrolled away; the system fades the name in.
    /// Not with the bars on the side: the name would be a new row over the note, which moves the text under the reader.
    private var compactBarTitle: String {
        if sideBarsEdge == nil, let titleInBar, let note = noteNamedInItsText, note == openFile, titleInBar.scrolledAwayNote == note { return note.stem }
        return Self.compactTitle(title, openFile: openFile, noteNamedInItsText: noteNamedInItsText, isPhone: SettingsDevice.current == .phone)
    }
    #endif

    /// The bar's title in a compact width. On a phone a note's name shows once: in the note, above its text, while
    /// Settings › Appearance › Show Inline Title is on, so the bar names nothing; in the bar otherwise, without `.md`,
    /// as the inline title, Notes and Obsidian name a note. A base (a `.base` file opened on its own) is named without its
    /// extension too. Other files, and an iPad window as narrow as a phone, keep the name as the file list writes it.
    static func compactTitle(_ title: String, openFile: VaultPath?, noteNamedInItsText: VaultPath?, isPhone: Bool) -> String {
        guard isPhone, !title.isEmpty, let openFile, [.markdown, .base].contains(DocumentKind(path: openFile)) else { return title }
        return noteNamedInItsText == openFile ? "" : openFile.stem
    }
}
