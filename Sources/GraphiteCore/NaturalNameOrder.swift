/**
 * File: NaturalNameOrder.swift
 * ----------------------------
 * Layer: Core
 * Description: Sorting a long list by name in the order Finder and Obsidian list names, with one comparison by the
 *              language's rules for each name instead of about fifteen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Sorts by name as `localizedStandardCompare` orders names: numbers by value, capitals and accents only between names
/// otherwise alike, all by the language's rules.
///
/// That comparison is slow, and sorting 32,000 names calls it about 450,000 times (0.12 s on the Mac). Here the names
/// are first put in nearly that order by a key of plain bytes; the sort by the comparison itself then only confirms the
/// order, about once for each name, and mends the places where the key was wrong. The result is therefore always the
/// comparison's own, whatever the key makes of a name or a language. Only where the comparison contradicts itself, as on
/// some names that mix scripts within a word, is there no one order to give, as in any sort by it.
public enum NaturalNameOrder {
    /// Fewer names than this are sorted by the comparison alone: the keys would cost more than they save.
    private static let minimumCountForKeys = 12

    /// `items` by `name`, A to Z, or Z to A when `isDescending`. Items whose names are equal are in the order
    /// `precedesWithEqualNames` gives, or in no particular order without it.
    public static func sorted<Item>(_ items: [Item], isDescending: Bool = false, name: (Item) -> String,
                                    precedesWithEqualNames: ((Item, Item) -> Bool)? = nil) -> [Item] {
        let wantedOrder: ComparisonResult = isDescending ? .orderedDescending : .orderedAscending
        // Positions are sorted, not the items: an item may be large, and moving it costs more than comparing keys.
        var namedPositions = items.enumerated().map { position, item in (name: name(item), position: position) }
        if namedPositions.count >= minimumCountForKeys {
            let keyedPositions = namedPositions.map { named in (key: approximateKey(named.name), position: named.position) }
            let names = namedPositions
            namedPositions = keyedPositions.sorted { left, right in
                isDescending ? right.key.lexicographicallyPrecedes(left.key) : left.key.lexicographicallyPrecedes(right.key)
            }.map { keyed in names[keyed.position] }
        }
        // Swift's sort finds the runs already in order, so names the keys put in order are compared once each.
        return namedPositions.sorted { left, right in
            let nameOrder = left.name.localizedStandardCompare(right.name)
            if nameOrder == .orderedSame { return precedesWithEqualNames?(items[left.position], items[right.position]) ?? false }
            return nameOrder == wantedOrder
        }.map { named in items[named.position] }
    }

    /// Bytes whose plain order is close to the comparison's: letters without case or accents, punctuation before digits
    /// before letters, and a number written as its count of digits and then its digits, so 9 comes before 10.
    static func approximateKey(_ name: String) -> [UInt8] {
        let folded = VaultNameMatching.folded(name)
        var key: [UInt8] = []
        key.reserveCapacity(folded.utf8.count + 4)
        var digitCountPosition: Int?
        func endNumber() {
            guard let position = digitCountPosition else { return }
            key[position] = UInt8(ascii: "0") + UInt8(min(key.count - position - 1, 40))
            digitCountPosition = nil
        }
        for byte in folded.utf8 {
            guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) else {
                endNumber()
                key.append(byte < 0x80 ? punctuationRanks[Int(byte)] : byte)
                continue
            }
            if digitCountPosition == nil {
                digitCountPosition = key.count
                key.append(UInt8(ascii: "0"))
            }
            // Leading zeros change no number's value.
            if byte == UInt8(ascii: "0"), digitCountPosition == key.count - 1 { continue }
            key.append(byte)
        }
        endNumber()
        return key
    }

    /// Each ASCII byte's place in the comparison's order: punctuation in this order, then digits, then letters.
    private static let punctuationRanks: [UInt8] = {
        var ranks = (UInt8(0)..<0x80).map { byte in byte }
        for (rank, byte) in " _-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$".utf8.enumerated() { ranks[Int(byte)] = UInt8(rank + 1) }
        return ranks
    }()
}
