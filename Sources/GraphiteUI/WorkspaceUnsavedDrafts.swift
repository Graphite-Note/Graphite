/**
 * File: WorkspaceUnsavedDrafts.swift
 * ----------------------------------
 * Layer: UI
 * Description: Connects a window's notes and canvases to the drafts of text that could not reach their
 *              files: gives each its draft back when it opens, keeps them before the app may end, and
 *              tells what an ended app left, and what a vault taken off the list would lose.
 *
 * Authors: Bahey Shalash
 * Version: 0.14
 * Date: 29/12/2026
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

    /// Lets a note keep what cannot be saved.
    func giveDraftKeeper(to session: MarkdownSession) { session.draftKeeper = draftKeeper(for: session.path) }

    /// Gives a note that just opened its draft, and the text an ended app could not save.
    func restoreUnsavedDraft(into session: MarkdownSession) async {
        giveDraftKeeper(to: session)
        guard let draft = await session.draftKeeper?.storedDraft(), session.restore(draft) else { return }
        tellAboutRestoredDraft(of: session.path, isConflict: session.hasExternalConflict)
    }

    /// Opened from the offer that named it (`UnsavedTextOffer`), a file says again only what the offer did not know.
    private func tellAboutRestoredDraft(of path: VaultPath, isConflict: Bool) {
        leaveOutOfUnsavedTextOffer(path)
        guard isConflict || !keptTextAskedFor.contains(path) else { return }
        messages.tell(Self.restoredDraftMessage(name: path.name, isConflict: isConflict), ofWrittenWork: true)
    }

    /// A note that opened read-only cannot show its draft, which waits for the editor.
    func tellAboutDraft(ofOversizedNote note: OversizedNoteDocument) async {
        guard await draftKeeper(for: note.path)?.storedDraft() != nil else { return }
        messages.tell("What you last typed in “\(note.path.name)” could not be saved, and is kept. "
            + (note.canEditAnyway ? "Choose Edit Anyway to get it back." : "It comes back when the note is small enough to edit here."), ofWrittenWork: true)
    }

    /// Gives a canvas that just opened its draft, as for a note. One kept by another window that shows the canvas stays that
    /// window's: its edits are still open there, with the question about them.
    func restoreUnsavedDraft(into session: CanvasSession) async {
        guard let keeper = draftKeeper(for: session.path) else { return }
        session.draftKeeper = keeper
        guard !canvasesOfEveryWindow.contains(where: { canvas in canvas.path == session.path && canvas.draftChangeVersion != nil }) else { return }
        guard let draft = await keeper.storedDraft(), session.restore(draft) else { return }
        tellAboutRestoredDraft(of: session.path, isConflict: session.hasExternalConflict)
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
        var problems: [String] = []
        for pdf in embeddedPDFSessions.sessionsWithUnsavedChanges(inside: root) where !tabSessions.contains(where: { tabSession in tabSession === pdf }) {
            let name = pdf.location.lastPathComponent
            do {
                let copyLocation = try await pdf.copyWithEveryChange()
                pdf.letGoOfChangesInLastCopy()
                problems.append("What you wrote on “\(name)” in a note could not be saved in it, so it is in “\(copyLocation.lastPathComponent)” beside it.")
            } catch {
                var reason: String?
                reason.report(error)
                problems.append(["What you wrote on “\(name)” in a note could not be saved.", reason].compactMap(\.self).joined(separator: " "))
            }
        }
        if !problems.isEmpty { messages.tell(problems.joined(separator: "\n\n"), ofWrittenWork: true) }
    }

    /// Whether the draft of `path` comes back without being asked for: the file is open in a window, or in a tab in sight,
    /// which loads it. A tab behind another loads when it is chosen, which can be never.
    private func bringsDraftBackByItself(_ path: VaultPath) -> Bool {
        layout.groups.contains { group in group.activeTab.path == path } || !openNotesOfEveryWindow(at: path).isEmpty
            || canvasesOfEveryWindow.contains { canvas in canvas.path == path }
    }

    /// Tells, as a vault opens, about each draft in it once: of an app that ended, a window closed, or the vault left while its
    /// folder was gone. A draft whose file is gone has nothing to open with, so it becomes a copy where the file was. The
    /// files are offered to be opened (`UnsavedTextOffer`), as nothing else brings the text back.
    func recoverDraftsLeftBehind() async {
        guard let vaultIdentifier = currentVaultIdentifier, let store else { return }
        let storedDrafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        guard self.store === store else { return }
        let drafts = processServices.unsavedDrafts.takeDraftsToTellAbout(storedDrafts.filter { draft in !bringsDraftBackByItself(draft.path) },
                                                                         inVault: vaultIdentifier)
        var waitingPaths: [VaultPath] = []
        var copyPaths: [VaultPath] = []
        var uncopiedNames: [String] = []
        for draft in drafts.sorted(by: { leftDraft, rightDraft in leftDraft.path < rightDraft.path }) {
            if (try? await store.fileExists(draft.path)) != false { // Cannot be checked: treated as there, so nothing is written.
                // The file has the text after all, as when the save finished as the app ended.
                if (try? await store.revision(of: draft.path)) == FileRevision.of(draft.contents) { // Unreadable: the draft stays.
                    processServices.unsavedDrafts.remove(draft.path, inVault: vaultIdentifier)
                } else {
                    waitingPaths.append(draft.path)
                }
                continue
            }
            do { copyPaths.append(try await copyOfGoneFile(from: draft, in: store, vaultIdentifier: vaultIdentifier)) } catch {
                // It stays a draft, and this is said again when Graphite is next started.
                uncopiedNames.append(draft.path.name)
            }
        }
        if !copyPaths.isEmpty { await listings.listAgain() }
        if !uncopiedNames.isEmpty {
            messages.tell("Graphite is keeping text that could not be saved in " + Self.quotedList(uncopiedNames)
                + ". The files it belonged to are gone, and no copy could be written.", ofWrittenWork: true)
        }
        let offer = UnsavedTextOffer(waitingPaths: waitingPaths, copyPaths: copyPaths)
        guard self.store === store else { // Another vault opened meanwhile, which has none of these files.
            processServices.unsavedDrafts.tellAgain(about: waitingPaths, inVault: vaultIdentifier)
            if !copyPaths.isEmpty { messages.tell(offer.copiesSentence, ofWrittenWork: true) }
            return
        }
        if !offer.paths.isEmpty { unsavedTextOffer = offer }
    }

    /// The draft becomes a copy where its file was.
    private func copyOfGoneFile(from draft: UnsavedDocumentDraft, in store: VaultStore, vaultIdentifier: UUID) async throws -> VaultPath {
        let copyPath = try await store.separateCopyPath(of: draft.path, fileExtension: draft.path.fileExtension)
        _ = try await store.save(draft.contents, at: copyPath, expecting: .absent)
        processServices.unsavedDrafts.remove(draft.path, inVault: vaultIdentifier)
        refreshIndex(for: [copyPath])
        return copyPath
    }

    /// The vault is left with the offer still on screen, as by a link to another vault: it is made again when the vault opens.
    func withdrawUnsavedTextOffer() {
        guard let unsavedTextOffer, let currentVaultIdentifier else { return }
        processServices.unsavedDrafts.tellAgain(about: unsavedTextOffer.paths, inVault: currentVaultIdentifier)
        self.unsavedTextOffer = nil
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

    nonisolated static func quotedList(_ names: [String]) -> String {
        names.map { name in "“\(name)”" }.joined(separator: ", ")
    }

    /// The drafts of a moved file or folder follow it.
    func moveDrafts(from path: VaultPath, to destination: VaultPath) {
        guard let currentVaultIdentifier else { return }
        processServices.unsavedDrafts.moveDrafts(from: path, to: destination, inVault: currentVaultIdentifier)
    }

    /// The person deleted these files, so their drafts must not come back as copies. What
    /// they hold goes to File recovery, as the files' own text does. A note or canvas that stays open with words its file did
    /// not get keeps its draft: it counts on it, and quitting lost those words without asking.
    func forgetDrafts(inside path: VaultPath) async {
        guard let currentVaultIdentifier else { return }
        let fileRecovery = fileRecovery // Another vault, with its own, may open while the drafts are read.
        let pathsStillWorkedOn = Set(openNotesOfEveryWindow(inside: path).filter(\.hasUnsavedChanges).compactMap(path(ofOpenNote:))
            + canvasesOfEveryWindow.filter(\.hasUnsavedChanges).map(\.path))
        for draft in await processServices.unsavedDrafts.drafts(inVault: currentVaultIdentifier)
        where draft.path.isInside(path) && !pathsStillWorkedOn.contains(draft.path) {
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

extension TabDocument {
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
