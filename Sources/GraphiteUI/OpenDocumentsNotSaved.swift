/**
 * File: OpenDocumentsNotSaved.swift
 * ---------------------------------
 * Layer: UI
 * Description: Saving what is open before a rename, a move or a copy, which is given up when a document it concerns cannot
 *              be saved first.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// A change of files that saves what is open first was not made, since a document could not be saved. It is often another
/// one than the item changed, in a tab behind: told as that document's own failure, “This file changed in another window or app”
/// read as if the renamed file had.
struct OpenDocumentsNotSaved: LocalizedError {
    let documentNames: [String]
    let reason: String

    var errorDescription: String? {
        let names = documentNames.map { name in "“\(name)”" }.formatted(.list(type: .and).locale(Locale(identifier: "en")))
        return "Nothing was changed, because \(names) could not be saved first. \(reason)"
    }
}

/// A document in a tab whose save failed.
struct UnsavedOpenDocument {
    let path: VaultPath
    let document: TabDocument
    let error: any Error
}

extension WorkspaceModel {
    /// Saves every open document, what is being pasted into notes included, and tells which could not be: one does not keep
    /// the others from saving.
    func saveOpenDocumentsTellingFailures() async -> [UnsavedOpenDocument] {
        var failures: [UnsavedOpenDocument] = []
        func save(_ document: TabDocument) async {
            let path = document.loadedPath ?? .root // Its file is gone from the tab only once nothing is unsaved.
            failures.removeAll { failure in failure.document === document }
            do { try await document.save() } catch { failures.append(UnsavedOpenDocument(path: path, document: document, error: error)) }
        }
        for document in tabDocuments.values { await save(document) }
        // A picture just pasted may still be written. Its embed goes into the note once it is, and is saved here too:
        // quitting, closing the window or leaving the vault right after pasting lost it.
        for document in tabDocuments.values {
            guard let attachmentSave = document.markdownSession?.lastAttachmentSave else { continue }
            await attachmentSave.value
            await save(document)
        }
        // Those of a note the window has left since: the file at least is in the vault then.
        for attachmentSave in attachmentSavesUnderWay.values { await attachmentSave.value }
        // Highlights and ink on the PDFs that notes show. One that cannot be saved is told in its embed, and stops nothing here.
        await embeddedPDFSessions.save()
        return failures
    }

    /// Saves what is open before files are renamed, moved or copied. Only `items`, and what is inside them, must be saved for it.
    /// - Returns: The other documents that could not be saved, for the caller to find whether they are in the way too.
    /// - Throws: `OpenDocumentsNotSaved`, which names the documents among `items`.
    @discardableResult
    func saveOpenDocuments(beforeChanging items: [VaultPath]) async throws -> [UnsavedOpenDocument] {
        let failures = await saveOpenDocumentsTellingFailures()
        if let cancellation = failures.first(where: { failure in failure.error.isCancellation }) { throw cancellation.error }
        try Self.refuseChange(heldUpBy: failures.filter { failure in items.contains { item in failure.path.isInside(item) } })
        return failures
    }

    static func refuseChange(heldUpBy documents: [UnsavedOpenDocument]) throws {
        guard let first = documents.first else { return }
        throw OpenDocumentsNotSaved(documentNames: Set(documents.map(\.path.name)).sorted(), reason: first.error.messageForPerson)
    }
}

extension TabDocument {
    /// What a note or canvas holds now, whose links a move may change. A PDF's follow a move in its session.
    var contentsWithLinks: Data? {
        markdownSession.map { note in Data(note.text.utf8) } ?? canvasSession?.file.data
    }
}
