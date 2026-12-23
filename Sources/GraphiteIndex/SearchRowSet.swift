/**
 * File: SearchRowSet.swift
 * ------------------------
 * Layer: Index
 * Description: The files a part of a search finds, one bit for each row of the index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// The files a part of a search finds, kept as one bit for each row of `files`: 100,000 files take
/// 12.5 KB, and joining what several words find takes a pass over those bytes.
struct SearchRowSet: Equatable {
    /// Row identifiers past this are not worth a bit each; a search then reads through SQL alone.
    static let maximumSupportedRowIdentifier: Int64 = 32_000_000
    private static let bitsPerWord = 64

    private var words: [UInt64]
    private let maximumRowIdentifier: Int64

    /// An empty set for rows 0 to `maximumRowIdentifier`.
    init(maximumRowIdentifier: Int64) {
        self.maximumRowIdentifier = maximumRowIdentifier
        words = Array(repeating: 0, count: Int(maximumRowIdentifier) / Self.bitsPerWord + 1)
    }

    var count: Int { words.reduce(0) { total, word in total + word.nonzeroBitCount } }

    /// The rows in ascending order.
    var rowIdentifiers: [Int64] {
        var identifiers: [Int64] = []
        for (wordIndex, word) in words.enumerated() {
            var remainingBits = word
            while remainingBits != 0 {
                identifiers.append(Int64(wordIndex * Self.bitsPerWord + remainingBits.trailingZeroBitCount))
                remainingBits &= remainingBits - 1
            }
        }
        return identifiers
    }

    func contains(_ rowIdentifier: Int64) -> Bool {
        guard (0...maximumRowIdentifier).contains(rowIdentifier) else { return false }
        return words[Int(rowIdentifier) / Self.bitsPerWord] & Self.bit(of: rowIdentifier) != 0
    }

    /// Adds a row; one outside the set's range belongs to no file and is left out.
    mutating func insert(_ rowIdentifier: Int64) {
        guard (0...maximumRowIdentifier).contains(rowIdentifier) else { return }
        words[Int(rowIdentifier) / Self.bitsPerWord] |= Self.bit(of: rowIdentifier)
    }

    mutating func remove(_ rowIdentifier: Int64) {
        guard (0...maximumRowIdentifier).contains(rowIdentifier) else { return }
        words[Int(rowIdentifier) / Self.bitsPerWord] &= ~Self.bit(of: rowIdentifier)
    }

    mutating func formUnion(_ other: SearchRowSet) {
        combine(with: other) { word, otherWord in word | otherWord }
    }

    mutating func formIntersection(_ other: SearchRowSet) {
        combine(with: other) { word, otherWord in word & otherWord }
    }

    mutating func subtract(_ other: SearchRowSet) {
        combine(with: other) { word, otherWord in word & ~otherWord }
    }

    private mutating func combine(with other: SearchRowSet, _ operation: (UInt64, UInt64) -> UInt64) {
        precondition(maximumRowIdentifier == other.maximumRowIdentifier, "Sets of one search cover the same rows.")
        for wordIndex in words.indices { words[wordIndex] = operation(words[wordIndex], other.words[wordIndex]) }
    }

    private static func bit(of rowIdentifier: Int64) -> UInt64 {
        1 << UInt64(Int(rowIdentifier) % bitsPerWord)
    }
}
