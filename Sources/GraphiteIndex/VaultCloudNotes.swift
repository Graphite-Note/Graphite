/**
 * File: VaultCloudNotes.swift
 * ---------------------------
 * Layer: Index
 * Description: Notes the index found in the cloud: asking iCloud to download them, and reading each into the index once it
 *              is on this device, so bases, search and backlinks know a note without it being opened first; and the bases
 *              in the cloud, asked for so that a note showing one does not wait for its download.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Most notes one pass asks iCloud for. A note's text is small; a pass after the next scan asks for the rest.
    public static let maximumCloudNotesPerPass = 5_000
    /// Most bases one pass looks at. A vault has a few dozen.
    public static let maximumCloudBasesPerPass = 500
    /// Notes that arrived together are read into the index this many at a time. A save or a search takes its turn between two parts:
    /// 5,000 notes read as one kept a save waiting for 14 to 18 seconds.
    static let maximumArrivedNotesReadAtOnce = 100

    /// Markdown notes the index found in the cloud and could not read, at most `limit`, in path order. Only notes: a PDF,
    /// a picture or a canvas stays in the cloud until it is opened.
    public nonisolated func notesInTheCloud(limit: Int = VaultIndex.maximumCloudNotesPerPass) async throws -> [VaultPath] {
        try await readOnAReader { database in
            try String.fetchAll(database, sql: Self.notesInTheCloudQuery,
                                arguments: [IndexedContentState.notDownloaded.rawValue, Self.maximumIndexedNoteBytes, max(limit, 0)])
                .compactMap { path in try? VaultPath(path) } // A stored path is valid; one that is not names no note.
        }
    }

    /// Bases that are only in the cloud, in path order. The index does not read a base's text, so it is the file itself
    /// that tells; asking it downloads nothing.
    public nonisolated func basesInTheCloud(root: URL) async throws -> [VaultPath] {
        let paths = try await readOnAReader { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE path LIKE '%.base' AND size <= ? ORDER BY path LIMIT ?",
                                arguments: [BaseDefinition.maximumSourceBytes, Self.maximumCloudBasesPerPass])
        }
        return paths.compactMap { path in try? VaultPath(path) }.filter { base in // A stored path is valid; one that is not names no base.
            guard let location = try? base.url(in: root) else { return false } // Outside the vault: not the vault's base.
            return cloudFileStatus.isDatalessPlaceholder(location)
        }
    }

    /// Asks the file provider to download these notes or bases, without waiting for any of them.
    public nonisolated func requestDownloads(of files: [VaultPath], root: URL) {
        for file in files {
            guard let location = try? file.url(in: root) else { continue } // Outside the vault: not the vault's file.
            cloudFileStatus.requestDownload(location)
        }
    }

    /// `requestDownloads(of:root:)` away from the caller's actor, as each file is a call to the file provider. It stops between two
    /// files once the task is cancelled.
    /// - Returns: The files asked for.
    @concurrent
    public nonisolated func requestDownloadsUntilCancelled(of files: [VaultPath], root: URL) async -> [VaultPath] {
        var askedFor: [VaultPath] = []
        for file in files {
            if Task.isCancelled { break }
            requestDownloads(of: [file], root: root)
            askedFor.append(file)
        }
        return askedFor
    }

    /// Reads into the index the notes among `notes` that are now on this device, as a refresh reads them.
    ///
    /// The look at each note runs beside the index, which a save, a search or a scan would otherwise wait for: only what arrived is
    /// read by the index itself, in parts, so that a save waits for one part at most. The mark of a note without its text comes
    /// first. While it is there, the file provider, which can take tens of milliseconds to answer for one file, is not asked. A note
    /// without the mark, such as an empty one, is still asked about.
    /// - Parameter shownVersion: What the asking window has shown: another window on the vault may have read them first.
    /// - Returns: The notes read, and what changed since `shownVersion`, with the version it leads to; nil when none had arrived.
    @concurrent
    public nonisolated func readNotesNowOnThisDevice(_ notes: [VaultPath], root: URL, since shownVersion: IndexFactsVersion = IndexFactsVersion())
        async throws -> (notes: [VaultPath], change: IndexRefreshChange, version: IndexFactsVersion)? {
        let arrivedNotes = try notes.filter { note in
            try Task.checkCancellation() // A newer look, or a closed vault, ends this one between two notes.
            guard let location = try? note.url(in: root) else { return false } // Outside the vault: never read here.
            // A deleted note has no mark and is not in the cloud: it counts as arrived, and the refresh takes it out of the index.
            return !cloudFileStatus.isDatalessPlaceholder(location) && !cloudFileStatus.isNotDownloaded(location)
        }
        guard !arrivedNotes.isEmpty else { return nil }
        var readNotes: [VaultPath] = []
        var latest = (change: IndexRefreshChange(changedStructure: false, changedNames: false), version: shownVersion)
        for firstNote in stride(from: 0, to: arrivedNotes.count, by: Self.maximumArrivedNotesReadAtOnce) {
            // What was read is no longer in the cloud for the next look, so this one reports it, however it ends.
            if Task.isCancelled, !readNotes.isEmpty { break }
            let part = Array(arrivedNotes[firstNote..<min(firstNote + Self.maximumArrivedNotesReadAtOnce, arrivedNotes.count)])
            do { latest = try await refreshReportingChange(paths: part, root: root, since: shownVersion) } catch {
                guard !readNotes.isEmpty else { throw error }
                break // The notes left are still in the cloud for the index: the next look reads them.
            }
            readNotes.append(contentsOf: part)
        }
        return (readNotes, latest.change, latest.version)
    }
}
