/**
 * File: NativeMarkdownEditorTitleAccessories.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: The editor's side of the phone's Add Property under a new note's title, and of the cover and icon
 *              above the title: both are hosted while the pane offers them (SwiftUI updates the editor right after making
 *              it), and taken away when it does not.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/12/2026
 */

#if os(macOS)
extension NativeMarkdownEditor {
    /// The Mac has no Add Property under the title: its editor stays as it is.
    func offeringNoteAdditions(_ additions: NoteAdditionActions?) -> NativeMarkdownEditor { self }
}
#endif

#if canImport(UIKit)
import UIKit

extension NativeMarkdownEditor {
    /// The editor showing the phone's Add Property under a new note's title, and the cover and the icon above it.
    func offeringNoteAdditions(_ additions: NoteAdditionActions?) -> NativeMarkdownEditor {
        var editor = self
        editor.noteAdditions = additions
        return editor
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Hosts Add Property under the title with the pane's current actions, or removes it when there are none.
    /// Also hosts the cover and the icon above the title (`NotePageHeader`), which draws them in Live Preview.
    func updateTitleAddRow(of textView: MarkdownTextView, additions: NoteAdditionActions?) {
        guard let additions else {
            textView.titleAccessory = nil
            textView.pageHeader = nil
            return
        }
        if let host = textView.titleAccessory as? NoteTitleAddPropertyHost {
            host.update(session: session, actions: additions, textView: textView)
        } else {
            textView.titleAccessory = NoteTitleAddPropertyHost.make(session: session, actions: additions, textView: textView)
        }
        if let header = textView.pageHeader as? NotePageHeaderHost {
            header.update(session: session, actions: additions, textView: textView)
        } else {
            textView.pageHeader = NotePageHeaderHost.make(session: session, actions: additions, textView: textView)
        }
    }
}
#endif
