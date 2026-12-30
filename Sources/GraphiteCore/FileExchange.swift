/**
 * File: FileExchange.swift
 * ------------------------
 * Layer: Core
 * Description: The last step of a save on this device's own storage: the new version and the file change places in one step,
 *              and what came out is looked at, so a version another program wrote in that moment is put back, not lost.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation

/// Replaces a file by exchanging it with its new version (`RENAME_SWAP`). The system's own replacement (`AtomicFileWriter.replaceItem`) makes the same
/// exchange, but then throws away what came out unseen: a version another program wrote since the file was compared
/// (1.5 ms or so) went with it (HUNT-1990).
enum FileExchange {
    /// Exchanges two files; nil when done, else the error's number. A test has another program write just before.
    typealias Step = @Sendable (_ stagedPath: String, _ destinationPath: String) -> Int32?

    static let bySystem: Step = { stagedPath, destinationPath in
        renamex_np(stagedPath, destinationPath, UInt32(RENAME_SWAP)) == 0 ? nil : errno
    }

    /// Another program's version came out and could not be put anywhere else: the staging folder that holds it must stay.
    struct VersionLeftInStaging: Error {}

    /// Puts the file at `staging` in the place of the one at `destination`.
    /// - Parameters:
    ///   - stagingDirectory: The folder of `staging`, outside the vault and on its volume; what comes out is left in it.
    ///   - fileRead: The file as it was when it was compared.
    ///   - holdsWhatIsExpected: Whether the file at a place holds the version this one may replace.
    /// - Returns: False when the storage does not allow it: nothing has changed then, and the caller replaces the file in the usual way.
    /// - Throws: `GraphiteError.conflict` when the file was another version by then, which is in its place again.
    static func replace(_ destination: URL, withFileAt staging: URL, in stagingDirectory: URL, expecting fileRead: FileWriteFingerprint,
                        exchanging: Step, holdsWhatIsExpected: (URL) throws -> Bool) throws -> Bool {
        guard isOnlyOnThisDevice(destination), let prepared = fileLikeTheOne(at: destination, holding: staging, in: stagingDirectory) else { return false }
        let ownVersion = FileWriteFingerprint.read(prepared)
        if let failure = exchanging(prepared.path, destination.path) {
            guard failure != ENOENT else { throw GraphiteError.conflict } // Deleted or moved since it was compared.
            guard rename(prepared.path, staging.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return false
        }
        // What was in the file's place is now at `prepared`.
        if FileWriteFingerprint.read(prepared) == fileRead { return true }
        let isExpectedAfterAll = try? FileWriteFingerprint.ofFile(at: prepared, whileReading: holdsWhatIsExpected) != nil // Unreadable: another version.
        if isExpectedAfterAll == true { return true }
        try putBack(prepared, at: destination, inPlaceOf: ownVersion, exchanging: exchanging)
        throw GraphiteError.conflict
    }

    /// Puts another program's version back in its place, the very file, so a program still writing in it goes on there.
    private static func putBack(_ otherVersion: URL, at destination: URL, inPlaceOf ownVersion: FileWriteFingerprint?, exchanging: Step) throws {
        switch exchanging(otherVersion.path, destination.path) {
        case nil:
            // Now `otherVersion` is the place of what was in the file's: Graphite's own version, whose text the document keeps.
            if FileWriteFingerprint.read(otherVersion) == ownVersion { return }
        case ENOENT?:
            if (try? ComposedFileNames.moveItem(at: otherVersion, to: destination)) != nil { return } // Not free after all: kept beside it.
        case _?:
            break
        }
        // Written once more in between, or its place cannot be had: neither version is thrown away.
        try keepBeside(destination, versionAt: otherVersion)
    }

    private static func keepBeside(_ file: URL, versionAt location: URL) throws {
        let folder = file.deletingLastPathComponent(), fileExtension = file.pathExtension
        let stem = ConflictCopyName.stem(forVersionOf: file.deletingPathExtension().lastPathComponent, deviceName: nil, date: .now, isNote: true)
        let suffix = fileExtension.isEmpty ? "" : "." + fileExtension
        for number in 0...100 {
            let name = (number == 0 ? stem : "\(stem) \(number)") + suffix
            do {
                return try ComposedFileNames.moveItem(at: location, to: folder.appendingPathComponent(name, isDirectory: false))
            } catch let error as POSIXError where error.code == .EEXIST {
                continue
            } catch {
                break
            }
        }
        throw VersionLeftInStaging()
    }

    /// Whether no file provider keeps the file, iCloud Drive's among them. What those make of a replaced file is only known for
    /// the system's own call, which keeps replacing theirs.
    private static func isOnlyOnThisDevice(_ location: URL) -> Bool {
        let providersFolders: Set = ["Mobile Documents", "CloudStorage", "File Provider Storage"]
        guard providersFolders.isDisjoint(with: location.pathComponents) else { return false }
        guard let values = try? location.resourceValues(forKeys: [.isUbiquitousItemKey]) else { return false } // Unknown: left to the system's call.
        return values.isUbiquitousItem != true // Nil, not false, for a file outside iCloud Drive.
    }

    /// The new version with the tags, dates, rights and owner of the file it replaces, in the staging folder. A clone of the
    /// file is replaced with it there by the system's own call, which gives it exactly what it would give it in the vault.
    /// - Returns: Nil when the volume makes no clones, the file is locked or followed by the system, or something of it would
    ///   be left behind. The new version is still at `staging` then.
    private static func fileLikeTheOne(at destination: URL, holding staging: URL, in stagingDirectory: URL) -> URL? {
        var original = stat()
        guard lstat(destination.path, &original) == 0, original.st_mode & S_IFMT == S_IFREG, original.st_flags == 0 else { return nil }
        let clone = stagingDirectory.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        guard clonefile(destination.path, clone.path, UInt32(CLONE_NOFOLLOW | CLONE_ACL)) == 0 else { return nil }
        if isLike(original, extendedAttributesOf: destination, fileAt: clone),
           (try? AtomicFileWriter.replaceItem(at: clone, withItemAt: staging)) != nil { return clone } // Refused: the usual way says why.
        unlink(clone.path) // One that stays goes with the staging folder.
        return nil
    }

    private static func isLike(_ original: stat, extendedAttributesOf destination: URL, fileAt clone: URL) -> Bool {
        var status = stat()
        guard lstat(clone.path, &status) == 0 else { return false }
        if status.st_gid != original.st_gid {
            guard chown(clone.path, uid_t.max, original.st_gid) == 0, lstat(clone.path, &status) == 0 else { return false }
        }
        guard status.st_uid == original.st_uid, status.st_gid == original.st_gid, status.st_mode == original.st_mode,
              let attributes = extendedAttributeNames(of: destination) else { return false }
        return attributes == extendedAttributeNames(of: clone)
    }

    private static func extendedAttributeNames(of location: URL) -> Set<String>? {
        let byteCount = listxattr(location.path, nil, 0, XATTR_NOFOLLOW)
        guard byteCount >= 0 else { return nil }
        guard byteCount > 0 else { return [] }
        var names = [CChar](repeating: 0, count: byteCount)
        let readByteCount = listxattr(location.path, &names, byteCount, XATTR_NOFOLLOW)
        guard readByteCount >= 0 else { return nil }
        return Set(names.prefix(readByteCount).split(separator: 0).map { name in String(decoding: name.map(UInt8.init(bitPattern:)), as: UTF8.self) })
    }
}

extension AtomicFileWriter {
    /// Compares the file with the version expected, and exchanges it with the staged one where the storage allows that.
    /// - Parameter keepsStaging: Set when the staging folder holds another program's version that fits nowhere else.
    /// - Returns: Whether the file is replaced; if not, it holds the version expected and the staged one is still to go there.
    func exchange(_ destination: URL, withFileAt staging: URL, in stagingDirectory: URL?, expecting previous: FileRevision,
                  keepsStaging: inout Bool) throws -> Bool {
        let holdsWhatIsExpected: (URL) throws -> Bool = { location in try readRevision(location) == previous }
        guard let fileRead = try FileWriteFingerprint.ofFile(at: destination, whileReading: holdsWhatIsExpected) else { throw GraphiteError.conflict }
        // Without a staging folder the staged file is in the vault, where what comes out must not be left.
        guard let stagingDirectory else { return false }
        do {
            if try FileExchange.replace(destination, withFileAt: staging, in: stagingDirectory, expecting: fileRead,
                                        exchanging: exchangeFiles, holdsWhatIsExpected: holdsWhatIsExpected) { return true }
            // What kept it from being exchanged may be that another program has just replaced it.
            if FileWriteFingerprint.read(destination) != fileRead,
               try FileWriteFingerprint.ofFile(at: destination, whileReading: holdsWhatIsExpected) == nil { throw GraphiteError.conflict }
            return false
        } catch is FileExchange.VersionLeftInStaging {
            keepsStaging = true
            throw GraphiteError.conflict
        }
    }
}
