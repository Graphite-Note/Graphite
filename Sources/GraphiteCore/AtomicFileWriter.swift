/**
 * File: AtomicFileWriter.swift
 * ----------------------------
 * Layer: Core
 * Description: File revisions, and coordinated reads, whole-or-nothing writes and appends of the person's files, each
 *              write recorded on Graphite's own presenter so macOS's report of it is not taken for another app's change,
 *              and every new name written in Unicode's composed form (NFC); and the bytes of a large file another
 *              program may write meanwhile.
 *
 * Authors: Bahey Shalash
 * Version: 0.21
 * Date: 31/12/2026
 */

import Foundation
import CryptoKit
import Synchronization

public struct FileRevision: Codable, Equatable, Sendable {
    public let digest: String
    public let size: UInt64
    public static func of(_ data: Data) -> Self {
        Self(digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), size: UInt64(data.count))
    }
    /// The revision of the file at `url`, read a megabyte at a time. Each part read is autoreleased, so each is let go
    /// in a pool of its own: left to the caller's pool, they all stayed until the read returned, as much memory as the
    /// file (97 MB more while a 97 MB PDF opened, Docs/Memory-and-speed-iPad-todo.md section 5).
    public static func read(_ url: URL) throws -> Self {
        try SpecialFile.refuse(url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() } // Closing a file only read loses nothing.
        var hash = SHA256()
        var size: UInt64 = 0
        while true {
            let partSize = try autoreleasepool { () throws -> Int in
                guard let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty else { return 0 }
                hash.update(data: bytes)
                return bytes.count
            }
            guard partSize > 0 else { break }
            size += UInt64(partSize)
        }
        return Self(digest: hash.finalize().map { String(format: "%02x", $0) }.joined(), size: size)
    }
}

/// Reads files Graphite does not own, such as those of the vault.
///
/// A mapped file takes memory only for the pages looked at, but it is the file itself: when another program shortens it
/// where it stands, as LaTeX does with the PDF it writes, reading past the new end stops the app (`SIGBUS`, HUNT-1253).
/// So a large file is mapped from a clone, which shares the file's blocks and never changes, and a small one is read.
public enum SteadyFileBytes {
    /// Up to this size a file is read as it is, which costs less than a clone.
    private static let largestFileRead = 256 * 1_024

    /// The bytes the file at `location` holds now.
    public static func read(_ location: URL) throws -> Data {
        try read(location, cloningInto: FileManager.default.temporaryDirectory)
    }

    static func read(_ location: URL, cloningInto folder: URL) throws -> Data {
        try SpecialFile.refuse(location)
        if let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= largestFileRead {
            return try Data(contentsOf: location)
        }
        let clone = folder.appendingPathComponent("Reading-\(UUID().uuidString)", isDirectory: false)
        guard clonefile(location.path, clone.path, 0) == 0 else {
            // Another disk, or one without clones: mapped where the system calls that safe, as a copy could be gigabytes.
            return try Data(contentsOf: location, options: .mappedIfSafe)
        }
        // The mapping keeps the clone's bytes once its name is gone, so nothing is left behind.
        defer { try? FileManager.default.removeItem(at: clone) } // One that stays is in the temporary folder, which the system empties.
        return try Data(contentsOf: clone, options: .alwaysMapped)
    }
}

public struct FileSnapshot: Sendable {
    public let data: Data
    public let revision: FileRevision
}

public enum WriteExpectation: Sendable { case absent, revision(FileRevision) }

/// A presenter told of each write made through a coordinator that names it. macOS does not
/// reliably keep a presenter's own coordinated writes from it: about a second later it may
/// report them as changes all the same (HUNT-368), so the presenter keeps what each write
/// left and lets a report go when the file still matches it.
public protocol OwnWriteRecording: AnyObject, Sendable {
    func recordOwnWrite(at url: URL)
}

/// All synchronous work belongs on a worker actor, never the main actor.
/// Revision comparison and replacement share one coordinated write accessor.
public struct AtomicFileWriter: Sendable {
    /// What a coordinated write throws when the file provider never runs it.
    private static let writeAccessRefused = GraphiteError.unavailable("The file provider did not grant write access.")

    /// Graphite's own vault presenter. Coordinating with it keeps Graphite's writes
    /// from being reported back to Graphite as external changes.
    private let filePresenter: (any NSFilePresenter & Sendable)?
    /// Reads a coordinated file's bytes. A file still in the cloud is downloaded by its read, which
    /// waits; a test gives a file provider of its own, whose downloads take as long as it says.
    private let readContents: @Sendable (URL) throws -> Data
    /// Flushes the folder a replaced file is in (`flushToPermanentStorage(directoryOf:)`); a test looks at what is
    /// recorded by then.
    private let flushFolder: @Sendable (_ location: URL) -> Void
    /// Reads what the file to be replaced holds; a test has another program write it right after.
    let readRevision: @Sendable (_ location: URL) throws -> FileRevision
    /// Exchanges the file with its new version; a test has another program write it right before.
    let exchangeFiles: FileExchange.Step

    public init(filePresenter: (any NSFilePresenter & Sendable)? = nil) {
        self.init(filePresenter: filePresenter, readContents: { location in try Data(contentsOf: location) })
    }

    init(filePresenter: (any NSFilePresenter & Sendable)?, readContents: @escaping @Sendable (URL) throws -> Data,
         flushFolder: @escaping @Sendable (_ location: URL) -> Void = { location in flushToPermanentStorage(directoryOf: location) },
         readRevision: @escaping @Sendable (_ location: URL) throws -> FileRevision = { location in try FileRevision.read(location) },
         exchangeFiles: @escaping FileExchange.Step = FileExchange.bySystem) {
        self.filePresenter = filePresenter
        self.readContents = readContents
        self.flushFolder = flushFolder
        self.readRevision = readRevision
        self.exchangeFiles = exchangeFiles
    }

    public func makeCoordinator() -> NSFileCoordinator { NSFileCoordinator(filePresenter: filePresenter) }

    /// Tells Graphite's presenter what a write coordinated with it left at `location`. Called as soon as the file is in
    /// place, before the drive's cache is flushed: on a busy device the flush takes long enough for macOS to report the
    /// file meanwhile, and a report of a write not recorded yet passed for another app's change (HUNT-368).
    private func recordOwnWrite(at location: URL) {
        (filePresenter as? any OwnWriteRecording)?.recordOwnWrite(at: location)
    }

    /// Gives the file at `location` these dates. Importers mark each imported note with its source's
    /// time, and on importing again tell a note edited since (a later date) from one nothing has
    /// touched (the same date). Only the file's metadata changes, under coordination, so a sync
    /// provider sees a change of dates, not of contents.
    public func setFileTimes(modified: Date?, created: Date?, at location: URL) throws {
        var attributes: [FileAttributeKey: Any] = [:]
        if let modified { attributes[.modificationDate] = modified }
        if let created { attributes[.creationDate] = created }
        guard !attributes.isEmpty else { return }
        var coordinationError: NSError?
        var settingError: (any Error)?
        makeCoordinator().coordinate(writingItemAt: location, options: .contentIndependentMetadataOnly, error: &coordinationError) { coordinatedLocation in
            do {
                try FileManager.default.setAttributes(attributes, ofItemAtPath: coordinatedLocation.path)
                recordOwnWrite(at: coordinatedLocation)
            } catch {
                settingError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let settingError { throw settingError }
    }

    public func read(_ url: URL, maximumBytes: Int? = nil) throws -> FileSnapshot {
        try readingCoordinated(url) { location in try snapshot(at: location, maximumBytes: maximumBytes) }
    }

    /// How many files of one coordination `readTogether` reads at once. A file still in the cloud is
    /// downloaded by its read, which waits for it: read one after another, a rename's 100 linking notes
    /// waited for 100 downloads in a row whenever the file provider had not been asked for them first.
    static let filesReadAtOnce = 16

    /// Reads files as `read` does, under one file coordination for all of them: a coordination
    /// per file took about 0.75 ms, most of the time a rename's plan spent reading 430 notes.
    /// The results are in the order of `urls`. The files are read side by side, `filesReadAtOnce`
    /// at a time, so the downloads of those still in the cloud overlap. When the coordination as a
    /// whole fails, each file is read under its own, so one file's failure costs only that file.
    public func readTogether(_ urls: [URL], maximumBytes: Int? = nil) async -> [Result<FileSnapshot, any Error>] {
        guard !urls.isEmpty else { return [] }
        // The coordination would wait for a named pipe among them, and none of the files would be read.
        guard !urls.contains(where: { url in SpecialFile.isAt(url) }) else {
            return urls.map { url in Result { try read(url, maximumBytes: maximumBytes) } }
        }
        let intents = urls.map { url in NSFileAccessIntent.readingIntent(with: url, options: []) }
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        let coordinatedReadings: [Result<FileSnapshot, any Error>]? = await withCheckedContinuation { continuation in
            makeCoordinator().coordinate(with: intents, queue: queue) { coordinationError in
                guard coordinationError == nil else { continuation.resume(returning: nil); return }
                // Each file is read through its intent's URL, which follows a move reported during coordination.
                continuation.resume(returning: readSideBySide(intents.map(\.url), maximumBytes: maximumBytes))
            }
        }
        if let coordinatedReadings { return coordinatedReadings }
        return urls.map { url in Result { try read(url, maximumBytes: maximumBytes) } }
    }

    /// Reads `locations`, already coordinated, `filesReadAtOnce` at a time, and returns once all are
    /// read, before the coordination ends. The results are in the order of `locations`.
    private func readSideBySide(_ locations: [URL], maximumBytes: Int?) -> [Result<FileSnapshot, any Error>] {
        let readings = Mutex([Result<FileSnapshot, any Error>?](repeating: nil, count: locations.count))
        let readers = OperationQueue()
        readers.qualityOfService = .userInitiated
        readers.maxConcurrentOperationCount = Self.filesReadAtOnce
        for (position, location) in locations.enumerated() {
            readers.addOperation {
                let reading = Result { try snapshot(at: location, maximumBytes: maximumBytes) }
                readings.withLock { readings in readings[position] = reading }
            }
        }
        readers.waitUntilAllOperationsAreFinished()
        return readings.withLock { readings in readings.map { reading in reading ?? .failure(CocoaError(.fileReadUnknown)) } } // Every operation ran.
    }

    /// The file at `location`, already coordinated, refused when it is larger than `maximumBytes`.
    private func snapshot(at location: URL, maximumBytes: Int?) throws -> FileSnapshot {
        if let maximumBytes {
            let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= maximumBytes else { throw GraphiteError.oversized("This file exceeds the current editor's memory budget.") }
        }
        let data = try readContents(location)
        return FileSnapshot(data: data, revision: FileRevision.of(data))
    }

    /// Runs `body` on `url` under a coordinated read.
    public func readingCoordinated<Value>(_ url: URL, _ body: (URL) throws -> Value) throws -> Value {
        try SpecialFile.refuse(url)
        var coordinationError: NSError?
        var readResult: Result<Value, Error>?
        makeCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { location in
            readResult = Result { try body(location) }
        }
        if let coordinationError { throw coordinationError }
        guard let readResult else { throw GraphiteError.unavailable("The file provider did not grant access.") }
        return try readResult.get()
    }

    /// Adds `data` at the end of the file at `url`, made empty first when nothing is there, under a coordinated
    /// write. Unlike `write`, the file is changed in place, so a file larger than memory can be written piece by
    /// piece: a reader may see it partly written, as with Obsidian's `appendBinary`. A write that fails part way, on a disk
    /// that is full, leaves the file as it was: a part of the text would be taken for the whole.
    public func append(_ data: Data, to url: URL) throws {
        try append(data, to: url) { file, data in try file.write(contentsOf: data) }
    }

    /// `append(_:to:)` with the write of the bytes; a test has the disk fill up part way.
    func append(_ data: Data, to url: URL, writingBytes: (_ file: FileHandle, _ data: Data) throws -> Void) throws {
        try SpecialFile.refuse(url)
        var coordinationError: NSError?
        var appendResult: Result<Void, Error>?
        makeCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { destination in
            appendResult = Result {
                let isNew = !FileManager.default.fileExists(atPath: destination.path)
                if isNew { try ComposedFileNames.createEmptyFile(at: destination) }
                let handle = try FileHandle(forWritingTo: destination)
                defer { try? handle.close() } // Closed below after a write; a failed write is already reported.
                let earlierLength = try handle.seekToEnd()
                do {
                    try writingBytes(handle, data)
                } catch {
                    if isNew { unlink(destination.path) } else {
                        try? handle.truncate(atOffset: earlierLength) // Shortening needs no space; the failed write is what is told.
                        recordOwnWrite(at: destination)
                    }
                    throw error
                }
                try handle.close()
                recordOwnWrite(at: destination)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let appendResult else { throw Self.writeAccessRefused }
        try WriteFailure.naming(url) { try appendResult.get() }
    }

    /// - Parameter flushesDriveCache: False when the caller flushes the drive's cache itself
    ///   once after several writes (`flushToPermanentStorage(foldersOf:)`), as a rename's
    ///   link updates do. The staged bytes are still ordered before the rename either way.
    @discardableResult
    public func write(_ data: Data, to url: URL, expecting: WriteExpectation, flushesDriveCache: Bool = true) throws -> FileRevision {
        try replace(url, expecting: expecting, flushesDriveCache: flushesDriveCache) { staging in try data.write(to: staging) }
    }

    @discardableResult
    public func replace(_ url: URL, expecting: WriteExpectation, flushesDriveCache: Bool = true,
                        produce: (URL) throws -> Void) throws -> FileRevision {
        try SpecialFile.refuse(url)
        let stagingDirectory = Self.stagingDirectory(for: url)
        let staging = (stagingDirectory ?? url.deletingLastPathComponent()).appendingPathComponent(".\(UUID().uuidString).tmp")
        var keepsStaging = false
        defer { if !keepsStaging { try? FileManager.default.removeItem(at: stagingDirectory ?? staging) } }
        try WriteFailure.naming(url) {
            try produce(staging)
            try Self.flushBeforeLaterWrites(staging)
        }
        let revision = try FileRevision.read(staging)
        var coordinationError: NSError?
        var replacementResult: Result<Void, Error>?
        makeCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destination in
            replacementResult = Result {
                let exists = FileManager.default.fileExists(atPath: destination.path)
                var isReplaced = false
                switch expecting {
                case .absent: guard !exists else { throw GraphiteError.conflict }
                case .revision(let previous):
                    guard exists else { throw GraphiteError.conflict }
                    isReplaced = try exchange(destination, withFileAt: staging, in: stagingDirectory, expecting: previous, keepsStaging: &keepsStaging)
                }
                if !exists {
                    try ComposedFileNames.moveItem(at: staging, to: destination)
                } else if !isReplaced {
                    try Self.replaceItem(at: destination, withItemAt: staging)
                }
                recordOwnWrite(at: destination)
                if flushesDriveCache { flushFolder(destination) }
            }
        }
        if let coordinationError { throw coordinationError }
        guard let replacementResult else { throw Self.writeAccessRefused }
        try WriteFailure.naming(url) { try replacementResult.get() }
        return revision
    }

    /// The system's own replacement, which gives the new file the tags, dates and rights of the one it replaces.
    static func replaceItem(at location: URL, withItemAt staging: URL) throws {
        _ = try FileManager.default.replaceItemAt(location, withItemAt: staging)
    }

    /// A private folder on the destination's volume, so the staged file moves into place by
    /// renaming. Outside the vault, a staged file left by a crash or a terminated app never
    /// syncs to other devices, and it needs no coordination with the vault's file provider.
    /// Nil when the system offers none there (some network volumes); staging then falls
    /// back to a hidden file beside the destination.
    private static func stagingDirectory(for url: URL) -> URL? {
        try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
    }

    /// Orders the staged bytes before the rename that publishes them (`F_BARRIERFSYNC`), so
    /// after a power loss the destination holds the old or the new file, never a truncated
    /// one. Plain `fsync` leaves the data in the drive's cache on Apple platforms. File
    /// systems without barriers fall back to `fsync`. The file is opened for reading: both
    /// flushes work on any descriptor, and a copy of a read-only file keeps its permissions.
    static func flushBeforeLaterWrites(_ staging: URL) throws {
        let handle = try FileHandle(forReadingFrom: staging)
        defer { try? handle.close() }
        if fcntl(handle.fileDescriptor, F_BARRIERFSYNC) == -1 { try handle.synchronize() }
    }

    /// Flushes the drive's cache after the rename (`F_FULLFSYNC` on the folder), so a save is
    /// on permanent storage when it is reported. It costs a few milliseconds per save, off
    /// the main thread. Best effort: the replacement has already happened, and a file system
    /// that cannot flush this way keeps the new file all the same.
    private static func flushToPermanentStorage(directoryOf location: URL) {
        let directoryDescriptor = open(location.deletingLastPathComponent().path, O_RDONLY)
        guard directoryDescriptor >= 0 else { return }
        _ = fcntl(directoryDescriptor, F_FULLFSYNC)
        close(directoryDescriptor)
    }

    /// Flushes the drive's cache once for writes made without it (`flushesDriveCache: false`).
    /// `F_FULLFSYNC` empties the whole drive's cache, so one folder per volume is flushed.
    public static func flushToPermanentStorage(foldersOf locations: some Sequence<URL>) {
        var flushedVolumes = Set<String>()
        for location in locations {
            let folder = location.deletingLastPathComponent()
            let volumeIdentifier = try? folder.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier // Unnamed: told apart by its folder.
            let volume = volumeIdentifier.map { identifier in String(describing: identifier) } ?? folder.path
            guard flushedVolumes.insert(volume).inserted else { continue }
            flushToPermanentStorage(directoryOf: location)
        }
    }
}

public extension AtomicFileWriter {
    /// Copies another file into place, reading the source under coordination too.
    /// - Parameter flushesDriveCache: As for `write(_:to:expecting:flushesDriveCache:)`.
    @discardableResult
    func copy(from source: URL, to destination: URL, expecting: WriteExpectation, flushesDriveCache: Bool = true) throws -> FileRevision {
        try SpecialFile.refuse(source)
        return try replace(destination, expecting: expecting, flushesDriveCache: flushesDriveCache) { staging in
            var coordinationError: NSError?
            var copyResult: Result<Void, Error>?
            makeCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { coordinatedSource in
                copyResult = Result { try FileManager.default.copyItem(at: coordinatedSource, to: staging) }
            }
            if let coordinationError { throw coordinationError }
            guard let copyResult else { throw GraphiteError.unavailable("Cannot read the file to copy.") }
            try copyResult.get()
            Self.makeMovable(staging)
        }
    }

    /// A copy of a file locked in the Finder is locked too: it could not be put in its place, nor thrown away, and there
    /// nobody could write in it. A folder without the right to write in it cannot be moved either. What the copy was made of
    /// stays as it is.
    private static func makeMovable(_ copy: URL) {
        unlock(copy)
        var status = stat()
        guard lstat(copy.path, &status) == 0, status.st_mode & S_IFMT == S_IFDIR, status.st_mode & S_IWUSR == 0 else { return }
        chmod(copy.path, status.st_mode & 0o7777 | S_IWUSR) // One refused is told by the move that follows.
    }

    private static func unlock(_ copy: URL) {
        guard (try? copy.resourceValues(forKeys: [.isUserImmutableKey]))?.isUserImmutable == true else { return } // Not told: the move that follows says so.
        var unlocked = URLResourceValues()
        unlocked.isUserImmutable = false
        var copy = copy
        try? copy.setResourceValues(unlocked) // A lock that stays is told by the move that follows.
    }

    /// Copies a folder with everything in it, or a file that is a folder on the disk, to a place where nothing is yet.
    /// It has no `FileRevision`, which is of one file's bytes, so `copy(from:to:expecting:)` cannot copy it. Named pipes and
    /// sockets in it are left out (`SpecialFile`).
    func copyFolder(from source: URL, to destination: URL) throws {
        let stagingDirectory = Self.stagingDirectory(for: destination)
        let staging = (stagingDirectory ?? destination.deletingLastPathComponent()).appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: stagingDirectory ?? staging) } // Gone already once the folder is in place.
        var coordinationError: NSError?
        var copyResult: Result<Void, Error>?
        makeCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { coordinatedSource in
            copyResult = Result { try SpecialFile.copyItemLeavingOutSpecialFiles(at: coordinatedSource, to: staging) }
        }
        if let coordinationError { throw coordinationError }
        guard let copyResult else { throw GraphiteError.unavailable("Cannot read the folder to copy.") }
        try WriteFailure.naming(destination) { try copyResult.get() }
        Self.makeMovable(staging)
        var moveResult: Result<Void, Error>?
        makeCoordinator().coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { location in
            moveResult = Result {
                guard !FileManager.default.fileExists(atPath: location.path) else { throw GraphiteError.conflict }
                try ComposedFileNames.moveItem(at: staging, to: location)
                recordOwnWrite(at: location)
                flushFolder(location)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let moveResult else { throw Self.writeAccessRefused }
        try WriteFailure.naming(destination) { try moveResult.get() }
    }

    func createDirectory(at url: URL) throws {
        var coordinationError: NSError?
        var creationResult: Result<Void, Error>?
        makeCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { location in
            creationResult = Result {
                try ComposedFileNames.createDirectory(at: location)
                recordOwnWrite(at: location)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let creationResult else { throw GraphiteError.unavailable("The file provider did not allow creating the folder.") }
        try WriteFailure.naming(url) { try creationResult.get() }
    }
}

/// Gives every name Graphite makes in the vault the composed spelling (NFC) on disk.
///
/// Foundation's file calls hand the system a URL's file-system representation, and Apple's
/// platforms decompose it: `Data.write(to:)`, `FileManager.moveItem`, `copyItem` and
/// `createDirectory` leave “Café” on disk as “Cafe” and a combining accent (U+0301). APFS
/// finds the file under either spelling, but tools that compare the bytes do not: git, Obsidian
/// on another system, sync to a file system that keeps both. POSIX calls given a Swift string
/// keep its bytes, so the names here go through `renamex_np`, `mkdir` and `open` with the path
/// composed.
///
/// Replacing a file that is already there keeps the name it has on disk, so a vault whose
/// files were written decomposed keeps them as they are; `VaultPath` composes the names it
/// reads, so links and the index find them all the same.
public enum ComposedFileNames {
    /// The path of `location` with its text composed. APFS and HFS+ look folders up in
    /// either form, so composing the folders above the new name changes nothing there.
    static func composedPath(of location: URL) -> String {
        location.path.precomposedStringWithCanonicalMapping
    }

    /// Whether the name of `location` reads differently composed and decomposed, the only
    /// names Foundation writes in the wrong form. A file URL already reports its name
    /// decomposed, so both forms are made from it.
    static func hasComposableName(_ location: URL) -> Bool {
        let name = location.lastPathComponent
        return !name.precomposedStringWithCanonicalMapping.utf8.elementsEqual(name.decomposedStringWithCanonicalMapping.utf8)
    }

    /// Moves `source` to `destination` in one rename, under the composed name. Never replaces
    /// another item: a change of capitals or of accents alone is allowed, since the volume sees
    /// the same item. Across volumes, or where the volume has no exclusive rename, Foundation
    /// moves it and the name is composed after.
    public static func moveItem(at source: URL, to destination: URL) throws {
        try moveItem(at: source, to: destination) { sourcePath, destinationPath in
            renamex_np(sourcePath, destinationPath, UInt32(RENAME_EXCL)) == 0 ? nil : errno
        }
    }

    /// `moveItem(at:to:)` with the volume's exclusive rename, which gives its error, or nil when it renamed. A test answers
    /// for a volume in another format.
    static func moveItem(at source: URL, to destination: URL, renamingExclusively: (_ sourcePath: String, _ destinationPath: String) -> Int32?) throws {
        guard let renameFailure = renamingExclusively(source.path, composedPath(of: destination)) else { return }
        // A volume in Mac OS Extended format says the name is taken when only its capitals change: by the item itself.
        if renameFailure == EEXIST, isSameName(source, destination), rename(source.path, composedPath(of: destination)) == 0 { return }
        guard renameFailure == EXDEV || renameFailure == ENOTSUP || renameFailure == EINVAL else {
            throw POSIXError(POSIXErrorCode(rawValue: renameFailure) ?? .EIO)
        }
        try FileManager.default.moveItem(at: source, to: destination)
        composeName(at: destination)
    }

    /// Whether `destination` is `source` itself under a name that differs in capitals or accents alone. A symbolic link is
    /// looked at itself: a link named "note" that leads to "Note" beside it is another item, which a rename would replace.
    private static func isSameName(_ source: URL, _ destination: URL) -> Bool {
        guard source.deletingLastPathComponent().path == destination.deletingLastPathComponent().path,
              source.lastPathComponent.compare(destination.lastPathComponent, options: .caseInsensitive) == .orderedSame else { return false }
        var sourceStatus = stat(), destinationStatus = stat()
        guard lstat(source.path, &sourceStatus) == 0, lstat(destination.path, &destinationStatus) == 0 else { return false }
        return sourceStatus.st_dev == destinationStatus.st_dev && sourceStatus.st_ino == destinationStatus.st_ino
    }

    /// Copies `source` to `destination` with Foundation, then composes the copy's name.
    /// A folder's contents keep the names they have on disk.
    public static func copyItem(at source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
        composeName(at: destination)
    }

    /// Makes the folder at `location` and any missing folder above it, each under its composed
    /// name; nothing happens when the folder is there.
    public static func createDirectory(at location: URL) throws {
        var missingFolders: [URL] = []
        var folder = location.standardizedFileURL
        var isDirectory: ObjCBool = false
        while !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) {
            missingFolders.append(folder)
            let parent = folder.deletingLastPathComponent()
            guard parent.path != folder.path else { break }
            folder = parent
        }
        if missingFolders.isEmpty, !isDirectory.boolValue {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: location.path])
        }
        for missingFolder in missingFolders.reversed() where mkdir(composedPath(of: missingFolder), 0o777) != 0 {
            let creationFailure = errno
            // Made meanwhile by someone else: what was asked for is there.
            guard creationFailure == EEXIST, FileManager.default.fileExists(atPath: missingFolder.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw POSIXError(POSIXErrorCode(rawValue: creationFailure) ?? .EIO)
            }
        }
    }

    /// Makes an empty file at `location` under its composed name; fails when something is there.
    public static func createEmptyFile(at location: URL) throws {
        let descriptor = open(composedPath(of: location), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        close(descriptor)
    }

    /// Renames the item Foundation just made at `location` to the composed spelling of its
    /// name. Best effort: the item is in place and found under either spelling, so a volume
    /// that refuses the rename leaves the name as Foundation wrote it.
    static func composeName(at location: URL) {
        guard hasComposableName(location) else { return }
        _ = renamex_np(location.path.decomposedStringWithCanonicalMapping, composedPath(of: location), UInt32(RENAME_EXCL))
    }
}

extension SpecialFile {
    /// Copies `source` as `FileManager` does, without the special files in a folder: a copy of one fails, and with it the copy
    /// of the whole folder, as that of a project whose `.git` holds the socket of a running program.
    static func copyItemLeavingOutSpecialFiles(at source: URL, to destination: URL) throws {
        try refuse(source)
        let fileManager = FileManager()
        let choice = CopiedItems()
        fileManager.delegate = choice // Held weakly: `choice` lives until the copy has ended.
        try withExtendedLifetime(choice) { try fileManager.copyItem(at: source, to: destination) }
    }

    private final class CopiedItems: NSObject, FileManagerDelegate {
        func fileManager(_ fileManager: FileManager, shouldCopyItemAt source: URL, to destination: URL) -> Bool {
            !SpecialFile.isAt(source, followsLinks: false)
        }
    }
}
