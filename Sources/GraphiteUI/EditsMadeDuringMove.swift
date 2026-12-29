/**
 * File: EditsMadeDuringMove.swift
 * -------------------------------
 * Layer: UI
 * Description: Puts what was typed or drawn in a file while it moved into the file at its new place, or in a copy beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// Changes made to an open note while its file was moving, for its new place.
struct EditDuringMove {
    let newPath: VaultPath
    /// The whole file as the open document would save it.
    let data: Data
    /// The file as it was just before the move, which the changes were made over;
    /// nil when it could not be read then.
    let revisionBeforeMove: FileRevision?
    /// The draft of the text, which goes once the text is in a file.
    var draftKeeper: DocumentDraftKeeper?
}

/// The files written for changes made during a move, and what to tell about those saved as a copy or not saved.
struct EditsSavedAfterMove {
    var writtenPaths: [VaultPath] = []
    var problems: [String] = []
}

/// Writes changes made during a move into the vault. Neither they nor a version that the file got meanwhile is lost.
@MainActor
struct EditsMadeDuringMove {
    let store: VaultStore

    /// Writes changes into the notes at their new places. A file that the move itself changed (a note's own links were
    /// rewritten) keeps that version, and the changes are saved beside it as a separate copy.
    func save(_ edits: [EditDuringMove]) async -> EditsSavedAfterMove {
        var saved = EditsSavedAfterMove()
        for edit in edits {
            do {
                try await save(edit)
                saved.writtenPaths.append(edit.newPath)
            } catch {
                do {
                    let copyPath = try await saveCopy(of: edit)
                    saved.writtenPaths.append(copyPath)
                    saved.problems.append(MoveMessages.savedSeparately(fileName: edit.newPath.name, copyName: copyPath.name))
                } catch {
                    saved.problems.append(MoveMessages.notSaved(fileName: edit.newPath.name, error: error))
                }
            }
        }
        return saved
    }

    /// Saves over the version the changes were made to, and no other.
    private func save(_ edit: EditDuringMove) async throws {
        guard let revisionBeforeMove = edit.revisionBeforeMove else { throw GraphiteError.conflict }
        _ = try await store.save(edit.data, at: edit.newPath, expecting: .revision(revisionBeforeMove))
        edit.draftKeeper?.remove()
    }

    private func saveCopy(of edit: EditDuringMove) async throws -> VaultPath {
        let copyPath = try await store.separateCopyPath(of: edit.newPath, fileExtension: "md")
        _ = try await store.save(edit.data, at: copyPath, expecting: .absent)
        edit.draftKeeper?.remove()
        return copyPath
    }

    /// Saves the changes of each PDF in a copy beside the file.
    /// - Parameters:
    ///   - oldRoot: The vault's folder as the PDFs still name it.
    ///   - newPath: Where a PDF is now, from the path it had in `oldRoot`.
    func saveCopies(of sessions: [PDFSession], leftBehindIn oldRoot: URL, newPath: (VaultPath) throws -> VaultPath) async -> EditsSavedAfterMove {
        var saved = EditsSavedAfterMove()
        for session in sessions {
            let name = session.location.lastPathComponent
            do {
                guard let oldPath = WorkspaceModel.vaultPath(for: session.location, root: oldRoot) else { throw GraphiteError.outsideVault }
                let newPath = try newPath(oldPath)
                let copyLocation = try await session.saveSeparateCopy(inFolder: try newPath.parent.url(in: store.root))
                session.letGoOfChangesInLastCopy()
                if let copyPath = WorkspaceModel.vaultPath(for: copyLocation, root: store.root) { saved.writtenPaths.append(copyPath) }
                saved.problems.append(MoveMessages.savedSeparately(fileName: newPath.name, copyName: copyLocation.lastPathComponent))
            } catch {
                saved.problems.append(MoveMessages.notSaved(fileName: name, error: error))
            }
        }
        return saved
    }
}
