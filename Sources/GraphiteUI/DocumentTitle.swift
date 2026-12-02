/**
 * File: DocumentTitle.swift
 * -------------------------
 * Layer: UI
 * Description: The document's name in the navigation bar: a plain title in a compact width, the editable title with
 *              its Rename menu elsewhere; on a phone a note's name shows once, without `.md`.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/12/2026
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

    func body(content: Content) -> some View {
        if isCompactWidth {
            content.navigationTitle(Self.compactTitle(title, openFile: openFile, noteNamedInItsText: noteNamedInItsText,
                                                      isPhone: SettingsDevice.current == .phone))
        } else {
            content.navigationTitle($title)
        }
    }

    /// The bar's title in a compact width. On a phone a note's name shows once: in the note, above its text, while
    /// Settings › Appearance › Show Inline Title is on, so the bar names nothing; in the bar otherwise, without `.md`,
    /// as the inline title, Notes and Obsidian name a note. A base (a `.base` file opened on its own) is named without its
    /// extension too. Other files, and an iPad window as narrow as a phone, keep the name as the file list writes it.
    static func compactTitle(_ title: String, openFile: VaultPath?, noteNamedInItsText: VaultPath?, isPhone: Bool) -> String {
        guard isPhone, !title.isEmpty, let openFile, [.markdown, .base].contains(DocumentKind(path: openFile)) else { return title }
        return noteNamedInItsText == openFile ? "" : openFile.stem
    }
}
