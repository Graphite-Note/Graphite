/**
 * File: VaultIndexRecovery.swift
 * ------------------------------
 * Layer: Index
 * Description: Opening the index database, making it again when it is damaged, and what is said when the disk refuses it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// The index at `databaseURL`. A database that cannot be used because it is damaged (not a
    /// database, malformed, or half-migrated) is deleted with its journal files and made again:
    /// it is a cache of the vault, and the next scan fills it, so it must not lock the vault out.
    /// Anything else (another process holding the lock, a full disk, no permission) is thrown
    /// with the file untouched.
    public static func openRebuildingIfDamaged(databaseURL: URL, cloudFileStatus: CloudFileStatus = .live,
                                               drawingRecordings: DrawingRecordingReader = .none) throws -> VaultIndex {
        do {
            return try VaultIndex(databaseURL: databaseURL, cloudFileStatus: cloudFileStatus, drawingRecordings: drawingRecordings)
        } catch let error where isDamagedDatabase(error) {
            for suffix in ["", "-wal", "-shm"] {
                let location = URL(fileURLWithPath: databaseURL.path + suffix)
                guard FileManager.default.fileExists(atPath: location.path) else { continue }
                try FileManager.default.removeItem(at: location)
            }
            return try VaultIndex(databaseURL: databaseURL, cloudFileStatus: cloudFileStatus, drawingRecordings: drawingRecordings)
        }
    }

    /// Whether opening failed because of what is in the file, which a new file cures, and not
    /// because of the moment or the machine (a lock, no space, no permission), which it does not.
    static func isDamagedDatabase(_ error: any Error) -> Bool {
        guard let databaseError = error as? DatabaseError else { return false }
        switch databaseError.resultCode {
        case .SQLITE_NOTADB, .SQLITE_CORRUPT, .SQLITE_ERROR, .SQLITE_CONSTRAINT: return true
        default: return false
        }
    }
}

/// What a person is told when the disk would not take or give the index, as while it is full: the database's own words are
/// a code and the statement it was at.
extension DatabaseError: DiskRefusalTelling {
    public var messageOfDiskRefusal: String? {
        switch resultCode {
        case .SQLITE_FULL:
            "There is not enough free space on the disk for Graphite's index of this vault. Free some space, then try again."
        case .SQLITE_IOERR, .SQLITE_CANTOPEN, .SQLITE_READONLY:
            "Graphite's index of this vault could not be read or written. Check that the disk has free space, then try again."
        default: nil
        }
    }
}
