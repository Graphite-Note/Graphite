/**
 * File: VaultIndexCheckpoints.swift
 * ---------------------------------
 * Layer: Index
 * Description: How often SQLite moves what was written from the index's log into the index itself: seldom while a scan
 *              writes batch after batch, as SQLite does by itself otherwise.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GRDB

extension VaultIndex {
    /// Pages of 4 KB in the log at which a commit moves them into the index: SQLite's own number, and one for a scan with
    /// much to write. Each move waits for the disk, which was a third of the first scan of a vault. A commit is in the
    /// log as before, so nothing more is lost if the app is stopped.
    private static let usualCheckpointPageCount = 1_000
    static let scanCheckpointPageCount = 4_000

    static func spaceCheckpoints(of databasePool: DatabasePool) throws {
        try databasePool.writeWithoutTransaction { database in try database.execute(sql: "PRAGMA wal_autocheckpoint = \(scanCheckpointPageCount)") }
    }

    /// Goes back to SQLite's number and moves what the scan left in the log, as far as no reader still needs it.
    static func endSpacedCheckpoints(of databasePool: DatabasePool) throws {
        try databasePool.writeWithoutTransaction { database in
            try database.execute(sql: "PRAGMA wal_autocheckpoint = \(usualCheckpointPageCount)")
            try database.execute(sql: "PRAGMA wal_checkpoint(PASSIVE)")
        }
    }
}
