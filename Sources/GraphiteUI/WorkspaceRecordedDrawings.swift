/**
 * File: WorkspaceRecordedDrawings.swift
 * -------------------------------------
 * Layer: UI
 * Description: Drawings written on while Graphite records name the recording once it is in the vault, in their files and in
 *              open editors, and keep naming it when it moves.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// The drawing a window has in its editor.
@MainActor
struct OpenDrawing {
    /// The file it was opened from; nil for a new drawing.
    let openedLocation: URL?
    let recordedWriting: DrawingRecordedWriting

    /// Its file; nil for a drawing that has none yet.
    var location: URL? { openedLocation ?? recordedWriting.savedLocation }
}

extension WorkspaceModel {
    /// The drawing in this window's editor, when its vault is the one at `vaultRoot`.
    func openDrawing(inVaultAt vaultRoot: URL) -> OpenDrawing? {
        guard let request = drawingBeingEdited.request, let root = folderAccess?.root,
              Self.comparablePath(of: root) == Self.comparablePath(of: vaultRoot) else {
            return nil
        }
        guard case .existingDrawing(_, let location, _) = request.target else { return OpenDrawing(openedLocation: nil, recordedWriting: request.recordedWriting) }
        return OpenDrawing(openedLocation: location, recordedWriting: request.recordedWriting)
    }

    /// The drawings in the editors of every window on the vault.
    func openDrawingsInEveryWindow(ofVaultAt vaultRoot: URL) -> [OpenDrawing] {
        processServices.openWindows.all.compactMap { window in window.recordedWriting?.openDrawing(vaultRoot) }
    }

    /// Tells the window that records, this one or another, as for a PDF.
    func drawingWasWrittenOn(at location: URL) {
        for window in processServices.openWindows.all { window.recordedWriting?.drawingWasWrittenOn(location) }
    }

    // MARK: Once the recording is saved

    /// Names `recording` in the file of each drawing at `writtenPaths` that has a stroke written during it, and gives it to
    /// the drawings in the editors, whose ink may be in no file yet.
    /// - Parameter openDrawings: The drawings that were in the editors when the recording was saved.
    func linkDrawings(at writtenPaths: [String], openDrawings: [OpenDrawing], to recording: InkRecording, vaultRoot: URL,
                      waitsForDownloads: Bool) async -> (written: [VaultPath], problems: [String]) {
        for drawing in openDrawings { drawing.recordedWriting.add(recording) }
        // One saved since, whose editor may have closed before it was given the recording.
        let savedPaths = openDrawings.compactMap { drawing in drawing.recordedWriting.savedLocation.flatMap { location in Self.vaultPath(for: location, root: vaultRoot) } }
        let drawingPaths = Set(writtenPaths.compactMap { path in try? VaultPath(path) } + savedPaths).sorted() // Written by Graphite: only a damaged manifest has none.
        let service = DrawingRecordingService(writer: store?.writer ?? AtomicFileWriter())
        let outcome = await rewriteDrawings(at: drawingPaths, vaultRoot: vaultRoot) { location in
            if waitsForDownloads { await EmbeddedMediaDownload.makeLocal(location) }
            guard !EmbeddedMediaDownload.isNotDownloaded(location) else { throw DrawingRecordingError.onlyInICloud }
            return try await service.linkWriting(inDrawingAt: location, to: recording)
        }
        // Again, for a drawing opened meanwhile from the file as it was.
        for drawing in openDrawingsInEveryWindow(ofVaultAt: vaultRoot) { drawing.recordedWriting.add(recording) }
        return (outcome.written, outcome.problems.map { problem in
            "What was written on “\(problem.path.name)” does not replay with the recording: \(problem.reason)"
        })
    }

    // MARK: When a recording moves

    /// Gives the recordings these drawings name their new addresses, in the files, and in the editors of every window.
    func relinkRecordings(ofDrawings drawings: Set<VaultPath>, after moves: [VaultPath: VaultPath]) async -> (written: [VaultPath], problems: [String]) {
        guard let root = folderAccess?.root, let store else { return ([], []) }
        let rewrite: @Sendable (String) -> String? = { address in SectionLink.address(address, following: moves) }
        for drawing in openDrawingsInEveryWindow(ofVaultAt: root) { drawing.recordedWriting.rewriteAddresses(with: rewrite) }
        let service = DrawingRecordingService(writer: store.writer)
        let outcome = await rewriteDrawings(at: drawings.sorted().map { drawing in moves[drawing] ?? drawing }, vaultRoot: root) { location in
            try await service.rewriteRecordingAddresses(inDrawingAt: location, with: rewrite)
        }
        return (outcome.written, outcome.problems.map { problem in
            "The recordings of “\(problem.path.name)” could not be given their new place: \(problem.reason)"
        })
    }

    /// Changes the recordings of each drawing's file, and tells the editors that have it open which version it is now.
    private func rewriteDrawings(at paths: [VaultPath], vaultRoot: URL,
                                 with rewrite: (URL) async throws -> RewrittenDrawing?) async -> (written: [VaultPath], problems: [(path: VaultPath, reason: String)]) {
        var written: [VaultPath] = []
        var problems: [(path: VaultPath, reason: String)] = []
        for path in paths {
            guard let location = try? path.url(in: vaultRoot), // As above: a path of the vault.
                  FileManager.default.fileExists(atPath: location.path) else { continue } // Deleted since, or moved by another app.
            do {
                guard let rewritten = try await rewrite(location) else { continue }
                written.append(path)
                let comparablePath = Self.comparablePath(of: location)
                for drawing in openDrawingsInEveryWindow(ofVaultAt: vaultRoot) where drawing.location.map(Self.comparablePath) == comparablePath {
                    drawing.recordedWriting.fileWasRewritten(rewritten)
                }
            } catch {
                var reason: String?
                reason.report(error)
                if let reason { problems.append((path, reason)) }
            }
        }
        return (written, problems)
    }

    // MARK: Saving a drawing

    #if canImport(UIKit)
    /// Saves a drawing's file, which names the recordings its strokes were written during.
    /// - Parameter openedRevision: The version the editor opened; nil for a new file.
    func saveDrawingFile(_ content: DrawingContent, format: DrawingFormat, to location: URL, replacing openedRevision: FileRevision?,
                         for request: DrawingEditorRequest, service: DrawingFileService) async throws {
        let recordedWriting = request.recordedWriting
        func expectation() -> WriteExpectation { openedRevision.map { revision in .revision(recordedWriting.currentRevision(of: revision)) } ?? .absent }
        let expectedRevision = openedRevision.map(recordedWriting.currentRevision)
        do {
            _ = try await service.save(content, format: format, to: location, expecting: expectation())
        } catch GraphiteError.conflict where openedRevision.map(recordedWriting.currentRevision) != expectedRevision {
            // The file was given a recording while this one was encoded.
            _ = try await service.save(content, format: format, to: location, expecting: expectation())
        }
        recordedWriting.savedLocation = location
        // For a recording under way, and for one a crash left, which this drawing's ink may have been written during.
        drawingWasWrittenOn(at: location)
        if request.isRecoveredDraft { noteDrawingForUnfinishedRecordings(at: location) }
        // A recording saved while this was encoded came too late for what was saved.
        let service = DrawingRecordingService(writer: store?.writer ?? AtomicFileWriter())
        for recording in recordedWriting.recordings where !content.inkRecordings.contains(recording) {
            do { _ = try await service.linkWriting(inDrawingAt: location, to: recording) } catch { errorMessage.report(error) }
        }
    }

    /// The app was ended with the drawing and a recording open: the recording, still to be recovered, may not know the
    /// drawing, which had no file.
    private func noteDrawingForUnfinishedRecordings(at location: URL) {
        guard let path = vaultPath(for: location)?.rawValue else { return }
        for unfinished in recording.unfinishedRecordings() {
            guard var manifest = unfinished.manifest, manifest.vaultIdentifier == currentVaultIdentifier, manifest.stretches != nil,
                  manifest.writtenDrawingPaths?.contains(path) != true else { continue }
            manifest.writtenDrawingPaths = (manifest.writtenDrawingPaths ?? []) + [path]
            do { try RecordingRecoveryFolder.rewrite(manifest, for: unfinished.mediaLocation) } catch { errorMessage.report(error) }
        }
    }
    #endif
}
