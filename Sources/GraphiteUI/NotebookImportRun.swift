/**
 * File: NotebookImportRun.swift
 * -----------------------------
 * Layer: UI
 * Description: The work of one notebook import, away from the main actor: lists the chosen sources, converts the notebooks
 *              one at a time into the vault, and leaves no empty folder behind.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple
import NotebookImport

/// The work of one notebook import, away from the main actor: lists the chosen folders, then converts the notebooks
/// one at a time, each into a PDF and its recordings in the vault, never changing a source. A chosen folder becomes a
/// new folder of its name (a free one, "Courses 1" when "Courses" is taken) holding the same subfolders as the source,
/// and a chosen notebook goes into the destination folder itself. Each file takes a free name. Cancelling stops at the
/// next page: the notebook being converted leaves nothing, the ones before stay, the rest are not started. A folder the
/// run made that holds nothing when it ends (cancelled, or every notebook in it failed) is removed again.
struct NotebookImportRun: Sendable {
    /// The name of an imported notebook whose file name leaves nothing usable, such as ".goodnotes".
    static let fallbackNotebookName = "Imported Notebook"
    /// What separates the notebook's name from its recording's in a recording's file name: "Lecture 3 - Recording 1.m4a".
    static let recordingNameSeparator = " - "

    let vault: NotebookImportVault
    let conversion: NotebookConversion
    let limits: NotebookImportLimits
    /// The creation date of every imported stroke not written during a recording: when the import began.
    let strokeCreationDate: Date
    /// Where a chosen folder's notebooks go: into a new folder of its name, or, for an opened archive, whose own
    /// folder the archive import made and filled with the other files already, into the destination itself.
    var folderPlacement: NotebookImportFolderPlacement = .newFolderOfItsName

    /// A notebook to convert and the vault folder it goes into.
    private struct Item {
        let location: URL
        let format: NotebookFileFormat
        let folder: VaultPath
    }

    func run(sources: [URL], into destination: VaultPath, progress: AsyncStream<NotebookImportProgress>.Continuation) async -> NotebookImportSummary {
        var summary = NotebookImportSummary()
        let accessedSources = sources.filter { source in source.startAccessingSecurityScopedResource() }
        defer { for source in accessedSources { source.stopAccessingSecurityScopedResource() } }
        progress.yield(.listing)
        var madeFolders: [VaultPath] = []
        let items = await items(for: sources, into: destination, summary: &summary, madeFolders: &madeFolders)
        defer { removeEmptyFolders(madeFolders, holdingNotebooksOf: items) }
        var state = NotebookImportProgress(notebookCount: items.count, finishedNotebookCount: 0, currentNotebookName: nil, currentPageCount: 0,
                                           finishedPageCount: 0)
        progress.yield(state)
        for item in items {
            let name = item.location.lastPathComponent
            guard !Task.isCancelled else {
                summary.outcomes.append(NotebookImportOutcome(id: item.location, sourceName: name, result: .notStarted))
                continue
            }
            state.currentNotebookName = name
            state.currentPageCount = 0
            state.finishedPageCount = 0
            progress.yield(state)
            let result = await convert(item, progress: progress, state: state)
            if case .notStarted = result { summary.wasCancelled = true }
            summary.outcomes.append(NotebookImportOutcome(id: item.location, sourceName: name, result: result))
            state.finishedNotebookCount += 1
        }
        summary.wasCancelled = summary.wasCancelled || Task.isCancelled
        return summary
    }

    /// The notebooks of the sources, in the order chosen: a notebook as it is, a folder's notebooks in Finder's order. A
    /// folder's own vault folder is made here, so its name is held before any notebook is written.
    private func items(for sources: [URL], into destination: VaultPath, summary: inout NotebookImportSummary,
                        madeFolders: inout [VaultPath]) async -> [Item] {
        var items: [Item] = []
        for source in sources {
            if let format = NotebookFileFormat(fileExtension: source.pathExtension), !source.hasDirectoryPath {
                items.append(Item(location: source, format: format, folder: destination))
                continue
            }
            let folderName = source.lastPathComponent
            do {
                let listing = try NotebookLibraryListing.list(source)
                // Into the destination, the caller copies the other files itself.
                if folderPlacement == .newFolderOfItsName { summary.otherFileCount += listing.otherFileCount }
                guard !listing.notebooks.isEmpty else {
                    summary.foldersWithoutNotebooks.append(folderName)
                    continue
                }
                let folder: VaultPath
                switch folderPlacement {
                case .newFolderOfItsName:
                    folder = try await vault.freePath(destination, folderName, "")
                    try await vault.makeFolder(folder)
                case .intoDestination:
                    // Made for this import by its caller, which copied the other files into it.
                    folder = destination
                }
                madeFolders.append(folder)
                for notebook in listing.notebooks {
                    let notebookFolder = notebook.folderPath.isEmpty ? folder : try folder.appending(notebook.folderPath.joined(separator: "/"))
                    items.append(Item(location: notebook.location, format: notebook.format, folder: notebookFolder))
                }
            } catch {
                summary.unreadableFolders.append(folderName)
            }
        }
        return items
    }

    private func convert(_ item: Item, progress: AsyncStream<NotebookImportProgress>.Continuation,
                         state: NotebookImportProgress) async -> NotebookImportOutcome.Result {
        do {
            let notebook = try OpenedNotebook.open(item.location, format: item.format, limits: limits)
            var pageState = state
            pageState.currentPageCount = notebook.sourcePageCount
            progress.yield(pageState)
            try await vault.makeFolder(item.folder)
            let stem = NotebookImportName.pdfStem(forNotebookFileName: item.location.lastPathComponent, fallback: Self.fallbackNotebookName)
            let pdf = try await vault.freePath(item.folder, stem, "pdf")
            // The recordings first: the pages written on during one link to the file it was copied to.
            let recordingPaths = await writeRecordings(of: notebook, besidePDFNamed: pdf.stem, in: item.folder)
            let recordings = recordingPaths.sorted { first, second in first.key < second.key }.map(\.value)
            let writing: NotebookImportWriting
            do {
                writing = try conversion.writePDF(of: notebook, to: try vault.location(pdf), strokeCreationDate: strokeCreationDate,
                                                  recordingAddresses: recordingPaths.compactMapValues(vault.linkAddress)) { pagesDone in
                    pageState.finishedPageCount = pagesDone
                    progress.yield(pageState)
                }
            } catch {
                // A notebook that is not imported leaves nothing.
                for recording in recordings { removeFile(at: recording) }
                throw error
            }
            await vault.filesDidChange([pdf] + recordings)
            let report = conversion.report(of: notebook, writing: writing, copiedRecordingCount: recordings.count)
            return .imported(ImportedNotebook(pdf: pdf, recordings: recordings, report: report))
        } catch is CancellationError {
            return .notStarted
        } catch let failure as NotebookImportFailure {
            return .failed(failure)
        } catch {
            // A free name or a folder the vault could not give: nothing of this notebook was written.
            return .failed(.notWritten)
        }
    }

    /// Removes the folders this run made (`madeFolders`, and the subfolders of them that its notebooks go into) that hold
    /// nothing, the deepest first; a folder that holds anything, or that was there before, stays.
    private func removeEmptyFolders(_ madeFolders: [VaultPath], holdingNotebooksOf items: [Item]) {
        var candidates = Set(madeFolders)
        for item in items {
            guard let madeFolder = madeFolders.first(where: { madeFolder in item.folder.isInside(madeFolder) }) else { continue }
            var folder = item.folder
            while folder != madeFolder {
                candidates.insert(folder)
                folder = folder.parent
            }
        }
        let deepestFirst = candidates.sorted { leftFolder, rightFolder in
            leftFolder.rawValue.split(separator: "/").count > rightFolder.rawValue.split(separator: "/").count
        }
        for folder in deepestFirst {
            guard let location = try? vault.location(folder), // A folder with no location is not ours to remove.
                  let contents = try? FileManager.default.contentsOfDirectory(atPath: location.path), // A folder that cannot be listed is kept.
                  contents.isEmpty else { continue }
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: location, options: .forDeleting, error: &coordinationError) { coordinatedLocation in
                try? FileManager.default.removeItem(at: coordinatedLocation) // An empty folder that stays is only clutter.
            }
        }
    }

    /// Each recording beside the PDF, "<PDF name> - <recording name>.m4a", shortened when that is longer than a file name
    /// may be, by its position in the notebook; the ones that could not be copied are left out.
    private func writeRecordings(of notebook: OpenedNotebook, besidePDFNamed pdfStem: String, in folder: VaultPath) async -> [Int: VaultPath] {
        var written: [Int: VaultPath] = [:]
        for (recordingIndex, recording) in notebook.recordings.recordings.enumerated() where !Task.isCancelled {
            let stem = FileNameRules.ownedFileStem(ownerStem: pdfStem, separator: Self.recordingNameSeparator, name: recording.name)
            // A path the vault cannot give is a recording not copied, which the report counts.
            guard let path = try? await vault.freePath(folder, stem, ImportedRecording.fileExtension), // counted as not copied
                  let location = try? vault.location(path), // counted as not copied
                  conversion.writeRecording(at: recordingIndex, of: notebook, to: location) else { continue }
            written[recordingIndex] = path
        }
        return written
    }

    /// Removes a file this run has just written.
    private func removeFile(at path: VaultPath) {
        guard let location = try? vault.location(path) else { return } // A file with no location was not written.
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: location, options: .forDeleting, error: &coordinationError) { coordinatedLocation in
            try? FileManager.default.removeItem(at: coordinatedLocation) // A recording that stays is an ordinary file the person can delete.
        }
    }
}

/// Where a notebook import puts the notebooks of a chosen folder (`NotebookImportRun.folderPlacement`).
enum NotebookImportFolderPlacement: Sendable, Equatable {
    /// A new folder of the chosen folder's name (a free one) in the destination, holding the same subfolders.
    case newFolderOfItsName
    /// The destination itself, holding the chosen folder's subfolders; the caller made it for this import, so an
    /// import that leaves it empty removes it.
    case intoDestination
}
