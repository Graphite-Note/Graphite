/**
 * File: WorkspaceCloudNotes.swift
 * -------------------------------
 * Layer: UI
 * Description: After a scan, the notes the index found in the cloud are downloaded and read into the index as they
 *              arrive, so a base shows a note made on another device without the note being opened first.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// How long to wait before each look at which asked-for notes arrived: soon for a few notes, then less often, about
    /// six minutes in all. Notes still in the cloud after that are asked for again after the next scan.
    static let cloudNoteChecks: [Duration] = [.seconds(2), .seconds(5), .seconds(10), .seconds(20), .seconds(40), .seconds(60), .seconds(120), .seconds(120)]

    /// Asks iCloud for the notes the index could not read because they were in the cloud, and reads each into the index
    /// once it is on this device, recording one index change per look, so open bases, search and backlinks follow. A
    /// note's text is small, so only Markdown notes are asked for: PDFs, pictures and canvases stay in the cloud. So are the
    /// bases, while they are on: a note that shows one waited for its download with an empty box. What the bases on this
    /// device say is remembered, to be shown while iCloud has one of them.
    ///
    /// The asking runs away from the main actor, and after a change only for what was not asked for since the last scan:
    /// while a vault downloads, changes come every two seconds, and each asked again for all of up to 5,000 notes there.
    /// - Parameter asksAgain: After a scan, which asks once more for all of them, as iCloud can drop a request.
    func startReadingNotesInTheCloud(asksAgain: Bool) {
        guard let index, let root = folderAccess?.root else { return }
        cloudNoteReading?.cancel()
        if asksAgain { filesAskedOfTheCloud = [] }
        let showsBases = preferences.isEnabled(.bases)
        cloudNoteReading = Task(priority: .utility) { [weak self, clock] in
            var basesInTheCloud: [VaultPath] = []
            if showsBases, let bases = try? await index.basesInTheCloud(root: root) { // Unreadable index: the next scan asks again.
                basesInTheCloud = bases
                await self?.requestDownloadsNotAskedForYet(of: bases, root: root)
            }
            if showsBases { try? await index.rememberBasesOnThisDevice(root: root) } // Not remembered now: the next pass tries again.
            let notesInTheCloud = try? await index.notesInTheCloud() // Unreadable index: the next scan asks again.
            // One that arrived, and is later taken off this device again, is asked for again.
            if let notesInTheCloud, self?.index === index { self?.filesAskedOfTheCloud.formIntersection(basesInTheCloud + notesInTheCloud) }
            guard var waitingNotes = notesInTheCloud, !waitingNotes.isEmpty else { return }
            await self?.requestDownloadsNotAskedForYet(of: waitingNotes, root: root)
            for wait in Self.cloudNoteChecks {
                do { try await clock.sleep(for: wait) } catch { return } // Cancelled: a newer pass or a closed vault.
                guard let self, self.index === index else { return }
                let shownVersion = shownIndexFactsVersion
                let arrival = try? await index.readNotesNowOnThisDevice(waitingNotes, root: root, since: shownVersion) // A failed read: look again later.
                guard let arrival else { continue } // None arrived yet.
                guard self.index === index else { return }
                shownIndexFactsVersion = shownIndexFactsVersion.merged(with: arrival.version)
                let arrivedNotes = Set(arrival.notes)
                lastIndexChange = BaseContentChange(version: indexVersion + 1, paths: arrivedNotes)
                recordIndexChange(paths: arrivedNotes, changedStructure: arrival.change.changedStructure, changedNames: arrival.change.changedNames)
                waitingNotes.removeAll { note in arrivedNotes.contains(note) }
                if waitingNotes.isEmpty { return }
            }
        }
    }

    /// Asks for those of `files` not asked for since the last scan, and remembers them once they were.
    private func requestDownloadsNotAskedForYet(of files: [VaultPath], root: URL) async {
        guard let index else { return }
        let askedFor = await index.requestDownloadsUntilCancelled(of: files.filter { file in !filesAskedOfTheCloud.contains(file) }, root: root)
        // Another vault's files are none of this one's.
        if self.index === index { filesAskedOfTheCloud.formUnion(askedFor) }
    }
}
