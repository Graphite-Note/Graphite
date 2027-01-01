/**
 * File: VaultStore.swift
 * ----------------------
 * Layer: Core
 * Description: The vault's folder on disk: reading, saving, moving, copying and deleting its files. Its Obsidian settings
 *              files are in VaultStoreObsidianSettings.swift.
 *
 * Authors: Bahey Shalash
 * Version: 0.27
 * Date: 31/12/2026
 */

import Foundation
import Synchronization

public struct VaultEntry: Sendable, Identifiable, Hashable {
    public var id: VaultPath { path }
    public let path: VaultPath
    public let isDirectory: Bool
    public let size: Int
    public let modified: Date
    /// The modification date when the file system does not record creation.
    public let created: Date
    public var kind: DocumentKind { DocumentKind(path: path) }
    public init(path: VaultPath, isDirectory: Bool, size: Int, modified: Date, created: Date? = nil) {
        self.path = path; self.isDirectory = isDirectory; self.size = size; self.modified = modified; self.created = created ?? modified
    }
}

/// Obsidian's "Deleted files" setting (`trashOption` in `.obsidian/app.json`).
public enum DeletionMethod: String, CaseIterable, Identifiable, Sendable {
    /// Move to the system's trash (`system`), Obsidian's default.
    case systemTrash = "system"
    /// Move to the vault's own `.trash` folder (`local`).
    case vaultTrash = "local"
    /// Delete for good (`none`).
    case permanent = "none"
    public var id: String { rawValue }
}

public enum DeletionOutcome: Equatable, Sendable {
    case movedToSystemTrash
    case movedToVaultTrash(VaultPath)
    case deleted
}

/// Why edits that could not be saved did not go to a copy.
public enum SeparateCopyRefusal: LocalizedError, Equatable {
    case vaultFolderIsGone(fileName: String)
    /// The same for a PDF, which no draft holds: only the open document has the edits.
    case vaultFolderOfPDFIsGone(fileName: String)
    /// A drawing can only be saved as a new file when it has a file already.
    case drawingHasNoFile
    /// A PDF's edits cannot be left behind by choosing a version; it has its own Save a Copy.
    case pdfHasUnsavedEdits(fileName: String)

    public var errorDescription: String? {
        switch self {
        case .vaultFolderIsGone(let fileName): "The vault's folder is no longer where it was, so a copy cannot be written beside “\(fileName)”."
        case .vaultFolderOfPDFIsGone(let fileName):
            "The vault's folder is no longer where it was, so a copy cannot be written beside “\(fileName)”. Your changes stay here while the PDF "
                + "is open and are saved once the folder is back. To keep them elsewhere, choose pages in the PDF's sidebar and export them."
        case .drawingHasNoFile: "This drawing cannot be saved as a new file."
        case .pdfHasUnsavedEdits(let fileName): "“\(fileName)” has edits that could not be saved. Use Save a Copy in its banner first, then choose a version."
        }
    }
}

/// Why a vault's folder cannot be opened or added to.
public enum VaultFolderProblem: LocalizedError, Equatable {
    case isInTheTrash(folderName: String)
    case isGone
    /// The same, told to someone writing in the file `fileName`.
    case isGoneForSaving(fileName: String)
    /// The vault is there, and the folder `file` was in is not.
    case innerFolderIsGoneForSaving(file: VaultPath)

    public var errorDescription: String? {
        switch self {
        case .isInTheTrash(let folderName): "The folder “\(folderName)” is in the Trash. Put it back, then open it again."
        case .isGone: "The vault's folder is no longer where it was, so nothing can be added to it."
        case .isGoneForSaving(let fileName): "“\(fileName)” cannot be saved, because the vault's folder is no longer where it was."
        case .innerFolderIsGoneForSaving(let file): "“\(file.name)” cannot be saved, because the folder “\(file.parent.rawValue)” is no longer there."
        }
    }
}

public actor VaultStore {
    public nonisolated let root: URL
    public nonisolated let writer: AtomicFileWriter
    private nonisolated let readingThreads: VaultFileReadingThreads
    nonisolated let directoryListings = Mutex(0)
    /// What Graphite last read or saved of the settings files. Not the actor's, as they are read beside it
    /// (`readSettingsFile`). Read and written by `VaultStoreObsidianSettings.swift` and `VaultStoreSettingsReading.swift` alone.
    nonisolated let settingsFilesRecord = Mutex(SettingsFilesRecord())

    public init(root: URL, filePresenter: (any NSFilePresenter & Sendable)? = nil) {
        self.root = root
        writer = AtomicFileWriter(filePresenter: filePresenter)
        readingThreads = .live
    }

    /// A store whose coordinated reads get a file's bytes through `readContents`, as a test's file
    /// provider gives them (`AtomicFileWriter.readContents`).
    /// - Parameter isOnlyInTheCloud: Which files that provider has not delivered.
    init(root: URL, isOnlyInTheCloud: @escaping @Sendable (URL) -> Bool = VaultFileReadingThreads.live.isOnlyInTheCloud,
         readContents: @escaping @Sendable (URL) throws -> Data) {
        self.root = root
        writer = AtomicFileWriter(filePresenter: nil, readContents: readContents)
        readingThreads = VaultFileReadingThreads(isOnlyInTheCloud: isOnlyInTheCloud)
    }

    /// Reads a file beside the actor, on a thread of its own: a file iCloud keeps only in the cloud is read once it is
    /// downloaded, which can take minutes or never end, and on the actor every other file of the vault waited behind it.
    public nonisolated func read(_ path: VaultPath, maximumBytes: Int? = nil) async throws -> FileSnapshot {
        let location = try path.url(in: root)
        let writer = writer
        // `readTogether` would hold the queue on which Foundation coordinates every file of the app, and no other file
        // could be read or closed until the download ended.
        return try await readingThreads.read(location) { location in try writer.read(location, maximumBytes: maximumBytes) }
    }

    /// Whether the file is in the vault and its contents only in the cloud, so that reading it waits for a download of unknown
    /// length. Asking downloads nothing.
    public nonisolated func isOnlyInTheCloud(_ path: VaultPath) -> Bool {
        guard let location = try? path.url(in: root) else { return false } // Outside the vault: reading it says so.
        return readingThreads.isOnlyInTheCloud(location)
    }

    /// The same, read in turn with the store's other work: for a step on the actor that goes on to write by it.
    func readInTurn(_ path: VaultPath, maximumBytes: Int? = nil) throws -> FileSnapshot {
        try writer.read(path.url(in: root), maximumBytes: maximumBytes)
    }

    /// Reads several files under one file coordination (`AtomicFileWriter.readTogether`), in the
    /// order of `paths`; a path outside the vault fails as `read` fails it.
    public nonisolated func readTogether(_ paths: [VaultPath], maximumBytes: Int? = nil) async -> [Result<FileSnapshot, any Error>] {
        let locations = paths.map { path in Result { try path.url(in: root) } }
        let readings = await writer.readTogether(locations.compactMap { location in try? location.get() }, maximumBytes: maximumBytes) // Failures kept below.
        var remainingReadings = readings.makeIterator()
        return locations.map { location in
            switch location {
            case .success: remainingReadings.next() ?? .failure(CocoaError(.fileReadUnknown)) // One reading per location read: never left out.
            case .failure(let error): .failure(error)
            }
        }
    }

    /// - Parameter flushesDriveCache: False when the caller flushes the drive's cache itself once after several files.
    public func save(_ data: Data, at path: VaultPath, expecting: WriteExpectation, flushesDriveCache: Bool = true) throws -> FileRevision {
        do {
            return try writer.write(data, to: path.url(in: root), expecting: expecting, flushesDriveCache: flushesDriveCache)
        } catch { throw saveFailure(error, at: path, expecting: expecting) }
    }

    /// Saves several files (`AtomicFileWriter.writeTogether`). Each is still replaced whole or not at all; the results,
    /// in the order of `saves`, are reported once all of them are on permanent storage.
    public func saveTogether(_ saves: [(data: Data, path: VaultPath, expecting: WriteExpectation)]) -> [Result<FileRevision, any Error>] {
        var writes: [(data: Data, location: URL, expecting: WriteExpectation)] = []
        let refusals: [(any Error)?] = saves.map { save in
            do {
                writes.append((save.data, try save.path.url(in: root), save.expecting))
                return nil
            } catch { return error } // Outside the vault.
        }
        var remainingResults = writer.writeTogether(writes).makeIterator()
        return refusals.map { refusal in
            if let refusal { return .failure(refusal) }
            return remainingResults.next() ?? .failure(CocoaError(.fileWriteUnknown)) // One result per file written: never left out.
        }
    }

    /// Adds `data` at the end of the file at `path`, in place (`AtomicFileWriter.append`).
    public func append(_ data: Data, at path: VaultPath) throws {
        try writer.append(data, to: path.url(in: root))
    }

    public func fileExists(_ path: VaultPath) throws -> Bool { try isThere(path) }

    /// The same without a turn on the actor.
    nonisolated func isThere(_ path: VaultPath) throws -> Bool {
        FileManager.default.fileExists(atPath: try path.url(in: root).path)
    }

    /// Whether the item once at `path` has left it for `destination`: nothing is at `path`, or the same item is found by both
    /// names, as on a volume that takes capitals for the same letters when only they changed.
    public func hasLeft(_ path: VaultPath, for destination: VaultPath) throws -> Bool {
        try !isThere(path) || Self.isSameItem(try path.url(in: root), try destination.url(in: root))
    }

    /// Whether a file, not a folder, is at `path`: what a link names. A path nothing is at, the
    /// system following its links, has no file at it wherever they lead, so only a path where
    /// something is is resolved link by link (`url(in:)`, which keeps it in the vault): most
    /// paths a rename's plan asks about are names beside a note that nothing has, and resolving
    /// each took a third of the plan's time.
    public func regularFileExists(_ path: VaultPath) throws -> Bool {
        var fileStatus = stat()
        guard stat(root.appendingPathComponent(path.rawValue, isDirectory: false).path, &fileStatus) == 0,
              [S_IFREG, S_IFDIR].contains(fileStatus.st_mode & S_IFMT) else { return false } // Nothing, or no file (`SpecialFile`).
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: try path.url(in: root).path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }

    /// Makes a folder and the missing ones above it, but never the vault's own: a vault moved, renamed or thrown away
    /// came back empty at its old place, where its saved location then found it instead of the real one.
    public func createDirectory(_ path: VaultPath) throws {
        let url = try path.url(in: root)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        guard FileManager.default.fileExists(atPath: root.path) else { throw VaultFolderProblem.isGone }
        try writer.createDirectory(at: url)
    }

    /// Removes those of `folders` that hold nothing, the deepest first, so that folders holding only empty ones go too.
    public func removeEmptyFolders(_ folders: Set<VaultPath>) {
        let deepestFirst = folders.subtracting([.root]).sorted { leftFolder, rightFolder in
            leftFolder.rawValue.split(separator: "/").count > rightFolder.rawValue.split(separator: "/").count
        }
        for folder in deepestFirst {
            // `rmdir` refuses a folder that holds anything, also what came in this moment.
            try? coordinateDeletion(at: folder.url(in: root)) { location in _ = rmdir(location.path) } // One that stays is only clutter.
        }
    }

    // MARK: File management

    /// Moves or renames a file or folder. Never replaces another item; a change of
    /// capitals alone is allowed, since case-insensitive volumes see the same item.
    /// The move waits for whoever presents the file off the actor: a file provider that takes
    /// long, or never answers, must not hold back every read and save of the vault behind it.
    public func move(_ path: VaultPath, to destination: VaultPath) async throws {
        let newFolders = missingFolders(of: destination)
        do {
            let (sourceLocation, destinationLocation) = try locationsOfMove(path, to: destination)
            let writer = writer
            try await Task.detached(priority: .userInitiated) {
                try WriteFailure.ofChange(to: path.name, participle: "moved or renamed") {
                    try Self.coordinateMove(from: sourceLocation, to: destinationLocation, writer: writer)
                }
            }.value
        } catch {
            removeEmptyFolders(newFolders)
            throw error
        }
    }

    /// The folders above `path` that are not there, which a change of the vault makes, and takes away again when it fails.
    private func missingFolders(of path: VaultPath) -> Set<VaultPath> {
        var folders = Set<VaultPath>(), folder = path.parent
        // One that cannot be looked for is not counted, so it stays.
        while !folder.rawValue.isEmpty, (try? isThere(folder)) == false { folders.insert(folder); folder = folder.parent }
        return folders
    }

    /// A move of a small item of the vault's own, in one step with what is around it on the actor.
    func moveOnActor(_ path: VaultPath, to destination: VaultPath) throws {
        let (sourceLocation, destinationLocation) = try locationsOfMove(path, to: destination)
        try Self.coordinateMove(from: sourceLocation, to: destinationLocation, writer: writer)
    }

    /// Where `path` is and where it goes, once nothing rules the move out; the destination's folder is made.
    private func locationsOfMove(_ path: VaultPath, to destination: VaultPath) throws -> (source: URL, destination: URL) {
        guard !path.rawValue.isEmpty, !destination.rawValue.isEmpty else { throw GraphiteError.invalidPath(path.rawValue) }
        guard !destination.isInside(path) || destination == path else { throw GraphiteError.unavailable("A folder cannot be moved into itself.") }
        let sourceLocation = try path.url(in: root)
        let destinationLocation = try destination.url(in: root)
        guard FileManager.default.fileExists(atPath: sourceLocation.path) else { throw GraphiteError.unavailable("“\(path.name)” is no longer in the vault.") }
        if try holds(destination, in: path) { throw GraphiteError.unavailable("A folder cannot be moved into itself.") }
        if FileManager.default.fileExists(atPath: destinationLocation.path), !Self.isSameItem(sourceLocation, destinationLocation) {
            throw GraphiteError.unavailable("“\(destination.rawValue)” already exists.")
        }
        try createDirectory(destination.parent)
        return (sourceLocation, destinationLocation)
    }

    /// Whether `destination` lies in the folder `path`, whatever capitals the two are written with and whatever links lead
    /// there: on a case-insensitive volume `a/B` is inside `A` too, and a link beside a folder can lead to one deep inside
    /// it, so the folders the destination really lies in are compared by identity.
    nonisolated func holds(_ destination: VaultPath, in path: VaultPath) throws -> Bool {
        if destination != path, destination.isInside(path) { return true }
        let location = try path.url(in: root), vaultLocation = try VaultPath.root.url(in: root)
        var destinationAncestor = try destination.parent.url(in: root)
        while !Self.isSameItem(location, destinationAncestor) {
            guard destinationAncestor.pathComponents.count > vaultLocation.pathComponents.count else { return false }
            destinationAncestor = destinationAncestor.deletingLastPathComponent()
        }
        return true
    }

    private static func coordinateMove(from sourceLocation: URL, to destinationLocation: URL, writer: AtomicFileWriter) throws {
        let coordinator = writer.makeCoordinator()
        var coordinationError: NSError?
        var moveResult: Result<Void, Error>?
        coordinator.coordinate(writingItemAt: sourceLocation, options: .forMoving, writingItemAt: destinationLocation, options: .forReplacing, error: &coordinationError) { coordinatedSource, coordinatedDestination in
            moveResult = Result {
                coordinator.item(at: coordinatedSource, willMoveTo: coordinatedDestination)
                try ComposedFileNames.moveItem(at: coordinatedSource, to: coordinatedDestination)
                coordinator.item(at: coordinatedSource, didMoveTo: coordinatedDestination)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let moveResult else { throw GraphiteError.unavailable("The file provider did not allow the move.") }
        try moveResult.get()
    }

    private static func isSameItem(_ firstLocation: URL, _ secondLocation: URL) -> Bool {
        guard let firstIdentifier = try? firstLocation.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
              let secondIdentifier = try? secondLocation.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier else { return false }
        return firstIdentifier.isEqual(secondIdentifier)
    }

    /// Creates an empty folder; fails if something already has that name.
    public func createFolder(named name: String, in directory: VaultPath) throws -> VaultPath {
        if let problem = FileNameRules.problem(with: name, isNote: false) { throw GraphiteError.unavailable(problem) }
        let path = try directory.appending(name.trimmingCharacters(in: .whitespaces))
        guard !FileManager.default.fileExists(atPath: try path.url(in: root).path) else { throw GraphiteError.unavailable("“\(path.name)” already exists.") }
        try createDirectory(path)
        return path
    }

    /// Removes a file or folder the way the vault's "Deleted files" setting says.
    public func delete(_ path: VaultPath, method: DeletionMethod) throws -> DeletionOutcome {
        try deleteKeepingRestorePoint(path, method: method).outcome
    }

    /// Removes a file or folder as `delete` does and says where the trash put it, so that `restore` can bring it back:
    /// nil when it was deleted for good.
    public func deleteKeepingRestorePoint(_ path: VaultPath, method: DeletionMethod) throws -> (outcome: DeletionOutcome, trashedLocation: URL?) {
        guard !path.rawValue.isEmpty else { throw GraphiteError.invalidPath(path.rawValue) }
        let location = try path.url(in: root)
        guard FileManager.default.fileExists(atPath: location.path) else { throw GraphiteError.unavailable("“\(path.name)” is no longer in the vault.") }
        switch method {
        case .systemTrash:
            do {
                // A coordinated deletion first asks other apps and file providers presenting
                // the item to save and let go of it; `trashItem` does not tell them on macOS.
                // The call stays outside that accessor: on iPadOS `trashItem` coordinates the
                // move itself, and nesting it inside a coordinated write of the same item
                // deadlocked the vault's file actor.
                try coordinateDeletion(at: location) { _ in }
                var trashedItem: NSURL?
                try FileManager.default.trashItem(at: location, resultingItemURL: &trashedItem)
                // The system's trash can be outside what this vault's folder grants (iCloud Drive's, a file provider's); a
                // restore point is offered only where the item can be seen and moved from where it went.
                let reachable = (trashedItem as URL?).flatMap { url in FileManager.default.isDeletableFile(atPath: url.path) ? url : nil }
                return (.movedToSystemTrash, reachable)
            } catch {
                // Some file providers have no trash; the vault's own trash keeps the file safe.
                let trashedPath = try moveToVaultTrash(path)
                return (.movedToVaultTrash(trashedPath), try trashedPath.url(in: root))
            }
        case .vaultTrash:
            let trashedPath = try moveToVaultTrash(path)
            return (.movedToVaultTrash(trashedPath), try trashedPath.url(in: root))
        case .permanent:
            try WriteFailure.ofChange(to: path.name, participle: "deleted") {
                try coordinateDeletion(at: location) { coordinatedLocation in try FileManager.default.removeItem(at: coordinatedLocation) }
            }
            return (.deleted, nil)
        }
    }

    /// Moves an item back from the trash to `path`, as undoing a deletion does. Never replaces another item.
    /// - Parameter trashedLocation: Where `deleteKeepingRestorePoint` said the trash put it.
    public func restore(_ path: VaultPath, fromTrash trashedLocation: URL) throws {
        guard !path.rawValue.isEmpty else { throw GraphiteError.invalidPath(path.rawValue) }
        let destination = try path.url(in: root)
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw GraphiteError.conflict }
        let newFolders = missingFolders(of: path)
        do {
            try createDirectory(path.parent)
            try WriteFailure.ofChange(to: path.name, participle: "put back") {
                try Self.coordinateMove(from: trashedLocation, to: destination, writer: writer)
            }
        } catch {
            removeEmptyFolders(newFolders)
            throw error
        }
    }

    /// Obsidian's `.trash` folder at the vault's root. One made for a deletion that is refused goes again.
    private func moveToVaultTrash(_ path: VaultPath) throws -> VaultPath {
        let trashDirectory = try VaultPath(".trash")
        let newFolders = missingFolders(of: try trashDirectory.appending(path.name))
        do { return try move(path, intoTrash: trashDirectory) } catch {
            removeEmptyFolders(newFolders)
            throw error
        }
    }

    private func move(_ path: VaultPath, intoTrash trashDirectory: VaultPath) throws -> VaultPath {
        try createDirectory(trashDirectory)
        let location = try path.url(in: root)
        let isDirectory = (try? location.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let trashedPath = try availablePath(in: trashDirectory, stem: isDirectory ? path.name : path.stem,
                                            extension: isDirectory ? "" : (path.name as NSString).pathExtension, firstSuffix: nil)
        try WriteFailure.ofChange(to: path.name, participle: "deleted") { try moveOnActor(path, to: trashedPath) }
        return trashedPath
    }

    private func coordinateDeletion(at location: URL, _ deletion: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var deletionResult: Result<Void, Error>?
        writer.makeCoordinator().coordinate(writingItemAt: location, options: .forDeleting, error: &coordinationError) { coordinatedLocation in
            deletionResult = Result { try deletion(coordinatedLocation) }
        }
        if let coordinationError { throw coordinationError }
        guard let deletionResult else { throw GraphiteError.unavailable("The file provider did not allow the deletion.") }
        try deletionResult.get()
    }

    /// "Name.md", else "Name 1.md", "Name 2.md"… (or starting at `firstSuffix`).
    private func availablePath(in directory: VaultPath, stem: String, extension fileExtension: String, firstSuffix: Int?) throws -> VaultPath {
        func name(_ suffix: Int?) -> String {
            let base = stem + (suffix.map { number in " \(number)" } ?? "")
            return fileExtension.isEmpty ? base : base + "." + fileExtension
        }
        func isAvailable(_ path: VaultPath) throws -> Bool { !FileManager.default.fileExists(atPath: try path.url(in: root).path) }
        if firstSuffix == nil {
            let path = try directory.appending(name(nil))
            if try isAvailable(path) { return path }
        }
        for suffix in max(firstSuffix ?? 1, 1)...100_000 {
            let path = try directory.appending(name(suffix))
            if try isAvailable(path) { return path }
        }
        throw GraphiteError.unavailable("Choose another name.")
    }

    /// Copies a file or folder beside itself as "Name 1", like Obsidian's "Make a copy".
    /// - Parameter flushesDriveCache: False when the caller flushes the drive's cache itself once after several files. A folder's
    ///   copy flushes it either way.
    public func duplicate(_ path: VaultPath, flushesDriveCache: Bool = true) async throws -> VaultPath {
        let sourceLocation = try path.url(in: root)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sourceLocation.path, isDirectory: &isDirectory) else { throw GraphiteError.unavailable("“\(path.name)” is no longer in the vault.") }
        let copyPath = try availablePath(in: path.parent, stem: isDirectory.boolValue ? path.name : path.stem,
                                         extension: isDirectory.boolValue ? "" : (path.name as NSString).pathExtension, firstSuffix: 1)
        let copyLocation = try copyPath.url(in: root)
        // Off the actor: a copy of gigabytes must not hold back every save waiting behind it.
        let writer = writer
        let isFolder = isDirectory.boolValue
        try await Task.detached(priority: .userInitiated) {
            if isFolder {
                // Beside the vault first, so that a copy that fails part way leaves no half a folder.
                try writer.copyFolder(from: sourceLocation, to: copyLocation)
            } else {
                try writer.copy(from: sourceLocation, to: copyLocation, expecting: .absent, flushesDriveCache: flushesDriveCache)
            }
        }.value
        return copyPath
    }

    /// A free path beside `path` for edits that could not be saved into it. Its folder is made
    /// again when another app renamed or removed it, so the copy always has a place. The vault's
    /// own folder is not: one that moved would come back empty beside the real one.
    public func separateCopyPath(of path: VaultPath, fileExtension: String) throws -> VaultPath {
        guard FileManager.default.fileExists(atPath: root.path) else {
            throw SeparateCopyRefusal.vaultFolderIsGone(fileName: path.name)
        }
        try createDirectory(path.parent)
        return try uniquePath(directory: path.parent, stem: FileNameRules.separateCopyStem(of: path.stem), extension: fileExtension)
    }

    /// "Name.ext", else "Name 1.ext", "Name 2.ext"…, the names Obsidian gives new files.
    /// A file without an extension gets no trailing dot, and leading dots are dropped from
    /// the stem, since a hidden file would vanish from Files and the sidebar while a note
    /// still embeds it (an imported `.env` becomes `env`). `directory` may be spelled as a setting or a link has it; the
    /// path returned has the folder's own spelling, which is what the index knows it by.
    public func uniquePath(directory: VaultPath, stem: String, extension fileExtension: String) throws -> VaultPath {
        try uniquePath(directory: directory, stem: stem, extension: fileExtension, firstNumber: nil)
    }

    /// The same with a number from the start, `firstNumber` or the next one that is free, for a name that is not to be used as it is.
    public func uniquePath(directory: VaultPath, stem: String, extension fileExtension: String, firstNumber: Int?) throws -> VaultPath {
        let trimmedStem = String(stem.trimmingCharacters(in: .whitespacesAndNewlines).drop { character in character == "." })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStem.isEmpty, !trimmedStem.contains("/"), !trimmedStem.contains("\\"), !trimmedStem.contains("\n") else { throw GraphiteError.invalidPath(stem) }
        return try availablePath(in: folderAsStored(directory), stem: trimmedStem, extension: fileExtension, firstSuffix: firstNumber)
    }
}

/// Reads one folder of the vault, as `VaultStore.children` lists it.
enum VaultFolderReader {
    static func children(of directory: VaultPath, in root: URL, sortedBy sortOrder: FileSortOrder) throws -> [VaultEntry] {
        let url = try directory.url(in: root)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        let entries = children.compactMap { child -> VaultEntry? in
            // One child that vanished since the listing, or that has a name no vault path
            // can hold, is left out instead of failing the whole folder. So is a named pipe, which is no file (`SpecialFile`).
            guard let values = try? child.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true,
                  values.isDirectory == true || values.isRegularFile == true, let childPath = try? directory.appending(child.lastPathComponent) else { return nil }
            return VaultEntry(path: childPath, isDirectory: values.isDirectory == true, size: values.fileSize ?? 0,
                              modified: values.contentModificationDate ?? .distantPast, created: values.creationDate)
        }
        return sortOrder.sorted(entries)
    }

    /// Whether `children` failed because `folder` is not there, or a file has its name; a folder that is there could not
    /// be read. A file fails with the error of an unreadable folder, so what is there is looked at.
    static func isMissing(_ folder: VaultPath, in root: URL, error: any Error) -> Bool {
        switch (error as? CocoaError)?.code {
        case .fileReadNoSuchFile, .fileNoSuchFile: return true
        case .fileReadUnknown:
            guard let location = try? folder.url(in: root) else { return false } // Outside the vault: the failure stands.
            var isFolder: ObjCBool = false
            return !FileManager.default.fileExists(atPath: location.path, isDirectory: &isFolder) || !isFolder.boolValue
        default: return false
        }
    }

    /// The folders in `directory` as Obsidian lists a configuration folder (`.obsidian/plugins`):
    /// every one whose name does not start with a dot, sorted by name. Not as `children` lists
    /// a folder, which also leaves out items macOS marks hidden (`UF_HIDDEN`): in a vault iCloud
    /// Drive syncs everything inside `.obsidian` can carry that mark, and then no plugin was
    /// listed (HUNT-322). Symbolic links stay out.
    static func foldersAsObsidianListsThem(in directory: VaultPath, root: URL) throws -> [VaultPath] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.url(in: root).path)
        return names.filter { name in !name.hasPrefix(".") }.compactMap { name -> VaultPath? in
            guard let path = try? directory.appending(name), // A name no vault path can hold is left out.
                  let values = try? root.appendingPathComponent(path.rawValue).resourceValues(forKeys: keys), // Gone since the listing: left out.
                  values.isDirectory == true, values.isSymbolicLink != true else { return nil }
            return path
        }.sorted { firstPath, secondPath in firstPath.rawValue < secondPath.rawValue }
    }

    /// Every name in a configuration folder (`.obsidian/graphite-templates`), dot names included, as the file system lists
    /// them: not as `children` lists a folder, for the reason above (HUNT-322).
    static func namesInConfigurationFolder(_ directory: VaultPath, root: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.url(in: root).path)
    }
}
