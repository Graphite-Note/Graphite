/**
 * File: FileTreeRowBlocks.swift
 * -----------------------------
 * Layer: UI
 * Description: Cuts the file tree's rows into blocks, which the iPad's and the iPhone's list takes as sections that do not
 *              show, so that a list scrolled far down is laid out without counting every row above the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation

/// Rows of the file tree that follow one another.
///
/// As a list turns or its rows change, SwiftUI finds each row on screen by counting from the first row of its section. In
/// one section of 7,000 rows scrolled to the middle, a turn took 77 to 97 ms of the main thread on the iPad simulator; in
/// blocks it takes 19 to 24 (an app with nothing but the list, 2026-12-27). iPadOS stopped Graphite in the background at
/// that count, as it took the window's picture on a hot iPad (2026-12-26).
struct FileTreeRowBlock<Row: Identifiable>: Identifiable where Row.ID == String {
    /// The first row's, except for the first block, whose first row may change.
    let id: String
    private(set) var rows: [Row]

    /// About one row in this many begins a block.
    private static var rowsPerBlock: UInt64 { 128 }
    private static var firstBlockIdentifier: String { "/first" } // No path in a vault starts with a slash.

    /// Cuts before the rows whose name says so, not after every so many: a folder that opens or a file that goes changes
    /// its own block, and every other row stays in the block it was in, or the list would move thousands of them.
    static func blocks(of rows: [Row]) -> [FileTreeRowBlock] {
        var blocks: [FileTreeRowBlock] = []
        var blockStart = rows.startIndex
        var identifier = firstBlockIdentifier
        for position in rows.indices.dropFirst() where beginsBlock(rows[position].id) {
            blocks.append(FileTreeRowBlock(id: identifier, rows: Array(rows[blockStart..<position])))
            blockStart = position
            identifier = rows[position].id
        }
        if blockStart < rows.endIndex { blocks.append(FileTreeRowBlock(id: identifier, rows: Array(rows[blockStart...]))) }
        return blocks
    }

    /// The FNV-1a hash of the name, mixed once more as its lowest bits alone follow the last letters closely.
    private static func beginsBlock(_ rowIdentifier: String) -> Bool {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in rowIdentifier.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        return (hash ^ (hash >> 32)) % rowsPerBlock == 0
    }
}
