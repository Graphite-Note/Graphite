/**
 * File: MarkdownTableCellFollowing.swift
 * --------------------------------------
 * Layer: Core
 * Description: Where a cell of a Markdown table is once the table was changed somewhere else.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

extension MarkdownTable {
    /// A cell by its indexes: row 0 is the header.
    public struct CellPlace: Equatable, Sendable {
        public let row: Int
        public let column: Int

        public init(row: Int, column: Int) {
            self.row = row
            self.column = column
        }
    }

    /// Where this table's cell at `place` is in `later`, the table after a change made somewhere else: another side or window,
    /// another app or device can have added, moved or taken rows and columns. Nil once its row or its column is gone, and
    /// where two places could be meant: what is typed must not reach another cell.
    public func place(of place: CellPlace, in later: MarkdownTable) -> CellPlace? {
        guard rows.indices.contains(place.row), place.column >= 0, place.column < columnCount else { return nil }
        if hasSameCells(as: later) { return place }
        let laterColumns = laterColumns(in: later)
        guard let column = laterColumns[place.column] else { return nil }
        let keptColumns = laterColumns.enumerated().compactMap { earlier, later in later.map { place in (earlier: earlier, later: place) } }
        let following = LineFollowing(earlier: rows.indices.map { row in keptColumns.map { column in text(row: row, column: column.earlier) } },
                                      later: later.rows.indices.map { row in keptColumns.map { column in later.text(row: row, column: column.later) } })
        return following.place(of: place.row).map { row in CellPlace(row: row, column: column) }
    }

    private func text(row: Int, column: Int) -> String {
        column < rows[row].count ? rows[row][column].source : ""
    }

    private func texts(ofColumn column: Int) -> [String] {
        rows.indices.map { row in text(row: row, column: column) }
    }

    /// Where each column went, nil for one taken out: known by its header, or by its cells where the header is empty, stands
    /// over two columns or was changed too.
    private func laterColumns(in later: MarkdownTable) -> [Int?] {
        let headers = (0..<columnCount).map { column in text(row: 0, column: column) }
        let laterHeaders = (0..<later.columnCount).map { column in later.text(row: 0, column: column) }
        let ownHeaders = Set(headers.filter { header in
            !header.isEmpty && headers.count(where: { $0 == header }) == 1 && laterHeaders.count(where: { $0 == header }) == 1
        })
        if haveStayed(columnsWithHeaders: headers, ownHeaders: ownHeaders, in: later, headers: laterHeaders) { return Array(headers.indices) }
        func identities(of table: MarkdownTable, headers: [String]) -> [[String]] {
            headers.indices.map { column in ownHeaders.contains(headers[column]) ? [headers[column]] : table.texts(ofColumn: column) }
        }
        let following = LineFollowing(earlier: identities(of: self, headers: headers), later: identities(of: later, headers: laterHeaders),
                                      hasCellsInOrder: false)
        return headers.indices.map(following.place)
    }

    /// Whether the columns are the ones they were: under the headers they had, or, where headers do not tell columns apart or
    /// one was changed, with the rows they had but for one changed or taken out.
    private func haveStayed(columnsWithHeaders headers: [String], ownHeaders: Set<String>, in later: MarkdownTable, headers laterHeaders: [String]) -> Bool {
        guard headers.count == laterHeaders.count else { return false }
        let changedHeaderCount = zip(headers, laterHeaders).count(where: { header, laterHeader in header != laterHeader })
        if changedHeaderCount == 0, ownHeaders.count == headers.count { return true }
        let laterRows = Set(later.rows.map { row in row.map(\.source) })
        let lostRowCount = rows.count(where: { row in !laterRows.contains(row.map(\.source)) })
        if lostRowCount == 0 { return true }
        guard changedHeaderCount <= 1, lostRowCount == 1, later.rows.count <= rows.count else { return false }
        // The row can also be another one because columns were moved.
        return Set(headers.indices.map(texts)) != Set(headers.indices.map(later.texts))
    }
}

/// Follows a line of cells, a row or a column, from one list of them into a later one.
private struct LineFollowing {
    let earlier: [[String]]
    let later: [[String]]
    /// Not for columns, whose cells are in other places once rows were added, taken or moved.
    private let hasCellsInOrder: Bool
    /// The stretch in which the lists differ: what is before it and after it is the same in both.
    private let earlierStretch: Range<Int>
    private let laterStretch: Range<Int>
    private let earlierCounts: [[String]: Int]
    private let laterPlaces: [[String]: [Int]]

    init(earlier: [[String]], later: [[String]], hasCellsInOrder: Bool = true) {
        let shorterCount = min(earlier.count, later.count)
        var start = 0
        while start < shorterCount, earlier[start] == later[start] { start += 1 }
        var countAfter = 0
        while countAfter < shorterCount - start, earlier[earlier.count - 1 - countAfter] == later[later.count - 1 - countAfter] { countAfter += 1 }
        self.earlier = earlier
        self.later = later
        self.hasCellsInOrder = hasCellsInOrder
        earlierStretch = start..<(earlier.count - countAfter)
        laterStretch = start..<(later.count - countAfter)
        earlierCounts = Dictionary(earlierStretch.map { place in (earlier[place], 1) }, uniquingKeysWith: +)
        laterPlaces = Dictionary(grouping: laterStretch) { place in later[place] }
    }

    func place(of place: Int) -> Int? {
        if place < earlierStretch.lowerBound || (earlier.count == 1 && later.count == 1) { return place }
        if place >= earlierStretch.upperBound { return place + laterStretch.upperBound - earlierStretch.upperBound }
        if let samePlaces = laterPlaces[earlier[place]] { return samePlaces.min { left, right in abs(left - place) < abs(right - place) } }
        return placeOfChangedLine(place)
    }

    /// Where a line is that was changed too: between the lines it stood between, and with most of its cells as they were.
    private func placeOfChangedLine(_ place: Int) -> Int? {
        let above = earlierStretch.lowerBound..<place, below = (place + 1)..<earlierStretch.upperBound
        let lineAbove = above.last { line in onlyLaterPlace(of: line) != nil }, lineBelow = below.first { line in onlyLaterPlace(of: line) != nil }
        let start = lineAbove.flatMap(onlyLaterPlace).map { line in line + 1 } ?? laterStretch.lowerBound
        let end = lineBelow.flatMap(onlyLaterPlace) ?? laterStretch.upperBound
        guard start < end else { return nil }
        // Lines without an equal one in the other list: this line became one of the later ones, or is gone.
        let changedLines = ((lineAbove ?? earlierStretch.lowerBound - 1) + 1..<(lineBelow ?? earlierStretch.upperBound))
            .filter { line in (laterPlaces[earlier[line]]?.count ?? 0) < earlierCounts[earlier[line], default: 0] }
        let candidates = (start..<end).filter { line in (laterPlaces[later[line]]?.count ?? 0) > earlierCounts[later[line], default: 0] }
        let sharedCounts = candidates.map { line in sharedCellCount(place, line) }
        guard let largestCount = sharedCounts.max() else { return nil }
        // Several lines, each changed at its place, as when a word is replaced all over the note.
        if earlierStretch.count > 1, changedLines.count == earlierStretch.count, candidates.count == laterStretch.count, changedLines.count == candidates.count,
           hasCellsInOrder || (largestCount == 0 && earlier[place].contains { cell in !cell.isEmpty }) { return place }
        guard largestCount > 0 || (hasCellsInOrder && candidates.count == changedLines.count) else { return nil }
        if sharedCounts.count(where: { $0 == largestCount }) == 1, let index = sharedCounts.firstIndex(of: largestCount),
           changedLines.allSatisfy({ line in line == place || sharedCellCount(line, candidates[index]) < largestCount }) {
            return isStillTheLine(place, candidates[index]) ? candidates[index] : nil
        }
        guard candidates.count == changedLines.count, let index = changedLines.firstIndex(of: place) else { return nil }
        return isStillTheLine(place, candidates[index]) ? candidates[index] : nil
    }

    /// The later place of a line that is in both lists once.
    private func onlyLaterPlace(of line: Int) -> Int? {
        guard earlierCounts[earlier[line]] == 1, let places = laterPlaces[earlier[line]], places.count == 1 else { return nil }
        return places[0]
    }

    private func sharedCellCount(_ line: Int, _ laterLine: Int, countingEmptyCells: Bool = false) -> Int {
        let cells = earlier[line], laterCells = later[laterLine]
        if hasCellsInOrder {
            return zip(cells, laterCells).count(where: { cell, laterCell in cell == laterCell && (countingEmptyCells || !cell.isEmpty) })
        }
        var counts = Dictionary(laterCells.map { cell in (cell, 1) }, uniquingKeysWith: +)
        return cells.count { cell in
            guard countingEmptyCells || !cell.isEmpty, let count = counts[cell], count > 0 else { return false }
            counts[cell] = count - 1
            return true
        }
    }

    /// A row or column taken out and another put in its place can have a few cells in common.
    private func isStillTheLine(_ line: Int, _ laterLine: Int) -> Bool {
        let cellCount = min(earlier[line].count, later[laterLine].count)
        let changedCount = cellCount - sharedCellCount(line, laterLine, countingEmptyCells: true)
        return changedCount <= 1 || changedCount * 2 < cellCount
    }
}

extension MarkdownTable {
    /// Which of the tables `later`, all of a text after a change, the one at `index` of `earlier` is: the one with the same
    /// source, or, among as many tables as before, the one at its place unless that is another of the earlier ones. Nil once it is gone.
    public static func index(ofTable index: Int, in earlier: [String], after later: [String]) -> Int? {
        let same = earlier.indices.filter { place in earlier[place] == earlier[index] }
        let laterSame = later.indices.filter { place in later[place] == earlier[index] }
        if let number = same.firstIndex(of: index), !laterSame.isEmpty {
            // A copy put in before it comes first now.
            return laterSame[min(number + max(laterSame.count - same.count, 0), laterSame.count - 1)]
        }
        return earlier.count == later.count && !earlier.contains(later[index]) ? index : nil
    }
}
