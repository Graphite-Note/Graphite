/**
 * File: WorkspaceMovesAndDrops.swift
 * ----------------------------------
 * Layer: UI
 * Description: Moves another app or window made, followed by this window's tabs; edits made during a move;
 *              and what a drop of dragged items on a folder or on a note in the reading view does.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 25/12/2026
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
    /// - Parameter draggedFileAddresses: The files the drag names on the Mac. SwiftUI hands over a file the Finder drags by
    ///   its type alone (HUNT-395), and one of the vault was copied beside itself.
    func receiveDrop(_ providers: [NSItemProvider], intoNote session: MarkdownSession,
                     draggedFileAddresses: [URL] = PDFPageListDropReader.draggedFileAddresses()) -> Bool {
        guard LibraryDropReader.canRead(providers) else { return false }
        Task {
            let sources = await LibraryDropReader.read(providers, vaultRoot: folderAccess?.root, draggedFileAddresses: draggedFileAddresses)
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

    /// The path of a file that is in the vault already, as one dragged from the Finder's window on the vault's folder: a note
    /// links it, as Obsidian does, where a second copy went into the attachment folder. Nil for a file from outside, for a
    /// hidden one, which no link reaches, and for a folder.
    nonisolated static func vaultFile(at location: URL, inVaultAt root: URL) -> VaultPath? {
        guard let path = vaultPath(for: location, root: root), !path.isHidden else { return nil }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: location.path, isDirectory: &isDirectory) && !isDirectory.boolValue ? path : nil
    }

    /// Inserts a link to a vault file dropped into a note, where it was dropped. Text typed
    /// while the link is prepared moves that place, or leaves it at the cursor.
    /// - Parameters:
    ///   - textWhenDropped: The note's text when `range` was chosen; its text now when nil.
    ///   - placedByTheEditor: Whether the editor follows the place itself, as for `saveAttachmentInOrder`.
    func insertLink(to path: VaultPath, into session: MarkdownSession, at range: NSRange?, textWhenDropped: String? = nil,
                    placedByTheEditor: Bool = false) async {
        let textWhenDropped = textWhenDropped ?? session.text
        let linkText = await linkText(for: path, in: session.path)
        session.insertBlock(linkText, at: range.map { range in Self.insertionRange(range, chosenIn: textWhenDropped, in: session) },
                            placedByTheEditor: placedByTheEditor && session.isEditorAttached)
        if let range { session.rememberLateInsertion(askedAt: range, chosenIn: textWhenDropped) }
        await saveInsertion(in: session)
    }

    /// Where an insertion chosen at `range` of `textWhenChosen` goes in the session's text
    /// now. When the characters it covered cannot be found again, it goes to the cursor
    /// without replacing anything: replacing characters other than the ones chosen would
    /// delete the person's own text.
    static func insertionRange(_ range: NSRange, chosenIn textWhenChosen: String, in session: MarkdownSession) -> NSRange {
        let chosen = session.placeAfterLateInsertion(askedAt: range, chosenIn: textWhenChosen) ?? (range: range, text: textWhenChosen)
        return NoteTextPlace.range(chosen.range, chosenIn: chosen.text, currentText: session.text) ?? NSRange(location: session.selection.location, length: 0)
    }

    /// Saves a pasted or dropped file as an attachment of the note and embeds it at `range`, after the
    /// attachments asked for before it: the files of one drop all ask for one place, and each goes
    /// after the one before, rather than in the order their saves happen to end.
    func saveAttachmentInOrder(_ data: Data, stem: String, fileExtension: String, into session: MarkdownSession, at range: NSRange) {
        // An open editor follows the note's edits since the drop itself and puts each file after the one before
        // (`PendingInsertionRequests`); measured again here against the text of the drop, the place of a later file
        // fell inside an earlier one's embed, and the editor took it for no request of its own.
        let isPlacedByTheEditor = session.isEditorAttached
        let textWhenChosen: String? = isPlacedByTheEditor ? nil : session.text
        let previousSave = session.lastAttachmentSave
        let saveIdentifier = UUID()
        let attachmentSave = Task {
            await previousSave?.value
            await saveAttachment(data, stem: stem, fileExtension: fileExtension, into: session, at: range, textWhenChosen: textWhenChosen,
                                 placedByTheEditor: isPlacedByTheEditor)
            attachmentSavesUnderWay[saveIdentifier] = nil
        }
        session.lastAttachmentSave = attachmentSave
        attachmentSavesUnderWay[saveIdentifier] = attachmentSave
    }

    /// Links an item of the vault dropped or pasted into a note at `range`, after what the same drop asked for before it
    /// (`saveAttachmentInOrder`).
    func insertLinkInOrder(to path: VaultPath, into session: MarkdownSession, at range: NSRange) {
        let isPlacedByTheEditor = session.isEditorAttached
        let textWhenDropped: String? = isPlacedByTheEditor ? nil : session.text
        let previousSave = session.lastAttachmentSave
        session.lastAttachmentSave = Task {
            await previousSave?.value
            await insertLink(to: path, into: session, at: range, textWhenDropped: textWhenDropped, placedByTheEditor: isPlacedByTheEditor)
        }
    }

    /// Ink and page changes made on an open PDF while it moved, or before this window heard that it had, are saved in the PDF at
    /// its new place. When it is another version by now they go to a copy beside it.
    func savePDFEditsMadeDuringMove(_ sessions: [PDFSession], from path: VaultPath, to destination: VaultPath, in store: VaultStore) async
        -> (writtenPaths: [VaultPath], problems: [String]) {
        var savedPaths: [VaultPath] = []
        var sessionsForCopies: [PDFSession] = []
        for session in sessions {
            if let newPath = try? vaultPath(for: session.location)?.replacingPrefix(path, with: destination), // Cannot be named there: said below.
               let location = try? newPath.url(in: store.root), // As above.
               await session.saveChanges(inFileMovedTo: location) {
                embeddedPDFSessions.followMove(of: session)
                savedPaths.append(newPath)
            } else {
                sessionsForCopies.append(session)
            }
        }
        let copies = await savePDFEdits(of: sessionsForCopies, leftBehindIn: store.root, in: store) { oldPath in
            try oldPath.replacingPrefix(path, with: destination)
        }
        return (savedPaths + copies.writtenPaths, copies.problems)
    }

    /// The vault's folder moved, and is open at its new place. Annotations on PDFs that notes showed, which no file has yet,
    /// go into copies there: a copy made at the old place, as on quitting, would make the old folder again.
    func copyEmbeddedPDFEditsLeftBehind(inVaultFolder oldRoot: URL) async {
        guard let store, Self.comparablePath(of: store.root) != Self.comparablePath(of: oldRoot) else { return }
        let sessions = embeddedPDFSessions.sessionsWithUnsavedChanges(inside: oldRoot)
        guard !sessions.isEmpty else { return }
        let problems = await savePDFEdits(of: sessions, leftBehindIn: oldRoot, in: store) { oldPath in oldPath }.problems
        await refreshDirectory()
        messages.tell(problems.joined(separator: "\n\n"), ofWrittenWork: true)
    }

    /// - Parameter newPath: Where a PDF is now, from the path it had in `oldRoot`.
    private func savePDFEdits(of sessions: [PDFSession], leftBehindIn oldRoot: URL, in store: VaultStore, newPath: (VaultPath) throws -> VaultPath) async
        -> (writtenPaths: [VaultPath], problems: [String]) {
        let root = store.root
        var writtenPaths: [VaultPath] = []
        var problems: [String] = []
        for session in sessions {
            let name = session.location.lastPathComponent
            do {
                guard let oldPath = Self.vaultPath(for: session.location, root: oldRoot) else { throw GraphiteError.outsideVault }
                let newPath = try newPath(oldPath)
                let copyLocation = try await session.saveSeparateCopy(inFolder: try newPath.parent.url(in: root))
                session.letGoOfChangesInLastCopy()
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
    ///
    /// An item moved on at once, as one renamed twice, is followed to where it is in the end. One move is followed at a time.
    func followExternalMove(from oldLocation: URL, to newLocation: URL) async {
        await followMoveInTurn { (self.vaultPath(for: oldLocation), self.vaultPath(for: newLocation)) }
    }

    /// - Parameter paths: Where the item was and where it is, looked up once the moves before it have been followed; nil outside the vault.
    func followMoveInTurn(_ paths: @escaping @MainActor () -> (old: VaultPath?, new: VaultPath?)) async {
        let vaultStore = store
        let earlierMove = externalMoveUnderWay
        let following = Task {
            await earlierMove?.value
            guard store === vaultStore, case let (oldPath?, newPath?) = paths(), oldPath != newPath,
                  !oldPath.isHidden, !newPath.isHidden else { return }
            for way in unfollowedMoves.ways(goingOnWith: UnfollowedMoves.Move(oldPath: oldPath, newPath: newPath), at: clock.now) {
                await followExternalMove(way)
            }
        }
        externalMoveUnderWay = following
        await following.value
    }

    /// Reads the file list after a move of this window's. macOS reports no rename of which only the capitals change, so the
    /// other windows and the plugins, which hear of any other move from it, are told: a tab of another window kept the
    /// earlier name. The move does not wait for them, as each may be moving something itself.
    func refreshDirectoryAndTellOthers(ofMoveFrom oldPath: VaultPath, to newPath: VaultPath) async {
        await refreshDirectory()
        guard oldPath.rawValue.caseInsensitiveCompare(newPath.rawValue) == .orderedSame else { return }
        let otherWindows = processServices.openWindows.all.filter { window in
            window !== openWindow && window.openVaultIdentifier() == currentVaultIdentifier
        }
        Task {
            for window in otherWindows { await window.itemWasMoved(oldPath, newPath) }
            await communityPlugins.vaultItemDidMove(from: oldPath, to: newPath)
        }
    }

    private func followExternalMove(_ move: UnfollowedMoves.Move) async {
        guard let store else { return }
        let oldPath = move.oldPath, newPath = move.newPath
        // Another window that moves it takes the open notes along once it has written their links. Read before that, their
        // files had changed under what was typed here, which went to a copy.
        for session in tabDocuments.values.compactMap(\.markdownSession) where session.path.isInside(oldPath) { _ = await session.pathOnceMoved() }
        // A file put in the old place again is a save by replacing it, not a move.
        guard (try? await store.hasLeft(oldPath, for: newPath)) == true else { return } // Cannot be checked: not followed.
        let revisionsAtNewPlace = await revisionsOfOpenNotes(inside: oldPath, movedTo: newPath)
        let isAtNewPlace = try? await store.fileExists(newPath) // Cannot be checked: not followed.
        // A vault opened meanwhile can have other notes at the same paths.
        guard self.store === store, let isAtNewPlace else { return }
        guard isAtNewPlace else { return unfollowedMoves.remember(move, at: clock.now) }
        // In one turn from here. A note goes on at the new place in its own session, unless the
        // file also changed under text not saved yet: that text is written beside the file, below.
        let notesFollowing = followMoveInOpenNotes(from: oldPath, to: newPath) { session, newNotePath in
            !session.hasUnsavedChanges || revisionsAtNewPlace[newNotePath] == session.revision
        }
        // Read before the tabs let go of their sessions, with no suspension in between.
        let openNotes = tabDocuments.values.compactMap(\.markdownSession)
        let revisions = Dictionary(openNotes.map { session in (session.path, session.revision) }) { firstRevision, _ in firstRevision }
        let edits = unsavedEdits(inside: oldPath, movedTo: newPath, revisionsBeforeMove: revisions)
        let pdfsWithEdits = pdfSessionsLeftBehind(inside: oldPath, movedTo: newPath)
        expandedFolders = Set(expandedFolders.map { folder in (try? folder.replacingPrefix(oldPath, with: newPath)) ?? folder }) // Outside it: unchanged.
        followMoveInNavigation(from: oldPath, to: newPath)
        moveDrafts(from: oldPath, to: newPath)
        await saveTextOfNotes(notesFollowing)
        // A save that was running as the file moved found it gone, which is no conflict; a file
        // that changed as it moved is shown as any other app's change.
        for session in notesFollowing { await session.checkExternalChange() }
        let isFolder = isDirectory(newPath)
        for canvas in tabDocuments.values.compactMap(\.canvasSession) { await canvas.takeInMove(of: oldPath, to: newPath, isFolder: isFolder) }
        let pdfsInside = layout.allTabs.compactMap(\.path).filter { path in path.isInside(newPath) && DocumentKind(path: path) == .pdf }
        if !pdfsInside.isEmpty { await checkOpenDocumentsForExternalChanges(limitedTo: Set(pdfsInside)) }
        let (keptEditPaths, editProblems) = await saveEditsMadeDuringMove(edits, in: store)
        let (keptPDFPaths, pdfProblems) = await savePDFEditsMadeDuringMove(pdfsWithEdits, from: oldPath, to: newPath, in: store)
        refreshIndexFollowingMove([oldPath, newPath] + keptEditPaths + keptPDFPaths)
        await refreshDirectory()
        let problems = editProblems + pdfProblems
        if !problems.isEmpty { messages.tell(problems.joined(separator: "\n\n"), ofWrittenWork: true) }
    }

    /// Open notes inside the moved item with changes not yet saved, made while it moved. A canvas goes on with its own.
    func unsavedEdits(inside path: VaultPath, movedTo destination: VaultPath, revisionsBeforeMove: [VaultPath: FileRevision]) -> [EditDuringMove] {
        tabDocuments.values.compactMap(\.markdownSession).compactMap { session -> EditDuringMove? in
            guard session.path.isInside(path), session.hasUnsavedChanges,
                  let newPath = try? session.path.replacingPrefix(path, with: destination) else { return nil }
            // The note's other places, on the other side of a split or in another window, show the same text, and each made a copy.
            if let copiedText = session.textCopiedByMove, copiedText.isExactly(session.text) { return nil }
            for place in [session] + session.siblings { place.textCopiedByMove = session.text }
            return EditDuringMove(newPath: newPath, data: NoteTextEncoding.encode(session.text, hasByteOrderMark: session.hasByteOrderMark),
                                  revisionBeforeMove: revisionsBeforeMove[session.path], draftKeeper: session.draftKeeper)
        }
    }

    /// Writes changes made during a move into the note at its new place. A file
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
                    let copyPath = try await store.separateCopyPath(of: edit.newPath, fileExtension: "md")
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
