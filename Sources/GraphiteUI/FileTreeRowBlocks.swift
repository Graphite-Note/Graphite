/**
 * File: FileTreeRowBlocks.swift
 * -----------------------------
 * Layer: UI
 * Description: Cuts the file tree's rows into blocks, which the iPad's and the iPhone's list takes as sections that do not
 *              show, so that a list scrolled far down is laid out without counting every row above the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation

/// Rows of the file tree that follow one another.
///
/// A list animates a row only within its section: a row whose block changes is faded out where it stands and another faded
/// in, one list printed over the other (a folder unfolding in the Guide, 2026-12-30). So a short list is one block, and a
/// list once cut keeps each row in the block it is in (`FileTreeRowBlockCutter`).
///
/// As a list turns or its rows change, SwiftUI finds each row on screen by counting from the first row of its section. In
/// one section of 7,000 rows scrolled to the middle, a turn took 77 to 97 ms of the main thread on the iPad simulator; in
/// blocks it takes 19 to 24 (an app with nothing but the list, 2026-12-27). iPadOS stopped Graphite in the background at
/// that count, as it took the window's picture on a hot iPad (2026-12-26).
struct FileTreeRowBlock<Row: Identifiable>: Identifiable where Row.ID == String {
    /// The row the block was first cut before, kept when that row goes; "/first" for a list's first block.
    let id: String
    let rows: [Row]

    /// About one row in this many begins a block.
    private static var rowsPerBlock: UInt64 { 128 }
    private static var firstBlockIdentifier: String { "/first" } // No path in a vault starts with a slash.
    /// A list this short is one block: finding a row among them costs a few milliseconds at most.
    static var longestUncutList: Int { 512 }

    /// Cuts before the rows whose name says so, not after every so many: a folder that opens or a file that goes changes
    /// its own block, and every other row stays in the block it was in, or the list would move thousands of them.
    static func blocks(of rows: [Row]) -> [FileTreeRowBlock] {
        guard rows.count > longestUncutList else { return rows.isEmpty ? [] : [FileTreeRowBlock(id: firstBlockIdentifier, rows: rows)] }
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

/// Cuts the list's rows into blocks as the list changes, moving no row that stays from one block to another: a new row
/// joins the block of the row before it, and a block whose first row goes keeps its name. It cuts afresh, as
/// `FileTreeRowBlock.blocks(of:)`, only when a block grew too long, or the rows that begin the blocks changed places.
struct FileTreeRowBlockCutter {
    /// A block longer than this is cut again, its rows moving once.
    static let longestKeptBlock = 768
    private var previousBlocks: [(identifier: String, rowIdentifiers: [String])] = []

    mutating func blocks<Row: Identifiable>(of rows: [Row]) -> [FileTreeRowBlock<Row>] where Row.ID == String {
        let blocks = keptBlocks(of: rows) ?? FileTreeRowBlock.blocks(of: rows)
        previousBlocks = blocks.map { block in (identifier: block.id, rowIdentifiers: block.rows.map(\.id)) }
        return blocks
    }

    /// The rows cut where the last ones were; nil when there is nothing to keep, or a block would be too long.
    private func keptBlocks<Row: Identifiable>(of rows: [Row]) -> [FileTreeRowBlock<Row>]? where Row.ID == String {
        guard !previousBlocks.isEmpty, !rows.isEmpty else { return nil }
        // Most vaults: one block, kept without looking for any row.
        if previousBlocks.count == 1, rows.count <= Self.longestKeptBlock {
            return [FileTreeRowBlock(id: previousBlocks[0].identifier, rows: rows)]
        }
        let starts = startPositions(in: rows)
        guard !starts.isEmpty, zip(starts, starts.dropFirst()).allSatisfy({ earlier, later in earlier.position < later.position }) else { return nil }
        var blocks: [FileTreeRowBlock<Row>] = []
        blocks.reserveCapacity(starts.count)
        for (index, start) in starts.enumerated() {
            // Rows that came before the first block's first row join it.
            let lowerBound = index == 0 ? rows.startIndex : start.position
            let upperBound = index + 1 < starts.count ? starts[index + 1].position : rows.endIndex
            guard upperBound - lowerBound <= Self.longestKeptBlock else { return nil }
            blocks.append(FileTreeRowBlock(id: start.identifier, rows: Array(rows[lowerBound..<upperBound])))
        }
        return blocks
    }

    /// Where each block of the last cut now begins: at its first row, or, where that row is gone, at the first of its rows
    /// that stayed. A block with no row left is left out.
    private func startPositions<Row: Identifiable>(in rows: [Row]) -> [(identifier: String, position: Int)] where Row.ID == String {
        let blockOfFirstRow = Dictionary(previousBlocks.enumerated().compactMap { index, block in
            block.rowIdentifiers.first.map { first in (first, index) }
        }, uniquingKeysWith: { first, _ in first })
        var positions = [Int?](repeating: nil, count: previousBlocks.count)
        for (position, row) in rows.enumerated() {
            if let index = blockOfFirstRow[row.id] { positions[index] = position }
        }
        if positions.contains(nil) {
            let positionOfRow = Dictionary(rows.enumerated().map { position, row in (row.id, position) }, uniquingKeysWith: { first, _ in first })
            for index in positions.indices where positions[index] == nil {
                positions[index] = previousBlocks[index].rowIdentifiers.lazy.compactMap { identifier in positionOfRow[identifier] }.first
            }
        }
        return zip(previousBlocks, positions).compactMap { block, position in position.map { position in (identifier: block.identifier, position: position) } }
    }
}
