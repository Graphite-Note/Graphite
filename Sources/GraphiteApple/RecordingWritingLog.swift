/**
 * File: RecordingWritingLog.swift
 * -------------------------------
 * Layer: Apple
 * Description: What a recording under way needs to be replayed with the writing made during it: the stretches of the
 *              clock it took and the PDFs and drawings written on, kept in its recovery manifest once known.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// Follows one recording at a time, from its start until it is in the vault or discarded.
///
/// The manifest beside the recording is written again at each change, away from the main actor, so a recording Graphite did
/// not finish is replayed too once it is recovered.
@MainActor
final class RecordingWritingLog {
    private var underway: (manifest: RecordingRecoveryManifest, mediaLocation: URL)?
    /// The PDFs and drawings asked about already: a page is written on many times a minute.
    private var notedLocations: Set<URL> = []
    private var lastWrite: Task<Void, Never>?
    /// The clock PencilKit dates strokes by. Tests replace it.
    var currentDate: () -> Date = { .now }

    /// A recording whose manifest was written when it started; nil for one that has none.
    func begin(_ manifest: RecordingRecoveryManifest?, at mediaLocation: URL) {
        underway = manifest.map { manifest in (manifest, mediaLocation) }
        notedLocations = []
    }

    /// - Parameter fileSeconds: The place in the recording's file at the change.
    func stateChanged(from oldState: RecordingState, to newState: RecordingState, fileSeconds: Double) {
        guard oldState != newState, oldState == .recording || newState == .recording, let manifest = underway?.manifest else { return }
        var stretches = manifest.stretches ?? RecordingStretches()
        if newState == .recording {
            stretches.begin(at: currentDate(), fileSeconds: fileSeconds)
        } else {
            stretches.end(at: currentDate(), fileSeconds: fileSeconds)
        }
        underway?.manifest.stretches = stretches
        writeManifest()
    }

    /// The pages of the PDF at `location` were written on. Writing in a pause counts too: it is shown at the pause's place.
    /// - Parameter path: The PDF's place in the recording's vault, asked once for each PDF; nil for one outside it.
    func noteWriting(onPDFAt location: URL, path: () -> VaultPath?) {
        noteWriting(at: location, path: path, in: \.writtenPDFPaths)
    }

    /// The drawing at `location` was written on, or saved with new writing, as a PDF was.
    func noteWriting(onDrawingAt location: URL, path: () -> VaultPath?) {
        noteWriting(at: location, path: path, in: \.writtenDrawingPaths)
    }

    private func noteWriting(at location: URL, path: () -> VaultPath?, in list: WritableKeyPath<RecordingRecoveryManifest, [String]?>) {
        guard let manifest = underway?.manifest, notedLocations.insert(location).inserted, let path = path()?.rawValue else { return }
        let writtenPaths = manifest[keyPath: list] ?? []
        guard !writtenPaths.contains(path) else { return }
        underway?.manifest[keyPath: list] = writtenPaths + [path]
        writeManifest()
    }

    /// A file or folder of the recording's vault was moved or renamed in Graphite.
    func followMove(from oldPath: VaultPath, to newPath: VaultPath) {
        // Another file can take the place that is free now.
        notedLocations = []
        guard let manifest = underway?.manifest else { return }
        var movedManifest = manifest
        for list in [\RecordingRecoveryManifest.writtenPDFPaths, \.writtenDrawingPaths] {
            movedManifest[keyPath: list] = manifest[keyPath: list]?.map { writtenPath in
                (try? VaultPath(writtenPath).replacingPrefix(oldPath, with: newPath).rawValue) ?? writtenPath // No place: not found later.
            }
        }
        guard movedManifest != manifest else { return }
        underway?.manifest = movedManifest
        writeManifest()
    }

    /// The recording is in the vault, or was discarded: what was known of it.
    @discardableResult
    func finish() -> RecordingRecoveryManifest? {
        defer { underway = nil; notedLocations = [] }
        return underway?.manifest
    }

    private func writeManifest() {
        guard let underway else { return }
        let earlierWrite = lastWrite
        lastWrite = Task.detached(priority: .utility) {
            await earlierWrite?.value
            // Failing leaves the one written before: at worst, a recording recovered after a crash lacks the last pause or PDF.
            try? RecordingRecoveryFolder.rewrite(underway.manifest, for: underway.mediaLocation) // As above.
        }
    }

    /// Waits until the manifest on disk is the one known here, for tests that read it.
    func waitUntilWritten() async { await lastWrite?.value }
}
