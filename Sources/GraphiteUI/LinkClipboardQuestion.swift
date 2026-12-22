/**
 * File: LinkClipboardQuestion.swift
 * ---------------------------------
 * Layer: UI
 * Description: The question before a link's `clipboard` puts what was copied into the new note the link makes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a link with `clipboard` waits for. Any web page or app can send such a link, and what was copied last may be a
/// password, which a synced or shared vault would carry on: the clipboard is read only after the person agrees.
struct LinkClipboardQuestion {
    /// The new note's place in the vault, without `.md`: a link may name a folder others see.
    let notePlace: String
    /// Puts the clipboard's text into the note.
    let putClipboardIntoNote: @MainActor () async -> Void
}

/// Asks a waiting `LinkClipboardQuestion` over the window whose vault the note goes into.
struct LinkClipboardQuestionPresentation: ViewModifier {
    @Binding var question: LinkClipboardQuestion?

    func body(content: Content) -> some View {
        content.alert("Put what you copied into “\(question?.notePlace ?? "")”?",
                      isPresented: Binding(get: { question != nil }, set: { isPresented in if !isPresented { question = nil } }),
                      presenting: question) { answered in
            Button("Put into Note") { Task { await answered.putClipboardIntoNote() } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("A link from another app or a web page asks for a new note with the text on the clipboard. Allow it only if you expected it.")
        }
    }
}

extension WorkspaceModel {
    /// The only place a link's `clipboard` is read, and only once the person agreed (`LinkClipboardQuestion`).
    func askForClipboard(for path: VaultPath, in store: VaultStore, put: @escaping @MainActor (WorkspaceModel, String) async -> Void) {
        // The question on screen stays the one that is answered: a second link must not change it under the pointer.
        guard linkClipboardQuestion == nil else { return }
        let notePlace = path.parent.rawValue.isEmpty ? path.stem : path.parent.rawValue + "/" + path.stem
        linkClipboardQuestion = LinkClipboardQuestion(notePlace: notePlace) { [weak self] in
            guard let self, store === self.store else { return } // Another vault is open: the question was about the one before.
            await put(self, readClipboardText() ?? "")
        }
    }

    /// A link comes from outside, and what was copied last may be anything: it goes only into a note the link makes, and
    /// only once the person agreed.
    func tellClipboardWasLeft(outOf path: VaultPath) {
        notice = "A link puts the clipboard only into a new note, and “\(path.stem)” was there already. Paste it there yourself."
        noticeComesWithSelection = selection
    }
}
