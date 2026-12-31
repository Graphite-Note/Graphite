import Foundation
import CryptoKit

/// Obsidian's File recovery: copies of notes taken while they are edited, kept outside the
/// vault so they never sync or clutter it, and so a note can be recovered after a bad edit,
/// an external overwrite, or its deletion.
///
/// Each note has a folder named after a hash of its vault path, holding `path.txt` (the
/// note's path) and one ordinary Markdown file per snapshot, named by its time. Snapshots
/// are user content: they live in Application Support, never in a cache folder.
public struct FileRecoveryStore: Sendable {
    public struct Snapshot: Identifiable, Equatable, Sendable {
        public let location: URL
        public let date: Date
        public var id: URL { location }
    }

    /// A note with snapshots, which may no longer be in the vault.
    public struct RecoverableNote: Identifiable, Equatable, Sendable {
        public let path: VaultPath
        public let latestSnapshotDate: Date
        public var id: VaultPath { path }
    }

    public static let maximumSnapshotsPerNote = 200
    /// Notes larger than this are not copied, to keep the history small.
    public static let maximumSnapshotBytes = 2 * 1_048_576
    /// Of a copy still being written, whose name is hidden and is no date.
    private static var unfinishedCopyExtension: String { "tmp" }

    public let directory: URL
    /// One lock for every store: each window that has the vault open makes its own. Keep the interval check,
    /// publication, pruning and moves together, so one operation cannot undo another.
    static let mutationLock = NSRecursiveLock()

    public init(directory: URL) {
        self.directory = directory
    }

    /// The store for a vault, in the app's Application Support folder, or in
    /// `applicationSupportFolder` when one is given (the hosted tests give a temporary one).
    public static func forVault(identifier: UUID, in applicationSupportFolder: URL? = nil) throws -> FileRecoveryStore {
        let support = try applicationSupportFolder
            ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return FileRecoveryStore(directory: support.appendingPathComponent("Graphite/File Recovery", isDirectory: true)
            .appendingPathComponent(identifier.uuidString, isDirectory: true))
    }

    /// Saves a snapshot of `text` for `path`, unless the latest snapshot is newer than
    /// `minimumInterval` or holds the same text. Blank text, as in a note just created, has
    /// nothing to recover and is not copied. Returns whether one was written.
    @discardableResult
    public func takeSnapshot(of text: String, for path: VaultPath, at date: Date = .now, minimumInterval: TimeInterval) throws -> Bool {
        Self.mutationLock.lock()
        defer { Self.mutationLock.unlock() }
        let data = Data(text.utf8), noteDirectory = directory(for: path)
        guard try isWorthCopying(text, holding: data, into: noteDirectory, at: date, minimumInterval: minimumInterval) else { return false }
        if let writtenName = try nameNoteDirectory(noteDirectory, of: path) { try AtomicFileWriter.flushBeforeLaterWrites(writtenName) }
        let newLocation = try publishSnapshot(in: noteDirectory, at: date) { location in
            try AtomicFileWriter().write(data, to: location, expecting: .absent)
        }
        try removeOldestSnapshots(in: noteDirectory, keeping: newLocation)
        return true
    }

    /// Copies several notes, whatever the interval, as before they are deleted; one that cannot be copied is left out.
    /// `takeSnapshot` flushes the drive's cache and coordinates the new file for each note, and 500 notes took 5 to 8
    /// seconds. Here the notes are written beside their places, ordered on the drive together, and then named. They are on
    /// permanent storage only once `flushToPermanentStorage()` returns, which the caller asks for after the last ones.
    /// - Returns: How many copies were written.
    @discardableResult
    public func takeSnapshots(of notes: [(path: VaultPath, text: String)], at date: Date) -> Int {
        Self.mutationLock.lock()
        defer { Self.mutationLock.unlock() }
        var writtenNames: [URL] = []
        let writtenCopies = notes.compactMap { note -> URL? in
            let data = Data(note.text.utf8), noteDirectory = directory(for: note.path)
            let writtenCopy = noteDirectory.appendingPathComponent(".\(UUID().uuidString).\(Self.unfinishedCopyExtension)")
            do {
                guard try isWorthCopying(note.text, holding: data, into: noteDirectory, at: date, minimumInterval: 0) else { return nil }
                if let writtenName = try nameNoteDirectory(noteDirectory, of: note.path) { writtenNames.append(writtenName) }
                try data.write(to: writtenCopy)
            } catch {
                try? FileManager.default.removeItem(at: writtenCopy) // Often not there; this note is left out.
                return nil
            }
            return writtenCopy
        }
        // All written before the first is ordered: the drive then takes them together.
        for writtenName in writtenNames { try? AtomicFileWriter.flushBeforeLaterWrites(writtenName) } // The flush at the end takes it too.
        return writtenCopies.filter { writtenCopy in
            defer { try? FileManager.default.removeItem(at: writtenCopy) } // Not there any more once it has its name.
            do {
                try AtomicFileWriter.flushBeforeLaterWrites(writtenCopy)
                let noteDirectory = writtenCopy.deletingLastPathComponent()
                let newLocation = try publishSnapshot(in: noteDirectory, at: date) { location in
                    do { try FileManager.default.moveItem(at: writtenCopy, to: location) } catch CocoaError.fileWriteFileExists { throw GraphiteError.conflict }
                }
                try? removeOldestSnapshots(in: noteDirectory, keeping: newLocation) // The next copy tries again.
                return true
            } catch { return false }
        }.count
    }

    /// Whether a note's text is neither blank, too large, copied within the interval nor what the latest copy holds.
    private func isWorthCopying(_ text: String, holding data: Data, into noteDirectory: URL, at date: Date, minimumInterval: TimeInterval) throws -> Bool {
        guard data.count <= Self.maximumSnapshotBytes, !text.allSatisfy(\.isWhitespace) else { return false }
        let existing = try snapshots(inNoteDirectory: noteDirectory)
        // A copy dated in the future, after the clock was changed, neither holds new ones back nor hides the last one
        // taken since: without the interval, the saves of a few minutes would push out the history of days. A copy's
        // name rounds its time to a millisecond, which may be just after `date`.
        if let latest = existing.first(where: { snapshot in snapshot.date.timeIntervalSince(date) < 0.001 }) {
            if max(date.timeIntervalSince(latest.date), 0) < minimumInterval { return false }
            if (try? Data(contentsOf: latest.location)) == data { return false }
        }
        return true
    }

    /// The oldest go first once a note has too many. The new copy stays, also as the oldest beside copies dated in the future.
    private func removeOldestSnapshots(in noteDirectory: URL, keeping newLocation: URL) throws {
        let otherSnapshots = try snapshots(inNoteDirectory: noteDirectory).filter { snapshot in
            snapshot.location.lastPathComponent != newLocation.lastPathComponent
        }
        for old in otherSnapshots.dropFirst(Self.maximumSnapshotsPerNote - 1) {
            try? FileManager.default.removeItem(at: old.location)
        }
    }

    /// Puts the copies `takeSnapshots` wrote on permanent storage, all with one flush of the drive's cache.
    public func flushToPermanentStorage() {
        AtomicFileWriter.flushToPermanentStorage(foldersOf: [directory])
    }

    /// A note's snapshots, newest first.
    public func snapshots(for path: VaultPath) throws -> [Snapshot] {
        try snapshots(inNoteDirectory: directory(for: path))
    }

    public func text(of snapshot: Snapshot) throws -> String {
        guard let text = String(data: try Data(contentsOf: snapshot.location), encoding: .utf8) else {
            throw GraphiteError.invalidFile("This snapshot is not UTF-8 text.")
        }
        return text
    }

    /// Every note with snapshots, most recently copied first.
    public func recoverableNotes() throws -> [RecoverableNote] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).compactMap { noteDirectory in
            guard let rawPath = try? String(contentsOf: noteDirectory.appendingPathComponent("path.txt"), encoding: .utf8),
                  let path = try? VaultPath(rawPath), let latest = try? snapshots(inNoteDirectory: noteDirectory).first else { return nil }
            return RecoverableNote(path: path, latestSnapshotDate: latest.date)
        }.sorted { first, second in first.latestSnapshotDate > second.latestSnapshotDate }
    }

    /// Removes snapshots older than `historyLength`, and notes left without any. A folder that cannot be listed keeps
    /// everything: what is in it is not known. The lock is held only for a note that has something to remove, so a copy
    /// taken meanwhile, before a note is replaced, does not wait for the whole history to be read.
    public func pruneSnapshots(olderThan historyLength: TimeInterval, now: Date = .now) throws {
        func isOld(_ snapshot: Snapshot) -> Bool { now.timeIntervalSince(snapshot.date) > historyLength }
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        for noteDirectory in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            removeUnfinishedCopies(in: noteDirectory, now: now)
            guard let listed = try? snapshots(inNoteDirectory: noteDirectory), // Not listed: looked at again next time.
                  listed.isEmpty || listed.contains(where: isOld) else { continue }
            Self.mutationLock.lock()
            defer { Self.mutationLock.unlock() }
            for snapshot in (try? snapshots(inNoteDirectory: noteDirectory)) ?? [] where isOld(snapshot) { // Not listed: kept.
                try? FileManager.default.removeItem(at: snapshot.location)
            }
            if let remaining = try? self.snapshots(inNoteDirectory: noteDirectory), remaining.isEmpty { // Not listed: kept.
                try? FileManager.default.removeItem(at: noteDirectory)
            }
        }
    }

    /// What `takeSnapshots` was writing when the app ended, before it had its name. A day later no copy is still being written.
    private func removeUnfinishedCopies(in noteDirectory: URL, now: Date) {
        let files = try? FileManager.default.contentsOfDirectory(at: noteDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) // Next time.
        for file in files ?? [] where file.lastPathComponent.hasPrefix(".") && file.pathExtension == Self.unfinishedCopyExtension {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, // Not known: next time.
                  now.timeIntervalSince(date) > 86_400 else { continue }
            try? FileManager.default.removeItem(at: file) // Next time.
        }
    }

    /// Keeps snapshots with their notes when a note or a folder is renamed or moved.
    public func followMove(from oldPath: VaultPath, to newPath: VaultPath) throws {
        Self.mutationLock.lock()
        defer { Self.mutationLock.unlock() }
        for note in try recoverableNotes() where note.path.isInside(oldPath) {
            try moveSnapshots(from: note.path, to: try note.path.replacingPrefix(oldPath, with: newPath))
        }
    }

    /// Keeps a note's snapshots with it when it is renamed or moved.
    public func moveSnapshots(from oldPath: VaultPath, to newPath: VaultPath) throws {
        Self.mutationLock.lock()
        defer { Self.mutationLock.unlock() }
        let source = directory(for: oldPath)
        guard FileManager.default.fileExists(atPath: source.path), oldPath != newPath else { return }
        let destination = directory(for: newPath)
        if FileManager.default.fileExists(atPath: destination.path) {
            try Data(newPath.rawValue.utf8).write(to: destination.appendingPathComponent("path.txt"), options: .atomic)
            for snapshot in try snapshots(inNoteDirectory: source).reversed() {
                // A deleted note may already have history at the new path. Equal dates
                // do not mean equal content; publish every source before removing it.
                try publishSnapshot(in: destination, at: snapshot.date) { location in
                    _ = try AtomicFileWriter().copy(from: snapshot.location, to: location, expecting: .absent)
                }
            }
            try FileManager.default.removeItem(at: source)
        } else {
            // The path first: a full disk refuses it and leaves the copies under the old path. Moved and then not
            // named, they would be listed under the old path and found under neither.
            try Data(newPath.rawValue.utf8).write(to: source.appendingPathComponent("path.txt"), options: .atomic)
            do { try FileManager.default.moveItem(at: source, to: destination) } catch {
                try? Data(oldPath.rawValue.utf8).write(to: source.appendingPathComponent("path.txt"), options: .atomic) // The move's error counts.
                throw error
            }
        }
    }

    public func removeAllSnapshots() throws {
        Self.mutationLock.lock()
        defer { Self.mutationLock.unlock() }
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    // MARK: Private

    private func directory(for path: VaultPath) -> URL {
        let digest = SHA256.hash(data: Data(path.rawValue.utf8)).map { byte in String(format: "%02x", byte) }.joined()
        return directory.appendingPathComponent(String(digest.prefix(32)), isDirectory: true)
    }

    /// Makes the folder of a note's copies and writes which note it is of, unless it says so already.
    /// - Returns: The file with the name, when it was written. It has to be ordered on the drive before the copy that comes
    ///   after it: a copy whose folder has no name is not found again.
    private func nameNoteDirectory(_ noteDirectory: URL, of path: VaultPath) throws -> URL? {
        try FileManager.default.createDirectory(at: noteDirectory, withIntermediateDirectories: true)
        let location = noteDirectory.appendingPathComponent("path.txt"), name = Data(path.rawValue.utf8)
        guard (try? Data(contentsOf: location)) != name else { return nil } // None yet, or unreadable: written anew.
        try name.write(to: location, options: .atomic)
        return location
    }

    private func snapshots(inNoteDirectory noteDirectory: URL) throws -> [Snapshot] {
        guard FileManager.default.fileExists(atPath: noteDirectory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: noteDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).compactMap { location in
            guard location.pathExtension == "md", let date = Self.date(fromFileName: location.lastPathComponent) else { return nil }
            return Snapshot(location: location, date: date)
        }.sorted { first, second in
            if first.date != second.date { return first.date > second.date }
            return Self.sequenceNumber(in: first.location) > Self.sequenceNumber(in: second.location)
        }
    }

    /// The coordinated absence check protects simultaneous copies as well as successive
    /// snapshots within one millisecond. Suffixes retain the original time and order.
    @discardableResult
    private func publishSnapshot(in noteDirectory: URL, at date: Date, publish: (URL) throws -> Void) throws -> URL {
        let name = Self.fileName(for: date)
        let stem = (name as NSString).deletingPathExtension
        let existing = try snapshots(inNoteDirectory: noteDirectory).filter { snapshot in
            Self.fileName(for: snapshot.date) == name
        }
        var sequenceNumber = existing.map { snapshot in Self.sequenceNumber(in: snapshot.location) }.max() ?? -1
        for _ in 0..<1_000 {
            guard sequenceNumber < Int.max else { break }
            sequenceNumber += 1
            let location = noteDirectory.appendingPathComponent(sequenceNumber == 0 ? name : "\(stem)_\(sequenceNumber).md")
            do {
                try publish(location)
                return location
            } catch GraphiteError.conflict {
                continue
            }
        }
        throw GraphiteError.unavailable("The recovery snapshot could not be saved because its name kept being taken. Existing copies are unchanged.")
    }

    private static func sequenceNumber(in location: URL) -> Int {
        let components = location.deletingPathExtension().lastPathComponent.split(separator: "_", maxSplits: 1)
        return components.count == 2 ? Int(components[1]) ?? 0 : 0
    }

    private static func fileName(for date: Date) -> String {
        // Milliseconds since 1970: sortable, and unambiguous across time zones.
        String(format: "%013.0f", (date.timeIntervalSince1970 * 1000).rounded()) + ".md"
    }

    private static func date(fromFileName name: String) -> Date? {
        let stem = (name as NSString).deletingPathExtension
        guard let timestamp = stem.split(separator: "_", maxSplits: 1).first,
              let milliseconds = Double(timestamp), milliseconds.isFinite else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }
}
