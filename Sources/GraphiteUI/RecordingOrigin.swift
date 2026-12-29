/**
 * File: RecordingOrigin.swift
 * ---------------------------
 * Layer: UI
 * Description: The note and the vault a recording was started from, and the one time a finished recording is taken in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteApple
import GraphiteCore

/// What the recording under way belongs to, from its start until it is saved: the window may show another note, or have
/// another vault open, by then.
@MainActor @Observable
final class RecordingOrigin {
    /// The note a recording was started from, so the finished file can be embedded there.
    private(set) var note: VaultPath?
    /// The vault a recording is saved into, kept accessible until the recording is saved.
    /// A recording whose saving failed can be saved again after another vault opened, and
    /// a folder from Files can be written only while its access lasts. Its identifier tells the
    /// vault again once its folder was moved.
    @ObservationIgnored private(set) var vault: (identifier: UUID?, access: FolderAccess)?

    func begin(note: VaultPath?, vaultIdentifier: UUID?, access: FolderAccess) {
        self.note = note
        vault = (vaultIdentifier, access)
    }

    /// The recording is saved, and belongs to nothing here any more.
    func end() {
        vault = nil
        note = nil
    }

    /// Whether the recording goes into the vault `identifier` names. One of a vault without an identifier is told by its path.
    func isOfVault(_ identifier: UUID?) -> Bool {
        vault?.identifier.map { ownIdentifier in ownIdentifier == identifier } ?? false
    }

    /// A lecture's note often gets its title while the lecture is recorded; the recording is still embedded in it.
    /// - Parameter vaultIdentifier: The vault the item moved in. A recording waiting to be saved may belong to one opened
    ///   before, whose note of the same name did not move.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath, inVault vaultIdentifier: UUID?) {
        guard vault?.identifier == vaultIdentifier, let note,
              let movedPath = try? note.replacingPrefix(oldPath, with: newPath) else { return } // No place for it: it keeps the path it had.
        self.note = movedPath
    }
}

/// Takes in the recording that finished last once, however often it is told of.
@MainActor
final class FinishedRecordingWork {
    /// The recording told of last, and the work of taking it in.
    private var last: (location: URL, work: Task<Void, Never>)?

    /// Runs what `begin` starts for the recording at `location`, or waits for it when it was started before.
    func once(for location: URL, begin: () -> Task<Void, Never>) async {
        if let last, last.location == location { return await last.work.value }
        let work = begin()
        last = (location, work)
        await work.value
    }
}
