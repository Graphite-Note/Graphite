/**
 * File: NotionImportRun.swift
 * ---------------------------
 * Layer: UI
 * Description: The work of one import from Notion, away from the main actor: the chosen zips or folder of Notion's
 *              HTML export, or the workspace read through Notion's API, written with the Importer into a new folder of
 *              the vault or over an earlier import.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import ImporterCore
import ImporterFileSystem
import NotionImport

/// What an import of Notion's export has done so far: the pages written of all the export's pages.
struct NotionImportProgress: Equatable, Sendable {
    var finishedPageCount = 0
    var pageCount = 0

    /// Nil while the export is still being read, before its pages are counted.
    var fractionCompleted: Double? {
        pageCount > 0 ? Double(finishedPageCount) / Double(pageCount) : nil
    }
}

/// How an import of Notion's export ended.
struct NotionImportSummary: Equatable, Sendable {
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
}

/// Where the zips compressed inside an export are inflated, which takes minutes for gigabytes: Cancel ends it at the next
/// piece, as it ends the rest of the import.
private struct NotionImportTemporaryStorage: TemporaryStorage {
    let storage: FolderTemporaryStorage

    func makeFile() async throws -> any TemporaryFileWriting {
        try Task.checkCancellation()
        return NotionImportTemporaryFile(file: try await storage.makeFile())
    }

    func removeAll() async { await storage.removeAll() }
}

private struct NotionImportTemporaryFile: TemporaryFileWriting {
    let file: any TemporaryFileWriting

    func append(_ bytes: [UInt8]) async throws {
        try Task.checkCancellation()
        try await file.append(bytes)
    }

    func finish() async throws -> any RandomAccessSource { try await file.finish() }
}

/// The work of one import of Notion's HTML export. The chosen files are Notion's zip (or the `Part-N` zips of a large
/// export) or the folder it unzips to. They are read where they are, never changed, and a nested zip Notion compressed
/// is inflated into a temporary folder that is removed when the import ends. The export goes into a new folder named
/// "Notion" (a free name, "Notion 1" when it is taken) in the chosen vault folder, with its report note at its top.
struct NotionImportRun: Sendable {
    /// The name of the folder an import makes.
    static let folderName = "Notion"
    /// The name of an import's report note, before the number of a second one.
    static let reportName = "Notion import report"

    let store: VaultStore
    let pause: NotionImportPause
    /// Called on the main actor with each batch of files written, so they show while the import goes on.
    let filesDidChange: @MainActor @Sendable ([GraphiteCore.VaultPath]) async -> Void
    /// The import's day, as its report names it, and the year given to dates Notion wrote without one.
    let importDate: Date
    /// The calendar `importDate` is read in.
    let calendar: Calendar

    func run(sources: [URL], into directory: GraphiteCore.VaultPath, progress: AsyncStream<NotionImportProgress>.Continuation) async -> NotionImportSummary {
        var summary = NotionImportSummary()
        let accessedSources = sources.filter { source in source.startAccessingSecurityScopedResource() }
        defer { for source in accessedSources { source.stopAccessingSecurityScopedResource() } }
        let temporaryFolder = FileManager.default.temporaryDirectory.appendingPathComponent("NotionImport-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryFolder) } // Inflated nested zips only, never the person's files.
        progress.yield(NotionImportProgress())
        let writtenFiles = NotionImportWrittenFiles(deliver: filesDidChange)
        do {
            let tree = try await exportFileTree(of: sources, temporaryFolder: temporaryFolder)
            try Task.checkCancellation() // Stopped while the export was read: nothing is made in the vault.
            let folder = try await store.uniquePath(directory: directory, stem: Self.folderName, extension: "")
            summary.folder = folder
            let destination = NotionImportWordedDestination(destination: NotionImportDestination(store: store, pause: pause, filesWritten: writtenFiles))
            let options = NotionHTMLImportOptions(destinationFolder: try Self.importerPath(of: folder), exportName: Self.exportName(of: sources),
                                                  importDate: Self.dayText(of: importDate, in: calendar),
                                                  exportYear: calendar.component(.year, from: importDate),
                                                  reportName: Self.reportName) { finishedPageCount, pageCount in
                progress.yield(NotionImportProgress(finishedPageCount: finishedPageCount, pageCount: pageCount))
            }
            let result = try await NotionHTMLImporter.importExport(tree, into: destination, options: options)
            summary.reportPath = try NotionImportDestination.vaultPath(of: result.reportPath)
            summary.noteCount = result.report.writtenCount(of: .note)
            summary.baseCount = result.report.writtenCount(of: .base)
            summary.attachmentCount = result.report.writtenCount(of: .attachment)
            summary.findingCount = result.report.findings.count
            summary.wasCancelled = result.wasCancelled
        } catch let refusal as NotionImportError {
            summary.failureMessage = refusal.description
        } catch is CancellationError {
            summary.wasCancelled = true
        } catch {
            summary.failureMessage = Self.failureMessage(for: error)
        }
        return await finished(summary, writtenFiles: writtenFiles)
    }

    /// The end of every import: the files written since the last batch are handed over, and the summary names the folder
    /// only when there is one.
    private func finished(_ summary: NotionImportSummary, writtenFiles: NotionImportWrittenFiles) async -> NotionImportSummary {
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

    /// The files of the chosen export: folders as they are on disk, and zips, each read by range so that an export of
    /// gigabytes is never held whole. Unzipping a large export gives a folder of its `Part-N` zips, or one folder for
    /// each part, so the parts in a folder without pages are read too, and all of it adds up to one export.
    private func exportFileTree(of sources: [URL], temporaryFolder: URL) async throws -> ExportFileTree {
        var files: [ExportFile] = []
        var skippedEntries: [SkippedExportEntry] = []
        var zipLocations: [URL] = []
        for source in sources {
            try Task.checkCancellation()
            guard source.hasDirectoryPath else {
                zipLocations.append(source)
                continue
            }
            let folderTree = try ExportFileTree.reading(folder: source)
            let parts = folderTree.files.filter(Self.isPartOfALargeExport)
            files += folderTree.files.filter { file in !Self.isPartOfALargeExport(file) }
            skippedEntries += folderTree.skippedEntries
            if folderTree.files.contains(where: Self.isPage) {
                // A folder with pages is an unzipped export, and a part beside them the zip they came from: neither read
                // again nor copied into the vault, and named in the report in case it was never unzipped.
                skippedEntries += parts.map { part in SkippedExportEntry(origin: part.origin, reason: Self.partBesidePagesReason) }
            } else {
                zipLocations += parts.map { part in source.appendingPathComponent(part.name) }
            }
        }
        zipLocations = Self.withoutSecondDownloads(zipLocations)
        if !zipLocations.isEmpty {
            let zips = try zipLocations.map { location in try FileRandomAccessSource(url: location) }
            let storage = NotionImportTemporaryStorage(storage: try FolderTemporaryStorage(folder: temporaryFolder))
            let zipTree = try await ExportFileTree.reading(zipArchives: zips, named: zipLocations.map(\.lastPathComponent), temporaryStorage: storage)
            files += zipTree.files
            skippedEntries += zipTree.skippedEntries
        }
        let (filesReadOnce, secondCopyCount) = Self.withoutSecondCopies(Self.withoutExportFolder(files))
        if secondCopyCount > 0 {
            skippedEntries.append(SkippedExportEntry(origin: "a second copy of \(secondCopyCount == 1 ? "1 file" : "\(secondCopyCount) files")",
                                                     reason: "what was chosen holds it twice, at the same place in the export and of the same size"))
        }
        return ExportFileTree(files: NotionImportWordedErrors.worded(filesReadOnce), skippedEntries: skippedEntries)
    }

    /// The files without those an earlier one has the place and the size of, and how many those are: of a zip chosen
    /// together with the folder it was unzipped to, the Importer takes each page once, but names each picture as a second
    /// one ("diagram 2.png") and lists it as failed too.
    private static func withoutSecondCopies(_ files: [ExportFile]) -> (files: [ExportFile], secondCopyCount: Int) {
        struct PlaceAndSize: Hashable {
            let pathComponents: [String]
            let size: UInt64
        }
        var seen: Set<PlaceAndSize> = []
        let filesReadOnce = files.filter { file in seen.insert(PlaceAndSize(pathComponents: file.pathComponents, size: file.size)).inserted }
        return (filesReadOnce, files.count - filesReadOnce.count)
    }

    private static let partBesidePagesReason = "the folder also holds unzipped pages, which it is taken for the source of; to import a part that "
        + "was not unzipped, choose its zip as well"

    /// Whether a file's name is that of a page in Notion's HTML export, which ends with the page's identifier.
    private static func isPage(_ file: ExportFile) -> Bool {
        NotionExportEntryName(file.name)?.pathExtension == "html"
    }

    /// The files without the folder "Export-…" Notion puts a whole export in. The parts have it, and a chosen folder can
    /// be that folder, or hold it twice ("Export-… 2", as Finder unzips a second part), so without this the pages of one
    /// part would not be beside those of another and the links between them would lead nowhere. The Importer leaves it
    /// out itself only when every file is in the same one. Files of two different exports stay apart.
    private static func withoutExportFolder(_ files: [ExportFile]) -> [ExportFile] {
        func exportFolderName(_ file: ExportFile) -> String? {
            guard file.pathComponents.count > 1, let folderName = file.pathComponents.first,
                  folderName.range(of: "^Export-[0-9a-f-]{8,}( [0-9]+)?$", options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
            return folderName.split(separator: " ").first.map(String.init)
        }
        let folderNames = files.map(exportFolderName)
        guard Set(folderNames.compactMap(\.self)).count == 1 else { return files }
        return zip(files, folderNames).map { file, folderName in
            folderName == nil ? file : file.relocated(to: Array(file.pathComponents.dropFirst()))
        }
    }

    /// Whether a file of a chosen folder is one of the zips Notion divides a large export into, "Export-…-Part-1.zip" at
    /// the folder's top, also under the name a browser or Finder gives a second one: "…-Part-1 (1).zip", "…-Part-1 2.zip",
    /// "…-Part-1-2.zip", "…-Part-1 copy.zip". Any other zip is a file of the export.
    private static func isPartOfALargeExport(_ file: ExportFile) -> Bool {
        let secondNameEnding = "( ?\\([0-9]+\\)|[ -][0-9]+| copy( [0-9]+)?)?"
        return file.pathComponents.count == 1
            && file.name.range(of: "-Part-[0-9]+" + secondNameEnding + "\\.zip$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The zips without those whose bytes an earlier one has: a part downloaded twice is the same file under two names.
    /// Files of different sizes are told apart without being read.
    private static func withoutSecondDownloads(_ zipLocations: [URL]) -> [URL] {
        var differentZips: [URL] = []
        for location in zipLocations {
            let isSecondDownload = differentZips.contains { earlierLocation in
                FileManager.default.contentsEqual(atPath: earlierLocation.path, andPath: location.path)
            }
            if !isSecondDownload { differentZips.append(location) }
        }
        return differentZips
    }

    static func importerPath(of path: GraphiteCore.VaultPath) throws -> ImporterCore.VaultPath {
        let components = path.rawValue.split(separator: "/").map(String.init)
        guard let importerPath = ImporterCore.VaultPath(components: components) else {
            throw NotionImportFileFailure.notAVaultFolder(path: path.rawValue)
        }
        return importerPath
    }

    /// The export as the report names it: "Export-1a2b.zip", or "Export-1a2b.zip and 2 more" for the parts of a large one.
    static func exportName(of sources: [URL]) -> String {
        guard let first = sources.first?.lastPathComponent else { return "Notion" }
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
                progress: AsyncStream<NotionImportProgress>.Continuation) async -> NotionImportSummary {
        var summary = NotionImportSummary()
        summary.updatedEarlierImport = earlierImport != nil
        progress.yield(NotionImportProgress())
        let writtenFiles = NotionImportWrittenFiles(deliver: filesDidChange)
        do {
            let folder: GraphiteCore.VaultPath
            if let earlierImport {
                folder = earlierImport
            } else {
                folder = try await store.uniquePath(directory: directory, stem: Self.folderName, extension: "")
            }
            summary.folder = folder
            let destination = NotionImportWordedDestination(destination: NotionImportDestination(store: store, pause: pause, filesWritten: writtenFiles))
            let options = NotionAPIImportOptions(destinationFolder: try Self.importerPath(of: folder), importDate: Self.dayText(of: importDate, in: calendar),
                                                 reportName: Self.reportName) { finishedPageCount, pageCount in
                progress.yield(NotionImportProgress(finishedPageCount: finishedPageCount, pageCount: pageCount))
            }
            let result = earlierImport == nil
                ? try await NotionAPIImporter.importWorkspace(client: client, into: destination, options: options)
                : try await NotionAPIImporter.updateImport(client: client, in: destination, options: options)
            summary.reportPath = try NotionImportDestination.vaultPath(of: result.reportPath)
            summary.noteCount = result.report.writtenCount(of: .note)
            summary.baseCount = result.report.writtenCount(of: .base)
            summary.attachmentCount = result.report.writtenCount(of: .attachment)
            summary.findingCount = result.report.findings.count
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
            "The export could not be read as a zip file (\(failure)). Choose the .zip file Notion's export gave, or the folder it unzips to."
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
