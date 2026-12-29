/**
 * File: WorkspaceRecordedWriting.swift
 * ------------------------------------
 * Layer: UI
 * Description: Ink written on PDFs and drawings while Graphite records plays back with the recording: the window that
 *              records is told of the files written on in every window, and they name the recording once it is in the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import AVFoundation
import Foundation
import GraphiteApple
import GraphiteCore

/// What a window does for writing recorded in any of the process's windows. Its workspace sets it.
struct RecordedWritingCommands {
    /// The pages of the PDF at `location` were written on, in whichever window.
    let pdfWasWrittenOn: @MainActor (_ location: URL) -> Void
    /// Whether this window records and the PDF at `location` is in the recording's vault.
    let isRecording: @MainActor (_ location: URL) -> Bool
    /// A file or folder was moved or renamed in Graphite, in whichever window.
    let itemWasMoved: @MainActor (_ oldLocation: URL, _ newLocation: URL) -> Void
    /// The window's sessions of the PDF at `location`, in its tabs and embedded in its notes.
    let sessions: @MainActor (_ location: URL) -> [PDFSession]
    /// The drawing at `location` was written on, or saved, in whichever window.
    let drawingWasWrittenOn: @MainActor (_ location: URL) -> Void
    /// The drawing in the window's editor, when the window has the vault at `vaultRoot` open.
    let openDrawing: @MainActor (_ vaultRoot: URL) -> OpenDrawing?
}

extension WorkspaceModel {
    var recordedWritingCommands: RecordedWritingCommands {
        RecordedWritingCommands(pdfWasWrittenOn: { [weak self] location in
            guard let self else { return }
            recording.noteWriting(onPDFAt: location) { self.pathInRecordingsVault(of: location) }
        }, isRecording: { [weak self] location in
            guard let self else { return false }
            return recording.state.isActive && pathInRecordingsVault(of: location) != nil
        }, itemWasMoved: { [weak self] oldLocation, newLocation in
            guard let self, recordingOrigin.vault != nil, let oldPath = pathInRecordingsVault(of: oldLocation),
                  let newPath = pathInRecordingsVault(of: newLocation) else { return }
            recording.followMove(from: oldPath, to: newPath)
        }, sessions: { [weak self] location in
            guard let self else { return [] }
            let path = Self.comparablePath(of: location)
            let inTabs = tabDocuments.values.compactMap(\.pdfSession).filter { session in Self.comparablePath(of: session.location) == path }
            return inTabs + embeddedPDFSessions.sessions(inside: location)
        }, drawingWasWrittenOn: { [weak self] location in
            guard let self else { return }
            recording.noteWriting(onDrawingAt: location) { self.pathInRecordingsVault(of: location) }
        }, openDrawing: { [weak self] vaultRoot in self?.openDrawing(inVaultAt: vaultRoot) })
    }

    private func pathInRecordingsVault(of location: URL) -> VaultPath? {
        recordingOrigin.vault.flatMap { vault in Self.vaultPath(for: location, root: vault.access.root) }
    }

    /// Tells and asks the window that records, this one or another: a recording belongs to one window, writing to any.
    var pdfWritingFollower: PDFWritingFollower {
        let openWindows = processServices.openWindows
        return PDFWritingFollower(inkWasWritten: { location in
            for window in openWindows.all { window.recordedWriting?.pdfWasWrittenOn(location) }
        }, isRecorded: { location in
            openWindows.all.contains { window in window.recordedWriting?.isRecording(location) == true }
        })
    }

    func recordingsFollowMove(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let root = folderAccess?.root, let oldLocation = try? oldPath.url(in: root), // A path without a place on disk is no file's.
              let newLocation = try? newPath.url(in: root) else { return } // As above.
        for window in processServices.openWindows.all { window.recordedWriting?.itemWasMoved(oldLocation, newLocation) }
    }

    // MARK: Once the recording is saved

    /// Names the recording at `location` on every page and drawing written on while it was made. What they hold now decides:
    /// ink taken back by Undo names nothing. What could not be done is told in the window.
    /// - Parameters:
    ///   - manifest: What was known of the recording when it was saved.
    ///   - vaultRoot: The vault the recording and the files written on are in.
    ///   - waitsForDownloads: Whether a file only iCloud has is waited for, as after a crash; when a recording stops, the
    ///     window that closes and the shortcut that stopped it wait for this.
    func linkWriting(recordedIn location: URL, manifest: RecordingRecoveryManifest?, vaultRoot: URL, waitsForDownloads: Bool = false) async {
        // A drawing in an editor may have been written on without a file to its name yet.
        let openDrawings = openDrawingsInEveryWindow(ofVaultAt: vaultRoot)
        let writtenPDFPaths = manifest?.writtenPDFPaths ?? [], writtenDrawingPaths = manifest?.writtenDrawingPaths ?? []
        guard let stretches = manifest?.stretches, !writtenPDFPaths.isEmpty || !writtenDrawingPaths.isEmpty || !openDrawings.isEmpty,
              let recordingPath = Self.vaultPath(for: location, root: vaultRoot),
              let address = SectionLink(filePath: recordingPath).openingURL(inVaultNamed: vaultRoot.lastPathComponent)?.absoluteString else {
            return
        }
        guard let lengthSeconds = await EmbeddedAudioPlayer.playableDuration(of: AVURLAsset(url: location)),
              let recording = stretches.inkRecording(address: address, lengthSeconds: lengthSeconds) else {
            errorMessage = "The length of “\(location.lastPathComponent)” could not be read, so what was written meanwhile does not replay with it."
            return
        }
        let drawings = await linkDrawings(at: writtenDrawingPaths, openDrawings: openDrawings, to: recording, vaultRoot: vaultRoot,
                                          waitsForDownloads: waitsForDownloads)
        var problems = drawings.problems
        var filesWritten = drawings.written
        for writtenPath in writtenPDFPaths {
            guard let path = try? VaultPath(writtenPath), // Written by Graphite: only a damaged manifest has none.
                  let pdf = try? path.url(in: vaultRoot), // As above.
                  FileManager.default.fileExists(atPath: pdf.path) else { continue } // Deleted since, or moved by another app.
            do {
                if waitsForDownloads { await EmbeddedMediaDownload.makeLocal(pdf) }
                if try await linkWriting(inPDFAt: pdf, to: recording) { filesWritten.append(path) }
            } catch {
                var reason: String?
                reason.report(error)
                if let reason { problems.append("What was written on “\(path.name)” does not replay with the recording: \(reason)") }
            }
        }
        if vaultRoot == folderAccess?.root, !filesWritten.isEmpty {
            refreshIndex(for: filesWritten)
            for path in filesWritten { embeddedFileChanges.recordSave(of: path) }
            await readAgainRelinkedPDFs(filesWritten)
        }
        if !problems.isEmpty { errorMessage = problems.joined(separator: "\n") }
    }

    /// Through a session that has the PDF open, which keeps the ink it has not saved yet, else in the file.
    /// - Returns: Whether the file was written outside a session.
    private func linkWriting(inPDFAt location: URL, to recording: InkRecording) async throws -> Bool {
        if let session = await sessionToLink(at: location) {
            try await session.linkWriting(to: recording)
            return false
        }
        guard !EmbeddedMediaDownload.isNotDownloaded(location) else { throw RecordedWritingError.onlyInICloud }
        return try await PDFFileService(writer: store?.writer ?? AtomicFileWriter()).linkWriting(inPDFAt: location, to: recording)
    }

    /// The session with unsaved ink, else one that has the file as it is. A session behind the file, as while another
    /// window's save reaches it, would only meet a conflict: the file is written then, and the session reads it.
    private func sessionToLink(at location: URL) async -> PDFSession? {
        let sessions = processServices.openWindows.all.flatMap { window in window.recordedWriting?.sessions(location) ?? [] }
        if let unsaved = sessions.first(where: { session in session.hasUnsavedChanges || session.isSaving }) { return unsaved }
        for session in sessions where !session.isProtected {
            let hasChanged = try? await session.hasChangedExternally() // A file that cannot be compared: the other route says why.
            if hasChanged == false { return session }
        }
        return nil
    }
}
