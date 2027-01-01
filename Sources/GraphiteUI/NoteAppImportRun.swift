/**
 * File: NoteAppImportRun.swift
 * ---------------------------
 * Layer: UI
 * Description: The work of one import from another app, away from the main actor: the chosen files, zips or folder of
 *              its export, or the workspace read through Notion's API, written with the Importer into a new folder of
 *              the vault or over an earlier import.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore
import ImporterCore
import ImporterFileSystem
import NoteAppImport
import NotionImport

/// What an import has done so far: the notes written of all the export's notes, which Notion calls pages.
struct NoteAppImportProgress: Equatable, Sendable {
    var finishedPageCount = 0
    var pageCount = 0
    /// The app the export comes from, nil until its files told it.
    var app: ImportableNoteApp?

    /// Nil while the export is still being read, before its pages are counted.
    var fractionCompleted: Double? {
        pageCount > 0 ? Double(finishedPageCount) / Double(pageCount) : nil
    }
}

/// How an import from another app ended.
struct NoteAppImportSummary: Equatable, Sendable {
    /// The folder the import made, nil when it failed or was stopped before making one.
    var folder: GraphiteCore.VaultPath?
    /// The import's report note, nil when it failed before writing one.
    var reportPath: GraphiteCore.VaultPath?
    var noteCount = 0
    var baseCount = 0
    var attachmentCount = 0
    /// The report's findings: what was left out, simplified or failed.
    var findingCount = 0
    var wasCancelled = false
    /// Why nothing could be imported, as the person reads it; nil when the import ran.
    var failureMessage: String?
    /// Why an import through the API ended before its end (a revoked token, Notion unreachable), with what it wrote kept.
    var stoppedBecause: String?
    /// Whether the import updated an earlier import of the same workspace instead of making a new folder.
    var updatedEarlierImport = false
    /// How many files the import wrote or replaced, also one that failed or was stopped.
    var writtenFileCount = 0

    mutating func count(_ report: ImportReport) {
        noteCount = report.writtenCount(of: .note)
        baseCount = report.writtenCount(of: .base)
        attachmentCount = report.writtenCount(of: .attachment)
        findingCount = report.findings.count
    }
}

/// The work of one import from another app. The chosen files are read where they are, never changed: single files, zips
/// (Notion's `Part-N` zips of a large export together) or folders. Whose export they are is told from the files. A zip
/// packed inside another is inflated into a temporary folder that is removed when the import ends. The notes go into a
/// new folder named after the app (a free name, "Notion 1" when it is taken) in the chosen vault folder, with the
/// import's report note at its top.
struct NoteAppImportRun: Sendable {
    /// The name of the report note of an import from Notion, before the number of a second one.
    static let notionReportName = "Notion import report"

    let store: VaultStore
    let pause: NoteAppImportPause
    /// Called on the main actor with each batch of files written, so they show while the import goes on.
    let filesDidChange: @MainActor @Sendable ([GraphiteCore.VaultPath]) async -> Void
    /// The import's day, as its report names it, and the year given to dates Notion wrote without one.
    let importDate: Date
    /// The calendar `importDate` is read in.
    let calendar: Calendar

    func run(sources: [URL], from chosenApp: ImportableNoteApp, into directory: GraphiteCore.VaultPath,
             progress: AsyncStream<NoteAppImportProgress>.Continuation) async -> NoteAppImportSummary {
        var summary = NoteAppImportSummary()
        let accessedSources = sources.filter { source in source.startAccessingSecurityScopedResource() }
        defer { for source in accessedSources { source.stopAccessingSecurityScopedResource() } }
        let temporaryFolder = FileManager.default.temporaryDirectory.appendingPathComponent("NoteAppImport-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryFolder) } // Inflated nested zips only, never the person's files.
        progress.yield(NoteAppImportProgress())
        let writtenFiles = NoteAppImportWrittenFiles(root: store.root, deliver: filesDidChange)
        do {
            let temporaryStorage = NoteAppImportTemporaryStorage(storage: try FolderTemporaryStorage(folder: temporaryFolder))
            let (tree, format) = try await NoteAppExportFiles(temporaryStorage: temporaryStorage).read(sources, chosenApp: chosenApp)
            try Task.checkCancellation() // Stopped while the export was read: nothing is made in the vault.
            let app = Self.app(of: format, chosenApp: chosenApp)
            let folder = try await store.uniquePath(directory: directory, stem: app.name, extension: "")
            summary.folder = folder
            let result = try await AppImporter.importExport(tree, as: format, into: destination(writing: writtenFiles),
                                                            options: try options(for: app, sources: sources, folder: folder, progress: progress),
                                                            temporaryStorage: temporaryStorage, exportYear: calendar.component(.year, from: importDate))
            summary.reportPath = try NoteAppImportDestination.vaultPath(of: result.reportPath)
            summary.count(result.report)
            summary.wasCancelled = result.wasCancelled
        } catch let refusal as NotionImportError {
            summary.failureMessage = refusal.description
        } catch let refusal as AppImportError {
            summary.failureMessage = refusal.description
        } catch is CancellationError {
            summary.wasCancelled = true
        } catch {
            summary.failureMessage = Self.failureMessage(for: error)
        }
        return await finished(summary, writtenFiles: writtenFiles)
    }

    /// The vault the import writes into, with the errors of its writes in words.
    private func destination(writing writtenFiles: NoteAppImportWrittenFiles) -> NoteAppImportWordedDestination {
        NoteAppImportWordedDestination(destination: NoteAppImportDestination(store: store, pause: pause, filesWritten: writtenFiles))
    }

    /// The end of every import: the files written since the last batch are handed over, and the summary names the folder
    /// only when there is one.
    private func finished(_ summary: NoteAppImportSummary, writtenFiles: NoteAppImportWrittenFiles) async -> NoteAppImportSummary {
        var summary = summary
        await writtenFiles.deliverPending()
        summary.writtenFileCount = await writtenFiles.fileCount
        if let folder = summary.folder, (try? await store.fileExists(folder)) == true { // An error reads as no folder: nothing to show.
            await filesDidChange([folder])
        } else {
            summary.folder = nil
        }
        return summary
    }

    private func options(for app: ImportableNoteApp, sources: [URL], folder: GraphiteCore.VaultPath,
                         progress: AsyncStream<NoteAppImportProgress>.Continuation) throws -> AppImportOptions {
        let timeZone = calendar.timeZone
        return AppImportOptions(destinationFolder: try Self.importerPath(of: folder), exportName: Self.exportName(of: sources),
                                importDate: Self.dayText(of: importDate, in: calendar),
                                secondsAheadOfUTC: { seconds in timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(seconds))) },
                                progress: { finishedPageCount, pageCount in
                                    progress.yield(NoteAppImportProgress(finishedPageCount: finishedPageCount, pageCount: pageCount, app: app))
                                })
    }

    /// The app an export of `format` comes from. TextBundles, which several apps write, are Bear's unless chosen as files.
    static func app(of format: ExportFormat, chosenApp: ImportableNoteApp) -> ImportableNoteApp {
        switch format {
        case .notion, .notionMarkdown: .notion
        case .evernote: .evernote
        case .textBundle: chosenApp == .files ? .files : .bear
        case .googleKeep: .googleKeep
        case .roam: .roam
        case .logseq: .logseq
        case .appleJournal: .appleJournal
        case .appleNotes: .appleNotes
        case .oneNote: .oneNote
        case .tomboy: .tomboy
        case .samsungNotes, .markdown, .html, .csv: .files
        }
    }

    static func importerPath(of path: GraphiteCore.VaultPath) throws -> ImporterCore.VaultPath {
        let components = path.rawValue.split(separator: "/").map(String.init)
        guard let importerPath = ImporterCore.VaultPath(components: components) else {
            throw NoteAppImportFileFailure.notAVaultFolder(path: path.rawValue)
        }
        return importerPath
    }

    /// The export as the report names it: "Export-1a2b.zip", or "Export-1a2b.zip and 2 more" for the parts of a large one.
    static func exportName(of sources: [URL]) -> String {
        guard let first = sources.first?.lastPathComponent else { return "Export" }
        return sources.count == 1 ? first : "\(first) and \(sources.count - 1) more"
    }

    /// The day as the report writes it, "2026-11-26".
    static func dayText(of date: Date, in calendar: Calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let year = day.year ?? 0, month = day.month ?? 0, dayOfMonth = day.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, dayOfMonth)
    }

    /// Imports the workspace `client` reads through Notion's API into a new folder "Notion" in `directory`, or over the
    /// earlier import in `earlierImport`, where only what nobody changed since is replaced.
    func runAPI(client: NotionAPIClient, into directory: GraphiteCore.VaultPath, updating earlierImport: GraphiteCore.VaultPath?,
                progress: AsyncStream<NoteAppImportProgress>.Continuation) async -> NoteAppImportSummary {
        var summary = NoteAppImportSummary()
        summary.updatedEarlierImport = earlierImport != nil
        progress.yield(NoteAppImportProgress())
        let writtenFiles = NoteAppImportWrittenFiles(root: store.root, deliver: filesDidChange)
        do {
            let folder: GraphiteCore.VaultPath
            if let earlierImport {
                folder = earlierImport
            } else {
                folder = try await store.uniquePath(directory: directory, stem: ImportableNoteApp.notionAPI.name, extension: "")
            }
            summary.folder = folder
            let destination = destination(writing: writtenFiles)
            let options = NotionAPIImportOptions(destinationFolder: try Self.importerPath(of: folder), importDate: Self.dayText(of: importDate, in: calendar),
                                                 reportName: Self.notionReportName) { finishedPageCount, pageCount in
                progress.yield(NoteAppImportProgress(finishedPageCount: finishedPageCount, pageCount: pageCount, app: .notionAPI))
            }
            let result = earlierImport == nil
                ? try await NotionAPIImporter.importWorkspace(client: client, into: destination, options: options)
                : try await NotionAPIImporter.updateImport(client: client, in: destination, options: options)
            summary.reportPath = try NoteAppImportDestination.vaultPath(of: result.reportPath)
            summary.count(result.report)
            summary.wasCancelled = result.wasCancelled
            summary.stoppedBecause = result.stoppedBecause
        } catch let refusal as NotionAPIError {
            summary.failureMessage = "Notion could not be read: \(refusal.description)"
        } catch is CancellationError {
            // Stopped while the pages were still being looked for, before anything was written.
            summary.wasCancelled = true
        } catch {
            summary.failureMessage = Self.failureMessage(for: error)
        }
        return await finished(summary, writtenFiles: writtenFiles)
    }

    /// Imports the bases `client` reads through Airtable's API into a new folder "Airtable" in `directory`.
    func runAirtable(client: AirtableAPIClient, into directory: GraphiteCore.VaultPath,
                     progress: AsyncStream<NoteAppImportProgress>.Continuation) async -> NoteAppImportSummary {
        var summary = NoteAppImportSummary()
        progress.yield(NoteAppImportProgress(app: .airtable))
        let writtenFiles = NoteAppImportWrittenFiles(root: store.root, deliver: filesDidChange)
        do {
            let folder = try await store.uniquePath(directory: directory, stem: ImportableNoteApp.airtable.name, extension: "")
            summary.folder = folder
            let timeZone = calendar.timeZone
            let options = AirtableAPIImportOptions(
                destinationFolder: try Self.importerPath(of: folder), importDate: Self.dayText(of: importDate, in: calendar),
                secondsAheadOfUTC: { seconds in timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(seconds))) },
                progress: { finishedRecordCount, recordCount in
                    progress.yield(NoteAppImportProgress(finishedPageCount: finishedRecordCount, pageCount: recordCount, app: .airtable))
                })
            let result = try await AirtableAPIImporter.importBases(
                client: client, into: destination(writing: writtenFiles), options: options)
            summary.reportPath = try NoteAppImportDestination.vaultPath(of: result.reportPath)
            summary.count(result.report)
            summary.wasCancelled = result.wasCancelled
            summary.stoppedBecause = result.stoppedBecause
        } catch let refusal as AirtableAPIError {
            summary.failureMessage = refusal.description
        } catch is CancellationError {
            summary.wasCancelled = true
        } catch {
            summary.failureMessage = Self.failureMessage(for: error)
        }
        return await finished(summary, writtenFiles: writtenFiles)
    }

    /// The folders in `directory` holding an earlier import through Notion's API, which a new import can update: each
    /// keeps the record `NotionAPIImporter` leaves there.
    static func earlierImports(in directory: GraphiteCore.VaultPath, root: URL) -> [GraphiteCore.VaultPath] {
        guard let folder = try? directory.url(in: root) else { return [] } // Not a folder of the vault: nothing to update there.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] // Unlisted: the sheet offers a new folder alone.
        return names.sorted().compactMap { name in
            let record = folder.appendingPathComponent(name).appendingPathComponent(".notion-import.json")
            guard FileManager.default.fileExists(atPath: record.path) else { return nil }
            return try? GraphiteCore.VaultPath(directory.rawValue.isEmpty ? name : directory.rawValue + "/" + name) // A name no vault path takes is skipped.
        }
    }

    /// An error that ended the import, as the person reads it.
    static func failureMessage(for error: Error) -> String {
        switch error {
        case let failure as ZipArchiveError:
            "The export could not be read as a zip file (\(failure)). Choose the .zip file the export gave, or the folder it unzips to."
        default:
            "The import could not be finished (\(reason(of: error)))."
        }
    }

    /// The Importer's own errors describe themselves; Graphite's and the system's have a description made to be read.
    private static func reason(of error: any Error) -> String {
        switch error {
        case is ReportedError, is InflaterError, is RandomAccessSourceError, is ImportDestinationError, is FileDescriptorIOError:
            ImportReport.text(describing: error)
        default: error.reasonInsideASentence
        }
    }
}
