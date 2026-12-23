/**
 * File: WorkspaceUnsavedDrafts.swift
 * ----------------------------------
 * Layer: UI
 * Description: Connects a window's notes and canvases to the drafts of text that could not reach their
 *              files: gives each its draft back when it opens, keeps them before the app may end, and
 *              tells what an ended app left, and what a vault taken off the list would lose.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 23/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    private func draftKeeper(for path: VaultPath) -> DocumentDraftKeeper? {
        currentVaultIdentifier.map { vaultIdentifier in
            DocumentDraftKeeper(store: processServices.unsavedDrafts, vaultIdentifier: vaultIdentifier, path: path)
        }
    }

    /// Gives a note that just opened its draft, and the text an ended app could not save.
    func restoreUnsavedDraft(into session: MarkdownSession) async {
        guard let keeper = draftKeeper(for: session.path) else { return }
        session.draftKeeper = keeper
        guard let draft = await keeper.storedDraft(), session.restore(draft) else { return }
        errorMessage = Self.restoredDraftMessage(name: session.path.name, isConflict: session.hasExternalConflict)
    }

    /// A note that opened read-only cannot show its draft, which waits for the editor.
    func tellAboutDraft(ofOversizedNote note: OversizedNoteDocument) async {
        guard await draftKeeper(for: note.path)?.storedDraft() != nil else { return }
        errorMessage = "What you last typed in “\(note.path.name)” could not be saved, and is kept. "
            + (note.canEditAnyway ? "Choose Edit Anyway to get it back." : "It comes back when the note is small enough to edit here.")
    }

    /// Gives a canvas that just opened its draft, as for a note.
    func restoreUnsavedDraft(into session: CanvasSession) async {
        guard let keeper = draftKeeper(for: session.path) else { return }
        session.draftKeeper = keeper
        guard let draft = await keeper.storedDraft(), session.restore(draft) else { return }
        errorMessage = Self.restoredDraftMessage(name: session.path.name, isConflict: session.hasExternalConflict)
    }

    /// An alert rather than a notice: a notice goes as soon as the document it came with shows.
    private static func restoredDraftMessage(name: String, isConflict: Bool) -> String {
        isConflict
            ? "What you last typed in “\(name)” could not be saved, and the file has changed since. Your text is back here, for you to choose what to keep."
            : "What you last typed in “\(name)” could not be saved then. It is back and is being saved."
    }

    /// Writes what the open notes and canvases have not saved to their drafts.
    /// - Returns: Whether all of it is safe: in its file or in its draft.
    func keepUnsavedTextInDrafts() async -> Bool {
        var isEverythingSafe = true
        // A property's field and a table's cell write their text only as their tab is saved, which comes after this, or never.
        for note in tabDocuments.values.compactMap(\.markdownSession) { note.takeInEverythingTyped() }
        for document in Array(tabDocuments.values) {
            if let note = document.markdownSession, await !note.keepUnsavedTextInDraft() { isEverythingSafe = false }
            if let canvas = document.canvasSession, await !canvas.keepUnsavedEditsInDraft() { isEverythingSafe = false }
        }
        return isEverythingSafe
    }

    /// Whether quitting can go ahead with what could not be saved. Notes and canvases go to
    /// their drafts. A PDF is too large for one, so its edits go to a copy beside it, when the
    /// caller allows that write. No draft holds a picture just pasted, so quitting waits for its file.
    func keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: Bool) async -> Bool {
        // The deadline can come while another window or document still saves, before this one was asked to.
        endNamingOnCanvases()
        var isEverythingSafe = await keepUnsavedTextInDrafts()
        if !attachmentSavesUnderWay.isEmpty { isEverythingSafe = false }
        // A PDF on both sides is one session: one copy of its edits.
        for pdf in pdfSessionsWithUnsavedChanges {
            guard writesPDFCopies, (try? await pdf.copyWithEveryChange()) != nil else { // Counted as not safe, which holds quitting.
                isEverythingSafe = false
                continue
            }
        }
        return isEverythingSafe
    }

    /// Runs `save` before the open vault is let go of. Where the vault's folder is gone (renamed or thrown away in the
    /// Finder, on a disk that was pulled out), no save can reach a file, and refusing to go on kept the window in a vault
    /// that is no longer there: what is not saved then waits in drafts, which come back as the documents open again.
    /// Throws what `save` threw when the folder is there, or when a draft cannot hold all of it.
    func savingBeforeLeavingVault(_ save: @MainActor () async throws -> Void) async throws {
        do { try await save() } catch {
            guard let root = folderAccess?.root, !FileManager.default.fileExists(atPath: root.path) else { throw error }
            // Typing goes on while a draft is written: until each holds the last of it.
            repeat {
                endNamingOnCanvases()
                // Those of PDFs shown in notes stay with the window: `vaultFolderDidMove` and quitting copy them.
                guard await keepUnsavedTextInDrafts(), !openPDFSessions.contains(where: \.hasUnsavedChanges) else { throw error }
            } while tabDocuments.values.contains(where: { document in document.takesInTextInNoDraft() })
        }
    }

    /// Another vault opens in the window: annotations that a PDF shown in a note could not save go into a copy beside it while
    /// this vault's folder can still be written. Left in memory, they could go nowhere once the folder's access ended, and
    /// would keep Graphite from quitting. Where the folder is gone, `vaultFolderDidMove` copies them at its new place.
    func copyEmbeddedPDFEditsBeforeLeavingVault() async {
        guard let root = folderAccess?.root, FileManager.default.fileExists(atPath: root.path) else { return }
        await embeddedPDFSessions.save(inside: root)
        let tabSessions = openPDFSessions
        var messages: [String] = []
        for pdf in embeddedPDFSessions.sessionsWithUnsavedChanges(inside: root) where !tabSessions.contains(where: { tabSession in tabSession === pdf }) {
            let name = pdf.location.lastPathComponent
            do {
                let copyLocation = try await pdf.copyWithEveryChange()
                pdf.letGoOfChangesInLastCopy()
                messages.append("What you wrote on “\(name)” in a note could not be saved in it, so it is in “\(copyLocation.lastPathComponent)” beside it.")
            } catch {
                var reason: String?
                reason.report(error)
                messages.append(["What you wrote on “\(name)” in a note could not be saved.", reason].compactMap(\.self).joined(separator: " "))
            }
        }
        if !messages.isEmpty { errorMessage = messages.joined(separator: "\n\n") }
    }

    /// Tells, once per vault as it opens, about the drafts an ended app left. A draft whose
    /// file is gone has nothing to open with, so it becomes a copy where the file was. Any
    /// other comes back when its file opens; one with a tab does so by itself.
    func recoverDraftsLeftBehind() async {
        guard let vaultIdentifier = currentVaultIdentifier, let store,
              processServices.unsavedDrafts.takeTurnToTellAboutDrafts(inVault: vaultIdentifier) else { return }
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        var waitingNames: [String] = []
        var copiedNames: [String] = []
        for draft in drafts.sorted(by: { leftDraft, rightDraft in leftDraft.path < rightDraft.path }) where layout.tabID(showing: draft.path) == nil {
            if (try? await store.fileExists(draft.path)) != false { // Cannot be checked: treated as there, so nothing is written.
                // The file has the text after all, as when the save finished as the app ended.
                if (try? await store.revision(of: draft.path)) == FileRevision.of(draft.contents) { // Unreadable: the draft stays.
                    processServices.unsavedDrafts.remove(draft.path, inVault: vaultIdentifier)
                } else {
                    waitingNames.append(draft.path.name)
                }
                continue
            }
            do {
                let copyPath = try await store.separateCopyPath(of: draft.path, fileExtension: draft.path.fileExtension)
                _ = try await store.save(draft.contents, at: copyPath, expecting: .absent)
                processServices.unsavedDrafts.remove(draft.path, inVault: vaultIdentifier)
                copiedNames.append(copyPath.name)
                refreshIndex(for: [copyPath])
            } catch {
                // It stays a draft, and this is said again when the vault next opens.
                waitingNames.append(draft.path.name)
            }
        }
        if !copiedNames.isEmpty { await refreshDirectory() }
        var sentences: [String] = []
        if !copiedNames.isEmpty {
            sentences.append("Text that could not be saved before Graphite last closed is in " + Self.quotedList(copiedNames)
                + ", since the files it belonged to are gone.")
        }
        if !waitingNames.isEmpty {
            sentences.append("Graphite is keeping text that could not be saved in " + Self.quotedList(waitingNames) + ". Open the file to get it back.")
        }
        if !sentences.isEmpty { errorMessage = sentences.joined(separator: " ") }
    }

    /// What taking `vault` off the list would lose, to be asked about first; nil when it keeps no unsaved text. The vault's
    /// folder may be gone, which is when text waits here, and the folder opened again is a new vault to Graphite, which
    /// never finds it.
    func unsavedTextLostByRemoving(_ vault: KnownVault) async -> VaultRemovalLoss? {
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vault.id)
        let names = await Self.drafts(drafts, notInFilesOf: vault).map(\.path.name).sorted()
        return names.isEmpty ? nil : VaultRemovalLoss(vault: vault, message: "Graphite is keeping text that could not be saved in "
            + Self.quotedList(names) + ". Open the vault to get it back. Removing the vault from the list deletes that text.")
    }

    /// Leaves out the drafts whose text their file holds after all, as when a save ended just as the app did. A file that
    /// cannot be read now, in a folder that is gone or left in iCloud Drive, counts as one without the text.
    private static func drafts(_ drafts: [UnsavedDocumentDraft], notInFilesOf vault: KnownVault) async -> [UnsavedDocumentDraft] {
        guard !drafts.isEmpty, let access = try? await VaultLocator.accessInBackground(vault.location).access else { return drafts } // As said above.
        return await Task.detached(priority: .userInitiated) {
            withExtendedLifetime(access) {
                drafts.filter { draft in
                    guard let location = try? draft.path.url(in: access.root), // A path out of the vault has no file.
                          !FileProviderConflictVersions.isPlaceholder(location) else { return true }
                    return (try? FileRevision.read(location)) != FileRevision.of(draft.contents) // Unreadable: not in it.
                }
            }
        }.value
    }

    private static func quotedList(_ names: [String]) -> String {
        names.map { name in "“\(name)”" }.joined(separator: ", ")
    }

    /// The drafts of a moved file or folder follow it.
    func moveDrafts(from path: VaultPath, to destination: VaultPath) {
        guard let currentVaultIdentifier else { return }
        processServices.unsavedDrafts.moveDrafts(from: path, to: destination, inVault: currentVaultIdentifier)
    }

    /// The person deleted these files, so their drafts must not come back as copies. What
    /// they hold goes to File recovery, as the files' own text does.
    func forgetDrafts(inside path: VaultPath) async {
        guard let currentVaultIdentifier else { return }
        for draft in await processServices.unsavedDrafts.drafts(inVault: currentVaultIdentifier) where draft.path.isInside(path) {
            if preferences.isEnabled(.fileRecovery), let fileRecovery, DocumentKind(path: draft.path) == .markdown,
               let decoded = NoteTextEncoding.decode(draft.contents) {
                _ = try? fileRecovery.takeSnapshot(of: decoded.text, for: draft.path, minimumInterval: 0) // Best effort: the person deleted the file.
            }
            processServices.unsavedDrafts.remove(draft.path, inVault: currentVaultIdentifier)
        }
    }
}

/// The unsaved text that goes with a vault taken off the list.
struct VaultRemovalLoss: Equatable {
    let vault: KnownVault
    let message: String
}

private extension TabDocument {
    /// Whether the note or canvas has text that neither its file nor its draft holds, with what is being typed in a table's
    /// cell, a property's field or a card, which it takes in first.
    func takesInTextInNoDraft() -> Bool {
        markdownSession?.takeInEverythingTyped()
        canvasSession?.commitTextEdit()
        // A note a move let go of has its text in a copy, and keeps no draft.
        if let note = markdownSession, !note.wasLeftBehindByMove, note.hasUnsavedChanges, note.draftEditVersion != note.editVersion { return true }
        if let canvas = canvasSession, canvas.hasUnsavedChanges, canvas.draftChangeVersion != canvas.changeVersion { return true }
        return false
    }
}
