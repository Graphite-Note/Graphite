/**
 * File: WorkspaceRecovery.swift
 * -----------------------------
 * Layer: UI
 * Description: File recovery for the open vault: copies of notes taken before they are replaced or deleted, and kept outside the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 02/11/2026
 */

import Foundation
import GraphiteCore

/// Why an earlier version was not put back, or a link's text not put in place of a note's.
enum FileRecoveryRestoreError: Error, LocalizedError, Equatable {
    /// The note's text now is too large for a snapshot, or not text in UTF-8.
    case currentVersionCannotBeKept(noteName: String)
    /// The version was listed for the vault this window showed before.
    case versionOfAnotherVault(noteName: String)
    /// A link asks to replace the text of a closed note, of which no copy can be kept.
    case linkReplacesTextThatCannotBeKept(noteName: String)

    var errorDescription: String? {
        switch self {
        case .currentVersionCannotBeKept(let noteName):
            "“\(noteName)” was not replaced: File Recovery can't keep its current version, which is over 2 MB or isn't text in UTF-8. "
                + "Copy the earlier version's text instead."
        case .versionOfAnotherVault(let noteName):
            "“\(noteName)” was not restored: another vault was opened. Open the note's vault and restore it there."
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
            Task.detached(priority: .utility) {
                _ = try? fileRecovery.takeSnapshot(of: replacedText, for: path, minimumInterval: interval)
            }
        }
    }

    /// Copies notes about to be deleted, whatever the interval, since the deletion may be permanent.
    /// - Returns: How many notes were left without a copy because the folder holds too many.
    @discardableResult
    func snapshotBeforeDeleting(_ paths: [VaultPath]) async -> Int {
        guard preferences.isEnabled(.fileRecovery), let fileRecovery, let store else { return 0 }
        // Notes only: pictures and PDFs in the folder must not use up the limit.
        let notes = paths.filter { path in DocumentKind(path: path) == .markdown }.sorted()
        for path in notes.prefix(Self.maximumNotesCopiedBeforeDeletion) {
            let text: String?
            if let session = openNoteTakingChanges(at: path) { text = session.text }
            else { text = (try? await store.read(path, maximumBytes: FileRecoveryStore.maximumSnapshotBytes)).flatMap { snapshot in String(data: snapshot.data, encoding: .utf8) } }
            guard let text else { continue }
            _ = try? await Task.detached(priority: .userInitiated) { try fileRecovery.takeSnapshot(of: text, for: path, minimumInterval: 0) }.value
        }
        return max(notes.count - Self.maximumNotesCopiedBeforeDeletion, 0)
    }

    static var maximumNotesCopiedBeforeDeletion: Int { 500 }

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
    /// undone; otherwise into the file, which is created again if it was deleted. The
    /// version being replaced is copied first.
    func restore(_ snapshot: FileRecoveryStore.Snapshot, of path: VaultPath) async {
        guard let store, let fileRecovery else { return }
        do {
            let text = try fileRecovery.text(of: snapshot)
            // Restore can still be chosen in a sheet that is closing because another vault opened.
            guard try fileRecovery.snapshots(for: path).contains(snapshot) else {
                throw FileRecoveryRestoreError.versionOfAnotherVault(noteName: path.name)
            }
            if let session = openNoteTakingChanges(at: path) {
                _ = try? fileRecovery.takeSnapshot(of: session.text, for: path, minimumInterval: 0)
                let length = (session.text as NSString).length
                session.apply(MarkdownTextEdit(range: NSRange(location: 0, length: length), replacement: text, selectionAfter: NSRange(location: 0, length: 0)))
                // Another window's editor may apply it later than this one opens the note.
                if openMarkdownSession(at: path) !== session { try await session.save() }
                await open(path)
                return
            }
            if try await store.fileExists(path) {
                let current = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
                let currentVersion = NoteTextEncoding.decode(current.data)
                // The person was told the current version is kept, and a closed note has no Undo: without the copy it stays.
                guard let currentVersion, currentVersion.text.utf8.count <= FileRecoveryStore.maximumSnapshotBytes else {
                    throw FileRecoveryRestoreError.currentVersionCannotBeKept(noteName: path.name)
                }
                try fileRecovery.takeSnapshot(of: currentVersion.text, for: path, minimumInterval: 0)
                _ = try await store.save(NoteTextEncoding.encode(text, hasByteOrderMark: currentVersion.hasByteOrderMark), at: path,
                                         expecting: .revision(current.revision))
            } else {
                try await store.createDirectory(path.parent)
                _ = try await store.save(Data(text.utf8), at: path, expecting: .absent)
                await showInListings(path)
            }
            guard store === self.store else { return } // Another vault opened meanwhile, with its own note of that name.
            refreshIndex(for: [path])
            await open(path)
        } catch { errorMessage.report(error) }
    }
}
