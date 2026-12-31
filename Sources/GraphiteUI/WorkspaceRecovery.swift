/**
 * File: WorkspaceRecovery.swift
 * -----------------------------
 * Layer: UI
 * Description: File recovery for the open vault: copies of notes taken before they are replaced or deleted, and kept outside the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

/// Why an earlier version was not put back, or a link's text not put in place of a note's.
enum FileRecoveryRestoreError: Error, LocalizedError, Equatable {
    /// The note's text now is too large for a snapshot, or not text in UTF-8.
    case currentVersionCannotBeKept(noteName: String)
    /// The version was listed for the vault this window showed before.
    case versionOfAnotherVault(noteName: String)
    /// The note has another name since the versions were listed, and its copies moved with it, or the copy became too old.
    case versionNoLongerKept(noteName: String)
    /// A link asks to replace the text of a closed note, of which no copy can be kept.
    case linkReplacesTextThatCannotBeKept(noteName: String)

    var errorDescription: String? {
        switch self {
        case .currentVersionCannotBeKept(let noteName):
            "“\(noteName)” was not replaced: File Recovery can't keep its current version, which is over 2 MB or isn't text in UTF-8. "
                + "Copy the earlier version's text instead."
        case .versionOfAnotherVault(let noteName):
            "“\(noteName)” was not restored: another vault was opened. Open the note's vault and restore it there."
        case .versionNoLongerKept(let noteName):
            "“\(noteName)” was not restored: this version is no longer kept under that name. The note was renamed, or the version became "
                + "too old. Open File Recovery again from the note."
        case .linkReplacesTextThatCannotBeKept(let noteName):
            "“\(noteName)” was not replaced by the link: File Recovery can't keep a copy of its text. "
                + "Open the note and follow the link again; Undo then brings the text back."
        }
    }
}

/// Obsidian's File recovery for the open vault: copies of notes taken before their saved
/// text is replaced, and before they are deleted, kept outside the vault.
extension WorkspaceModel {
    var snapshotInterval: TimeInterval { TimeInterval(preferences.snapshotIntervalMinutes * 60) }

    /// Whether a file is still in the vault, for notes known only from their copies.
    func isInVault(_ path: VaultPath) -> Bool {
        guard let root = folderAccess?.root, let location = try? path.url(in: root) else { return false }
        return FileManager.default.fileExists(atPath: location.path)
    }

    /// Keeps a copy of a note's saved text when a save or a reload is about to replace it.
    func watchForRecovery(_ session: MarkdownSession) {
        session.willReplaceSavedText = { [weak self, weak session] replacedText, replacement in
            guard let self, let session, self.preferences.isEnabled(.fileRecovery), let fileRecovery = self.fileRecovery else { return }
            let path = session.path
            let interval = replacement == .bySave ? self.snapshotInterval : 0
            // Dated now, not when its turn comes: a copy of the text that replaces it may be made meanwhile, and is the newer one.
            let replacedAt = WallClock.currentDate()
            self.workOnRecoveryCopies { _ = try? fileRecovery.takeSnapshot(of: replacedText, for: path, at: replacedAt, minimumInterval: interval) }
        }
    }

    /// Works on the copies off the main thread, in the order asked for. A note renamed twice in a row could have its second move
    /// made first, which found no copies yet, and they then stayed under the name in between; so could the copy of a save
    /// that a rename came right after.
    func workOnRecoveryCopies(_ work: @escaping @Sendable () -> Void) {
        latestRecoveryWork = Task.detached(priority: .utility) { [latestRecoveryWork] in
            await latestRecoveryWork?.value
            work()
        }
    }

    /// Copies notes about to be deleted, whatever the interval, since the deletion may be permanent.
    /// - Returns: How many notes were left without a copy because the folder holds too many.
    @discardableResult
    func snapshotBeforeDeleting(_ paths: [VaultPath]) async -> Int {
        guard preferences.isEnabled(.fileRecovery), let fileRecovery, let store else { return 0 }
        // Notes only: pictures and PDFs in the folder must not use up the limit.
        let notes = paths.filter { path in DocumentKind(path: path) == .markdown }.sorted()
        let copiedNotes = notes.prefix(Self.maximumNotesCopiedBeforeDeletion)
        // The text an open note had before the save that a deletion begins with: its copy comes before the last text's.
        await latestRecoveryWork?.value
        var hasNewCopies = false
        // A group's texts are in memory together, and its copies are ordered on the drive together.
        for start in stride(from: 0, to: copiedNotes.count, by: Self.notesCopiedTogether) {
            let texts = await textsToCopy(of: Array(copiedNotes[start..<min(start + Self.notesCopiedTogether, copiedNotes.count)]), from: store)
            // Dated once the texts are read: an open note may be saved while other groups are copied, and the copy of the text it
            // had before is dated then.
            let copyCount = await Task.detached(priority: .userInitiated) { fileRecovery.takeSnapshots(of: texts, at: WallClock.currentDate()) }.value
            if copyCount > 0 { hasNewCopies = true }
        }
        // Once for all of them, and before the notes go.
        if hasNewCopies { await Task.detached(priority: .userInitiated) { fileRecovery.flushToPermanentStorage() }.value }
        return max(notes.count - Self.maximumNotesCopiedBeforeDeletion, 0)
    }

    static var maximumNotesCopiedBeforeDeletion: Int { 500 }
    private static var notesCopiedTogether: Int { 32 }

    /// The texts of notes as they are now, with what is typed in an open one; one that cannot be read is left out.
    private func textsToCopy(of notes: [VaultPath], from store: VaultStore) async -> [(path: VaultPath, text: String)] {
        var texts: [(path: VaultPath, text: String)] = []
        var closedNotes: [VaultPath] = []
        for path in notes {
            if let session = openNoteTakingChanges(at: path) { texts.append((path, session.text)) } else { closedNotes.append(path) }
        }
        return texts + (await Self.textsOfFiles(closedNotes, in: store))
    }

    /// The texts of note files. Those on this device are read under one file coordination, which must not wait for downloads.
    @concurrent nonisolated private static func textsOfFiles(_ notes: [VaultPath], in store: VaultStore) async -> [(path: VaultPath, text: String)] {
        let maximumBytes = FileRecoveryStore.maximumSnapshotBytes
        let notesInTheCloud = notes.filter { path in store.isOnlyInTheCloud(path) }
        let notesHere = notes.filter { path in !notesInTheCloud.contains(path) }
        func text(of snapshot: FileSnapshot?) -> String? { snapshot.flatMap { snapshot in String(data: snapshot.data, encoding: .utf8) } }
        // Too large or unreadable: no copy.
        let textsHere = zip(notesHere, await store.readTogether(notesHere, maximumBytes: maximumBytes)).compactMap { path, reading in
            text(of: try? reading.get()).map { text in (path: path, text: text) }
        }
        return await withTaskGroup(of: (path: VaultPath, text: String)?.self) { group in
            for path in notesInTheCloud {
                group.addTask { text(of: try? await store.read(path, maximumBytes: maximumBytes)).map { text in (path, text) } } // Not downloaded: no copy.
            }
            return await group.reduce(into: textsHere) { texts, downloaded in if let downloaded { texts.append(downloaded) } }
        }
    }

    /// Takes up the copies of the vault that opens, without those that have become too old.
    func useRecoveryCopiesOfCurrentVault() {
        fileRecovery = currentVaultIdentifier.flatMap { identifier in
            try? FileRecoveryStore.forVault(identifier: identifier, in: applicationFolders.applicationSupportFolder) // No copies are made then.
        }
        pruneRecoverySnapshots()
    }

    /// Removes copies older than the history length, in the background. The task ends when
    /// they are gone; nil when no vault is open.
    @discardableResult
    func pruneRecoverySnapshots() -> Task<Void, Never>? {
        guard let fileRecovery else { return nil }
        let historyLength = TimeInterval(preferences.snapshotHistoryDays * 86_400)
        return Task.detached(priority: .background) { try? fileRecovery.pruneSnapshots(olderThan: historyLength) }
    }

    /// Settings › File Recovery › History Length: keeps the new length and removes the copies
    /// it makes too old at once, not at the next time a vault opens.
    @discardableResult
    func changeSnapshotHistoryDays(_ days: Int) -> Task<Void, Never>? {
        preferences.snapshotHistoryDays = days
        return pruneRecoverySnapshots()
    }

    /// Puts a snapshot's text back: through the note's editor when it is open, so it can be
    /// undone; otherwise into the file. A deleted file is made again, whether its tab is still
    /// open or not. The version being replaced is copied first.
    func restore(_ snapshot: FileRecoveryStore.Snapshot, of copiedPath: VaultPath) async {
        guard let store, let fileRecovery else { return }
        do {
            let text: String
            do { text = try fileRecovery.text(of: snapshot) } catch CocoaError.fileReadNoSuchFile {
                throw FileRecoveryRestoreError.versionNoLongerKept(noteName: copiedPath.name)
            }
            // Restore can still be chosen in a sheet that is closing because another vault opened.
            guard try fileRecovery.snapshots(for: copiedPath).contains(snapshot) else {
                throw FileRecoveryRestoreError.versionOfAnotherVault(noteName: copiedPath.name)
            }
            // A note whose capitals changed while Graphite was closed is still that file, open or listed under its new name.
            let path = storedPath(for: copiedPath)
            let isFileGone = try await !store.fileExists(path)
            guard store === self.store else { return }
            if let session = openNoteTakingChanges(at: path) {
                session.bringWaitingTextIntoNote() // What is typed in a table's cell is part of the version replaced.
                // Undo in the note's editor brings any text back; in the reading view only a copy does.
                guard session.isEditorAttached || session.text.utf8.count <= FileRecoveryStore.maximumSnapshotBytes else {
                    throw FileRecoveryRestoreError.currentVersionCannotBeKept(noteName: path.name)
                }
                if isFileGone { try await makeFileAgain(of: session, holding: text, at: path, in: store) }
                _ = try? fileRecovery.takeSnapshot(of: session.text, for: path, minimumInterval: 0)
                let length = (session.text as NSString).length
                session.apply(MarkdownTextEdit(range: NSRange(location: 0, length: length), replacement: text, selectionAfter: NSRange(location: 0, length: 0)))
                // Another window's editor may apply it later than this one opens the note.
                if isFileGone || openMarkdownSession(at: path) !== session { try await session.save() }
                guard store === self.store else { return }
                if isFileGone { await showRestoredFile(path, in: store) } else { await open(path) }
                return
            }
            if !isFileGone {
                try await replaceTextOfClosedNote(at: path, with: text, in: store, keepingCurrentVersionIn: fileRecovery)
            } else {
                try await store.createDirectory(path.parent)
                _ = try await store.save(Data(text.utf8), at: path, expecting: .absent)
            }
            guard store === self.store else { return } // Another vault opened meanwhile, with its own note of that name.
            if isFileGone { return await showRestoredFile(path, in: store) }
            await filesSavedOutsideEditors([path]).value
            await open(path)
        } catch { errorMessage.report(error) }
    }

    /// Lists, indexes and opens a file just made again, under the spelling its folder has now: a copy may name the folder with
    /// the capitals it had before, and the note was listed and found twice then.
    private func showRestoredFile(_ copiedPath: VaultPath, in store: VaultStore) async {
        let path = storedPath(for: copiedPath)
        refreshIndex(for: [path])
        await showInListings(path)
        guard store === self.store else { return }
        await open(path)
    }

    /// Makes the file of a note whose tab outlived it, before the restored text goes into the tab: a save of that text
    /// expects the version deleted, and one of a text the tab already shows writes nothing.
    private func makeFileAgain(of session: MarkdownSession, holding text: String, at path: VaultPath, in store: VaultStore) async throws {
        // One begun a moment ago is refused, the file being gone, and would report that after the file is back.
        _ = try? await session.activeSave?.value // It fails as told above; its text is still the tab's.
        try await store.createDirectory(path.parent)
        let bytes = NoteTextEncoding.encode(text, hasByteOrderMark: session.hasByteOrderMark)
        session.takeRecreatedFile(holding: text, revision: try await store.save(bytes, at: path, expecting: .absent))
    }

    /// Writes the restored text over a note that is not open, once the version it replaces is copied.
    private func replaceTextOfClosedNote(at path: VaultPath, with text: String, in store: VaultStore,
                                         keepingCurrentVersionIn fileRecovery: FileRecoveryStore) async throws {
        let current = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
        // The person was told the current version is kept, and a closed note has no Undo: without the copy it stays.
        guard let currentVersion = NoteTextEncoding.decode(current.data),
              currentVersion.text.utf8.count <= FileRecoveryStore.maximumSnapshotBytes else {
            throw FileRecoveryRestoreError.currentVersionCannotBeKept(noteName: path.name)
        }
        try fileRecovery.takeSnapshot(of: currentVersion.text, for: path, minimumInterval: 0)
        _ = try await store.save(NoteTextEncoding.encode(text, hasByteOrderMark: currentVersion.hasByteOrderMark), at: path,
                                 expecting: .revision(current.revision))
    }
}
