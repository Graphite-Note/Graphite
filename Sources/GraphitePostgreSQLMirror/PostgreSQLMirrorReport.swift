/**
 * File: PostgreSQLMirrorReport.swift
 * ----------------------------------
 * Layer: PostgreSQL Mirror
 * Description: What one copy of a vault into PostgreSQL did.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

/// What one copy did.
public struct PostgreSQLMirrorReport: Equatable, Sendable {
    /// The vault's notes in the database once the copy committed.
    public let copiedNoteCount: Int
    public let writtenNoteCount: Int
    public let deletedNoteCount: Int
    /// Notes whose links were written again.
    public let rewrittenLinkSourceCount: Int
    /// Whether the notes have a PostGIS point (`geometry`) beside their latitude and longitude.
    public let hasGeometry: Bool
    /// False when nothing had changed in the index since the last copy, which then did not
    /// connect to the server.
    public let didConnect: Bool
    public let elapsedSeconds: Double
    /// The rows this copy left in the database, to give with the vault's next copy (`MirroredVault.lastCopy`).
    public let vaultCopy: MirroredVaultCopy
}
