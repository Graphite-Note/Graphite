/**
 * File: InPlaceNameField.swift
 * ----------------------------
 * Layer: UI
 * Description: A name edited where it is shown, in a row or on a board, in place of an alert with a text field: a
 *              bookmark's, a template's, a canvas group's or a connection's.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI

/// The name as a field, its text selected, as the file tree renames a row: Return keeps the name typed, Escape keeps the
/// old one, and a click elsewhere keeps the name typed when it can be used, as does closing the sheet or the panel the
/// field is in. A name that cannot be used says why under the field, and Return then does nothing.
struct InPlaceNameField: View {
    let initialText: String
    var prompt = "Name"
    /// Why `text` cannot be used, nil when it can.
    var problem: (String) -> String? = { _ in nil }
    /// The name typed, when Return, a click elsewhere or the field's going away keeps it. Another row may be being named by then.
    let rename: (String) -> Void
    /// Escape, or a click elsewhere with a name that cannot be used: the name stays as it was.
    let cancel: () -> Void
    /// The text as it is typed, for an owner that can end the naming itself.
    var textChanged: (String) -> Void = { _ in }
    @State private var text = ""
    @State private var textSelection: TextSelection?
    /// Set once `text` holds the name, before which there is nothing typed to keep.
    @State private var hasStarted = false
    @State private var hasEnded = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(prompt, text: $text, selection: $textSelection)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .autocorrectionDisabled()
                .onSubmit { end(keepsTypedName: true) }
                .onFieldKeyPress(.escape) {
                    end(keepsTypedName: false)
                    return .handled
                }
                .accessibilityLabel(prompt)
            if let reason = problem(text) {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        // Asked for once the field is in the window: focus asked for as it appeared was lost in a list's row.
        .task {
            text = initialText
            hasStarted = true
            await Task.yield()
            isFocused = true
            textSelection = TextSelection(range: text.startIndex..<text.endIndex)
        }
        .onChange(of: text) { textChanged(text) }
        // A sheet's Done, and a button of the Mac, do not take the keyboard from the field first.
        .onDisappear { if hasStarted { end(keepsTypedName: problem(text) == nil) } }
        .onChange(of: isFocused) { wasFocused, focused in
            if wasFocused, !focused { end(keepsTypedName: problem(text) == nil) }
            // UIKit puts the cursor at the end as the field takes the keyboard, after the selection above in a sheet's
            // list: the name is selected again once the field has it, so typing replaces it.
            if focused, !wasFocused, text == initialText {
                Task {
                    await Task.yield()
                    textSelection = TextSelection(range: text.startIndex..<text.endIndex)
                }
            }
        }
    }

    private func end(keepsTypedName: Bool) {
        guard !hasEnded else { return }
        if keepsTypedName {
            guard problem(text) == nil else { return }
            hasEnded = true
            if text == initialText { cancel() } else { rename(text) }
        } else {
            hasEnded = true
            cancel()
        }
    }
}
