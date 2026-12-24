/**
 * File: NoteAppExportFiles.swift
 * ------------------------------
 * Layer: UI
 * Description: The files of the exports chosen for an import from another app: Notion's folders, zips and parts of a
 *              large export read as one export, any other app's as the Importer reads them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import ImporterCore
import ImporterFileSystem
import NoteAppImport
import NotionImport

/// Where the zips compressed inside an export are inflated, which takes minutes for gigabytes: Cancel ends it at the next
/// piece, as it ends the rest of the import.
struct NoteAppImportTemporaryStorage: TemporaryStorage {
    let storage: FolderTemporaryStorage

    func makeFile() async throws -> any TemporaryFileWriting {
        try Task.checkCancellation()
        return NoteAppImportTemporaryFile(file: try await storage.makeFile())
    }

    func removeAll() async { await storage.removeAll() }
}

private struct NoteAppImportTemporaryFile: TemporaryFileWriting {
    let file: any TemporaryFileWriting

    func append(_ bytes: [UInt8]) async throws {
        try Task.checkCancellation()
        try await file.append(bytes)
    }

    func finish() async throws -> any RandomAccessSource { try await file.finish() }
}

/// Reads what was chosen for an import, and tells whose export it is.
struct NoteAppExportFiles {
    let temporaryStorage: NoteAppImportTemporaryStorage

    /// The files of `sources` and the format they are in. Notion's are read in a way of their own, so an export that turns
    /// out to be Notion's although another app was chosen, or the other way round, is read again in the right one.
    func read(_ sources: [URL], chosenApp: ImportableNoteApp) async throws -> (tree: ExportFileTree, format: ExportFormat) {
        try Self.refuseFilesOnlyNamedAsZips(sources)
        let readsAsNotion = chosenApp == .notion
        let tree = try await tree(of: sources, asNotion: readsAsNotion)
        try Task.checkCancellation()
        guard let format = Self.format(recognised: await AppImporter.recognise(tree), chosenApp: chosenApp) else { throw AppImportError.notRecognised }
        let isNotion = format == .notion
        let rightTree = isNotion == readsAsNotion ? tree : try await self.tree(of: sources, asNotion: isNotion)
        // A note library and a section are read by range where they lie, which files with their errors in words are not.
        guard format != .appleNotes, format != .oneNote else { return (rightTree, format) }
        return (ExportFileTree(files: NoteAppImportWordedErrors.worded(rightTree.files), skippedEntries: rightTree.skippedEntries), format)
    }

    /// A download that failed can leave a file named ".zip" that is none, which would be read as a file of the export and
    /// the export called another app's. A zip that begins as one and is cut short is refused as it is read.
    private static func refuseFilesOnlyNamedAsZips(_ sources: [URL]) throws {
        for source in sources where !source.hasDirectoryPath && source.pathExtension.lowercased() == "zip" {
            let file = try FileHandle(forReadingFrom: source)
            defer { try? file.close() } // Only read: closing it loses nothing.
            guard try file.read(upToCount: 2) == Data("PK".utf8) else { throw ZipArchiveError.notAZipArchive }
        }
    }

    private func tree(of sources: [URL], asNotion: Bool) async throws -> ExportFileTree {
        asNotion ? try await notionTree(of: sources) : try await ExportFileTree.reading(picked: sources, temporaryStorage: temporaryStorage)
    }

    /// The format the files are read in. An export chosen as Notion's whose files look like plain pages is still
    /// Notion's, whose importer then says what is wrong with it.
    static func format(recognised: ExportFormat?, chosenApp: ImportableNoteApp) -> ExportFormat? {
        guard chosenApp == .notion else { return recognised }
        switch recognised {
        case nil, .html, .notionMarkdown: return .notion
        default: return recognised
        }
    }

    /// The files of Notion's export: folders as they are on disk, and zips, each read by range so that an export of
    /// gigabytes is never held whole. Unzipping a large export gives a folder of its `Part-N` zips, or one folder for
    /// each part, so the parts in a folder without pages are read too, and all of it adds up to one export.
    private func notionTree(of sources: [URL]) async throws -> ExportFileTree {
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
            let zipTree = try await ExportFileTree.reading(pickedFiles: zips, named: zipLocations.map(\.lastPathComponent), temporaryStorage: temporaryStorage)
            files += zipTree.files
            skippedEntries += zipTree.skippedEntries
        }
        let (filesReadOnce, secondCopyCount) = Self.withoutSecondCopies(Self.withoutExportFolder(files))
        if secondCopyCount > 0 {
            skippedEntries.append(SkippedExportEntry(origin: "a second copy of \(secondCopyCount == 1 ? "1 file" : "\(secondCopyCount) files")",
                                                     reason: "what was chosen holds it twice, at the same place in the export and of the same size"))
        }
        return ExportFileTree(files: filesReadOnce, skippedEntries: skippedEntries)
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
}
