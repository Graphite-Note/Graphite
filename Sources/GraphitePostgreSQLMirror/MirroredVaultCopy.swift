/**
 * File: MirroredVaultCopy.swift
 * -----------------------------
 * Layer: PostgreSQL Mirror
 * Description: Which rows of a database a vault's last copy from this device wrote, to find them again once the vault has another name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// The rows a vault's last copy from this device left in a database: where they are, under which name, and the copy number
/// they had then. The database tells vaults apart by their folder's name alone, so a renamed vault's rows can only be told
/// from another vault's of that name by their copy number: every copy that changes something sets one that no other copy
/// has had, so while it is the same, nobody has written there since.
public struct MirroredVaultCopy: Codable, Hashable, Sendable {
    let host: String
    let port: Int
    let databaseName: String
    let schemaName: String
    /// The name the vault's folder had.
    public let vaultName: String
    let copyNumber: Int64

    init(vaultName: String, copyNumber: Int64, configuration: PostgreSQLMirrorConfiguration) {
        let place = configuration.trimmedForConnection
        host = place.host
        port = place.port
        databaseName = place.databaseName
        schemaName = place.schemaName
        self.vaultName = vaultName
        self.copyNumber = copyNumber
    }

    /// Whether these rows are in the database `configuration` leads to, under another name than `currentName`. Names are
    /// compared as PostgreSQL compares them, by their bytes.
    func isOutdated(byName currentName: String, in configuration: PostgreSQLMirrorConfiguration) -> Bool {
        let place = configuration.trimmedForConnection
        return host == place.host && port == place.port && databaseName == place.databaseName && schemaName == place.schemaName
            && !vaultName.utf8.elementsEqual(currentName.utf8)
    }
}
