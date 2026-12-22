/**
 * File: NoteShareArchive.swift
 * ----------------------------
 * Layer: Apple
 * Description: Packs a shared note and the files it embeds into one ZIP named after the note, at the paths they have in
 *              the vault, without reading any of them into memory.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore

/// A ZIP of a note and its files in a temporary folder, which whoever asked for it removes once it is shared.
public struct NoteShareArchive: Equatable, Sendable {
    public let location: URL
    /// The files that could not be read: deleted meanwhile, or kept in a cloud and not downloadable now.
    public let leftOutFiles: [VaultPath]

    /// How much of the work copying the files is; the rest is packing them, whose progress the system does not say.
    static let copyingShare = 0.8

    /// Packs `files` of the vault at `root`. The ZIP holds one folder named after the note, and in it each file at its path
    /// in the vault, so the folder opens as a vault whose links and embeds resolve. The system packs the folder
    /// (`NSFileCoordinator`'s `.forUploading`), so a long video is never held in memory; on one volume the copies it is
    /// packed from are clones and take no room.
    ///
    /// Blocks until the ZIP is made, downloading files that are only in a cloud, so it is called off the main thread. The
    /// vault's files are only read. Stops between two files when the task is cancelled.
    /// - Parameters:
    ///   - files: The note first. Without the note there is nothing to share, so failing to read it fails the whole.
    ///   - folder: An empty folder for the ZIP.
    public static func make(named name: String, of files: [VaultPath], in root: URL, writingInto folder: URL,
                            reportProgress: (Double) -> Void) throws -> NoteShareArchive {
        let packedFolder = folder.appendingPathComponent("Contents", isDirectory: true).appendingPathComponent(name, isDirectory: true)
        try ComposedFileNames.createDirectory(at: packedFolder)
        defer { try? FileManager.default.removeItem(at: packedFolder.deletingLastPathComponent()) } // Left behind, the copies go with the folder.
        let leftOutFiles = try copyEach(of: files, reportProgress: reportProgress) { file in try copy(file, from: root, into: packedFolder) }
        try Task.checkCancellation()
        let archive = folder.appendingPathComponent(name + ".zip")
        try pack(packedFolder, into: archive)
        reportProgress(1)
        return NoteShareArchive(location: archive, leftOutFiles: leftOutFiles)
    }

    /// Whether the device had no room left for the copies or the ZIP.
    public static func isOutOfSpace(_ error: any Error) -> Bool {
        MoviePartWriter.isStorageFull(error)
    }

    /// Copies the files one after the other and returns those that could not be read. A device without room left ends the
    /// work instead: the file is there, and it would be named as one that could not be found.
    static func copyEach(of files: [VaultPath], reportProgress: (Double) -> Void, copy: (VaultPath) throws -> Void) throws -> [VaultPath] {
        var leftOutFiles: [VaultPath] = []
        for (fileIndex, file) in files.enumerated() {
            try Task.checkCancellation()
            do {
                try copy(file)
            } catch where fileIndex > 0 && !isOutOfSpace(error) {
                leftOutFiles.append(file)
            }
            reportProgress(copyingShare * Double(fileIndex + 1) / Double(files.count))
        }
        return leftOutFiles
    }

    private static func copy(_ file: VaultPath, from root: URL, into packedFolder: URL) throws {
        let copy = packedFolder.appendingPathComponent(file.rawValue)
        try ComposedFileNames.createDirectory(at: copy.deletingLastPathComponent())
        // A coordinated read downloads a file that is only in a cloud, and waits for another app that is writing it.
        try AtomicFileWriter().readingCoordinated(try file.url(in: root)) { location in
            guard try location.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
            try ComposedFileNames.copyItem(at: location, to: copy)
        }
    }

    private static func pack(_ packedFolder: URL, into archive: URL) throws {
        var coordinationError: NSError?
        var packing: Result<Void, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: packedFolder, options: [.forUploading], error: &coordinationError) { systemArchive in
            // The system removes its ZIP when this returns.
            packing = Result { try ComposedFileNames.moveItem(at: systemArchive, to: archive) }
        }
        if let coordinationError { throw coordinationError }
        guard let packing else { throw CocoaError(.fileWriteUnknown) }
        try packing.get()
    }
}
