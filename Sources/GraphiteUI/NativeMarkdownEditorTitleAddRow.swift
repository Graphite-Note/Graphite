/**
 * File: NativeMarkdownEditorTitleAddRow.swift
 * -------------------------------------------
 * Layer: UI
 * Description: The editor's side of the phone's Add Emoji, Add Cover and Add Details row: the row is hosted under the
 *              note's title while the pane offers it (SwiftUI updates the editor right after making it), and taken away
 *              when it does not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(macOS)
extension NativeMarkdownEditor {
    /// The Mac has no row of additions under the title: its editor stays as it is.
    func offeringNoteAdditions(_ additions: NoteAdditionActions?) -> NativeMarkdownEditor { self }
}
#endif

#if canImport(UIKit)
import UIKit

extension NativeMarkdownEditor {
    /// The editor showing the phone's row of additions under the note's title.
    func offeringNoteAdditions(_ additions: NoteAdditionActions?) -> NativeMarkdownEditor {
        var editor = self
        editor.noteAdditions = additions
        return editor
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Hosts the row under the title with the pane's current actions, or removes it when there are none.
    func updateTitleAddRow(of textView: MarkdownTextView, additions: NoteAdditionActions?) {
        guard let additions else {
            textView.titleAccessory = nil
            return
        }
        if let host = textView.titleAccessory as? NoteTitleAddRowHost {
            host.update(session: session, actions: additions, textView: textView)
        } else {
            textView.titleAccessory = NoteTitleAddRowHost.make(session: session, actions: additions, textView: textView)
        }
    }
}
#endif
