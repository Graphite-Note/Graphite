/**
 * File: WorkspaceMovesAndDrops.swift
 * ----------------------------------
 * Layer: UI
 * Description: Moves another app or window made, followed by this window's tabs; edits made during a move;
 *              and what a drop of dragged items on a folder or on a note in the reading view does.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 02/11/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// What a drop of dragged items on `folder` does: items of this vault move there, those it
    /// `accepts`, and items dragged from another window's vault are copied in as files from
    /// outside are, since their paths mean nothing here and could name another file.
    /// - Returns: Whether the drop did anything.
    func takeDroppedItems(_ items: [VaultItemTransfer], into folder: VaultPath, accepts: (VaultPath) -> Bool = { _ in true }) -> Bool {
        let root = folderAccess?.root
        let paths = items.compactMap { item in item.path(inVaultAt: root) }.filter(accepts)
        let foreignLocations = Self.outermost(items.filter { item in item.isFromAnotherVault(than: root) }.compactMap(\.sourceLocation))
        guard !paths.isEmpty || !foreignLocations.isEmpty else { return false }
        Task {
            // One move of all of them, as Move to does: one Undo puts them all back, and an item inside a dragged folder goes with it.
            await move(Self.outermost(paths), into: folder)
            if !foreignLocations.isEmpty { await importFiles(from: foreignLocations, into: folder) }
        }
        return true
    }

    /// The locations not inside another of them: a dragged folder brings what is in it.
    static func outermost(_ locations: [URL]) -> [URL] {
        let folderPrefixes = locations.map { location in location.standardizedFileURL.path + "/" }
        return locations.filter { location in
            let path = location.standardizedFileURL.path
            return !folderPrefixes.contains { prefix in path.hasPrefix(prefix) }
        }
    }

    /// Takes a drop on a note shown in the reading view, which has no cursor: each item goes at
    /// the end of the note, in the order dropped. A vault item is linked (embedded when it is a
    /// picture or media) and a file from another app is saved as an attachment and embedded,
    /// as a drop on the editor does. False when nothing in the drop can be used.
    func receiveDrop(_ providers: [NSItemProvider], intoNote session: MarkdownSession) -> Bool {
        guard LibraryDropReader.canRead(providers) else { return false }
        Task {
            let sources = await LibraryDropReader.read(providers, vaultRoot: folderAccess?.root)
            for source in sources {
                let endOfNote = NSRange(location: (session.text as NSString).length, length: 0)
                switch source {
                case .vaultItem(let rawPath):
                    guard let path = try? VaultPath(rawPath) else { continue } // A dragged name no vault path can hold links nothing.
                    await insertLink(to: path, into: session, at: endOfNote)
                case .file(let file):
                    await importAttachment(from: file.location, into: session, at: endOfNote)
                    DroppedFileBatch(files: [file]).discard()
                }
            }
        }
        return true
    }

    /// Ink and page changes made on an open PDF while it moved go to a copy beside the moved
    /// file: the session holding them, kept alive here, still points at the old place.
    func savePDFEditsMadeDuringMove(_ sessions: [PDFSession], from path: VaultPath, to destination: VaultPath, in store: VaultStore) async
        -> (writtenPaths: [VaultPath], problems: [String]) {
        let root = store.root
        var writtenPaths: [VaultPath] = []
        var problems: [String] = []
        for session in sessions {
            let name = session.location.lastPathComponent
            do {
                guard let oldPath = Self.vaultPath(for: session.location, root: root) else { throw GraphiteError.outsideVault }
                let newPath = try oldPath.replacingPrefix(path, with: destination)
                let copyLocation = try await session.saveSeparateCopy(inFolder: try newPath.parent.url(in: root))
                if let copyPath = Self.vaultPath(for: copyLocation, root: root) { writtenPaths.append(copyPath) }
                problems.append("“\(newPath.name)” changed while it moved, so the changes made meanwhile were saved separately as "
                    + "“\(copyLocation.lastPathComponent)”.")
            } catch {
                problems.append("The changes made to “\(name)” while it moved could not be saved. " + error.localizedDescription)
            }
        }
        return (writtenPaths, problems)
    }

    /// Another app or window moved a file or folder: tabs follow it, and so does everything
    /// remembered about it. Text not saved yet goes to the new place when the file there is
    /// still the version it was made over, and beside it otherwise, as for edits during a
    /// move of Graphite's own. A file that left the vault is not followed: its tab says it is
    /// gone, with its text kept (`Save a Copy`).
    func followExternalMove(from oldLocation: URL, to newLocation: URL) async {
        guard let oldPath = vaultPath(for: oldLocation), let newPath = vaultPath(for: newLocation), oldPath != newPath,
              !oldPath.isHidden, !newPath.isHidden, let store,
              // A file put in the old place again is a save by replacing it, not a move.
              (try? await store.fileExists(newPath)) == true, // Cannot be checked: not followed.
              (try? await store.fileExists(oldPath)) == false else { return } // Cannot be checked: not followed.
        let revisionsAtNewPlace = await revisionsOfOpenNotes(inside: oldPath, movedTo: newPath)
        // A vault opened meanwhile can have other notes at the same paths.
        guard self.store === store else { return }
        // In one turn from here. A note goes on at the new place in its own session, unless the
        // file also changed under text not saved yet: that text is written beside the file, below.
        let notesFollowing = followMoveInOpenNotes(from: oldPath, to: newPath) { session, newNotePath in
            !session.hasUnsavedChanges || revisionsAtNewPlace[newNotePath] == session.revision
        }
        // Read before the tabs let go of their sessions, with no suspension in between.
        let revisions = Dictionary(tabDocuments.values.compactMap(\.markdownSession).map { session in (session.path, session.revision) }
            + tabDocuments.values.compactMap(\.canvasSession).map { session in (session.path, session.revision) }) { firstRevision, _ in firstRevision }
        let edits = unsavedEdits(inside: oldPath, movedTo: newPath, revisionsBeforeMove: revisions)
        let pdfsWithEdits = pdfSessionsWithEdits(inside: oldPath)
        expandedFolders = Set(expandedFolders.map { folder in (try? folder.replacingPrefix(oldPath, with: newPath)) ?? folder }) // Outside it: unchanged.
        followMoveInNavigation(from: oldPath, to: newPath)
        moveDrafts(from: oldPath, to: newPath)
        await saveTextOfNotes(notesFollowing)
        // A save that was running as the file moved found it gone, which is no conflict; a file
        // that changed as it moved is shown as any other app's change.
        for session in notesFollowing { await session.checkExternalChange() }
        let (keptEditPaths, editProblems) = await saveEditsMadeDuringMove(edits, in: store)
        let (keptPDFPaths, pdfProblems) = await savePDFEditsMadeDuringMove(pdfsWithEdits, from: oldPath, to: newPath, in: store)
        refreshIndexFollowingMove([oldPath, newPath] + keptEditPaths + keptPDFPaths)
        await refreshDirectory()
        let problems = editProblems + pdfProblems
        if !problems.isEmpty { errorMessage = problems.joined(separator: "\n\n") }
    }

    /// Open notes and canvases inside the moved item with changes not yet saved, made while it moved.
    func unsavedEdits(inside path: VaultPath, movedTo destination: VaultPath, revisionsBeforeMove: [VaultPath: FileRevision]) -> [EditDuringMove] {
        let noteEdits = tabDocuments.values.compactMap(\.markdownSession).compactMap { session -> EditDuringMove? in
            guard session.path.isInside(path), session.hasUnsavedChanges,
                  let newPath = try? session.path.replacingPrefix(path, with: destination) else { return nil }
            return EditDuringMove(newPath: newPath, data: NoteTextEncoding.encode(session.text, hasByteOrderMark: session.hasByteOrderMark),
                                  copyExtension: "md", revisionBeforeMove: revisionsBeforeMove[session.path], draftKeeper: session.draftKeeper)
        }
        let canvasEdits = tabDocuments.values.compactMap(\.canvasSession).compactMap { session -> EditDuringMove? in
            guard session.path.isInside(path), let newPath = try? session.path.replacingPrefix(path, with: destination) else { return nil }
            // Text typed into a card is part of the file only once committed, and so is a name typed on the board.
            session.endNaming()
            session.commitTextEdit()
            guard session.hasUnsavedChanges else { return nil }
            return EditDuringMove(newPath: newPath, data: session.file.data, copyExtension: "canvas", revisionBeforeMove: revisionsBeforeMove[session.path])
        }
        return noteEdits + canvasEdits
    }

    /// Writes changes made during a move into the note or canvas at its new place. A file
    /// that the move itself changed (a note's own links were rewritten) keeps that version,
    /// and the changes are saved beside it as a separate copy, so neither is lost.
    /// - Returns: The files written, and a message for each edit saved as a copy or not saved.
    func saveEditsMadeDuringMove(_ edits: [EditDuringMove], in store: VaultStore) async -> (writtenPaths: [VaultPath], problems: [String]) {
        var writtenPaths: [VaultPath] = []
        var problems: [String] = []
        for edit in edits {
            let data = edit.data
            do {
                guard let revisionBeforeMove = edit.revisionBeforeMove else { throw GraphiteError.conflict }
                _ = try await store.save(data, at: edit.newPath, expecting: .revision(revisionBeforeMove))
                writtenPaths.append(edit.newPath)
                edit.draftKeeper?.remove()
            } catch {
                do {
                    let copyPath = try await store.separateCopyPath(of: edit.newPath, fileExtension: edit.copyExtension)
                    _ = try await store.save(data, at: copyPath, expecting: .absent)
                    writtenPaths.append(copyPath)
                    edit.draftKeeper?.remove()
                    problems.append("“\(edit.newPath.name)” changed while it moved, so the changes made meanwhile were saved separately as “\(copyPath.name)”.")
                } catch {
                    problems.append("The changes made to “\(edit.newPath.name)” while it moved could not be saved. " + error.localizedDescription)
                }
            }
        }
        return (writtenPaths, problems)
    }
}
