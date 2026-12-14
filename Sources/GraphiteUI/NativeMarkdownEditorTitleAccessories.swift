/**
 * File: NativeMarkdownEditorTitleAccessories.swift
 * ------------------------------------------------
 * Layer: UI
 * Description: The editor's side of the phone's Add Property under a new note's title, and of the cover and icon
 *              above the title on every device: both are hosted while the pane offers them (SwiftUI updates the
 *              editor right after making it), and taken away when it does not; and of the phone's editable inline title,
 *              which renames the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 14/12/2026
 */

import GraphiteCore

#if os(macOS)
extension NativeMarkdownEditor {
    /// The editor showing the cover and the icon above the title, as the iPad's does. The Mac has no Add Property under
    /// the title.
    func offeringNoteAdditions(_ additions: NoteAdditionActions?) -> NativeMarkdownEditor {
        var editor = self
        editor.noteAdditions = additions
        return editor
    }

    /// The Mac keeps its inline title a label; notes are renamed from the file list and the title bar.
    func renamingInTitle(_ renaming: InlineTitleRenaming?) -> NativeMarkdownEditor { self }
}

extension NativeMarkdownEditor.Coordinator {
    /// Hosts the cover and the icon above the title (`NotePageHeader`), which draws them in Live Preview, with the pane's
    /// current actions; removes them when there are none.
    func updatePageHeader(of textView: MarkdownMacTextView, additions: NoteAdditionActions?) {
        guard let additions else {
            textView.pageLookHeader = nil
            return
        }
        if let header = textView.pageLookHeader as? NotePageHeaderMacHost {
            header.update(session: session, actions: additions, textView: textView)
        } else {
            textView.pageLookHeader = NotePageHeaderMacHost.make(session: session, actions: additions, textView: textView)
        }
    }
}
#endif

#if canImport(UIKit)
import UIKit

extension NativeMarkdownEditor {
    /// The editor showing the cover and the icon above the title (the phone and the iPad), and the phone's Add Property
    /// under a new note's title.
    func offeringNoteAdditions(_ additions: NoteAdditionActions?) -> NativeMarkdownEditor {
        var editor = self
        editor.noteAdditions = additions
        return editor
    }

    /// The editor whose inline title renames the note (the phone's Live Preview and Source mode); nil keeps a label.
    func renamingInTitle(_ renaming: InlineTitleRenaming?) -> NativeMarkdownEditor {
        var editor = self
        editor.inlineTitleRenaming = renaming
        return editor
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Hosts the cover and the icon above the title (`NotePageHeader`), which draws them in Live Preview, and on the phone
    /// Add Property under the title, with the pane's current actions; removes them when there are none.
    func updateTitleAddRow(of textView: MarkdownTextView, additions: NoteAdditionActions?) {
        guard let additions else {
            textView.titleAccessory = nil
            textView.pageHeader = nil
            return
        }
        if !NoteAdditionActions.offersPhonePropertyEditing(on: SettingsDevice.current) {
            // The iPad: its Properties panel offers Add Property itself.
            textView.titleAccessory = nil
        } else if let host = textView.titleAccessory as? NoteTitleAddPropertyHost {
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

extension NativeMarkdownEditor.Coordinator {
    /// Makes the inline title editable while `renaming` is set, with Return taking the cursor to the note's text, lets a
    /// touch on the text close the open property row, and names a new note once its title can take the keyboard.
    func updateInlineTitleEditing(of textView: MarkdownTextView, renaming: InlineTitleRenaming?) {
        textView.inlineTitleRenaming = renaming
        textView.moveToTextFromTitle = { [weak self, weak textView] in
            guard let self, let textView else { return }
            moveCursorToTextStart(in: textView)
        }
        textView.didTouchText = { [weak self] in self?.session.propertyEntry.calmRows() }
        startNamingIfRequested(in: textView)
    }

    /// New Note on the phone: the cursor goes into the title with "Untitled" selected, so typing replaces it.
    func startNamingIfRequested(in textView: MarkdownTextView) {
        guard session.namesTitleWhenShown, textView.window != nil, textView.inlineTitleRenaming != nil else { return }
        // After the update: becoming first responder during one would re-enter SwiftUI.
        DispatchQueue.main.async { [weak self, weak textView] in
            guard let self, let textView, textView.window != nil, self.session.namesTitleWhenShown else { return }
            if textView.beginNamingInTitle() { self.session.namesTitleWhenShown = false }
        }
    }

    /// The start of the note's text: after its frontmatter, which Live Preview shows as the Properties panel.
    private func moveCursorToTextStart(in textView: MarkdownTextView) {
        let start = FrontmatterLocator.length(in: textView.text as NSString)
        textView.beginEditing()
        textView.selectedRange = NSRange(location: start, length: 0)
    }
}
#endif
