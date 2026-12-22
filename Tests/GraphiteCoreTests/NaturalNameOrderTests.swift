/**
 * File: NaturalNameOrderTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The quick sort by name gives exactly the order of the language's own comparison, for the file tree's sort
 *              orders and the lists of tags and properties too, and compares each name about once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class NaturalNameOrderTests: XCTestCase {
    /// The same names at every run, so a failure can be repeated.
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// Pieces of names which `localizedStandardCompare` contradicts itself on once they are mixed with the others: it puts
    /// "EЖ" before "éßlecturessE9" and also after it, and sorts "007éss007", "٣1" and "1٣007" in a circle.
    private static let piecesWithoutOneOrder = ["ß", "Ж", "٣"]

    /// Names of letters with and without accents, numbers with leading zeros, punctuation and other scripts, none twice.
    private func randomNames(count: Int, with addedPieces: [String] = [], using generator: inout SplitMix) -> [String] {
        let pieces = addedPieces + ["Lecture", "lecture", "a", "A", "é", "e\u{301}", "E", "ss", "ö", "日本", "👍", "0", "00", "1", "9", "10", "007", "123456789012345678901234567890",
                      " ", "  ", "-", "_", ".", ",", "(", ")", "[", "'", "’", "–", "&", "#", "$", "+", "~", "½", ".md"]
        var names = Set<String>()
        while names.count < count {
            names.insert((0..<Int.random(in: 1...6, using: &generator)).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined())
        }
        return names.shuffled(using: &generator)
    }

    /// `names` are in the order of `localizedStandardCompare`; names it holds equal may be either way round.
    private func assertInOrder(_ names: [String], _ order: ComparisonResult, file: StaticString = #filePath, line: UInt = #line) {
        for (name, nextName) in zip(names, names.dropFirst()) {
            let nameOrder = name.localizedStandardCompare(nextName)
            XCTAssertTrue(nameOrder == order || nameOrder == .orderedSame, "\(name.debugDescription) before \(nextName.debugDescription)", file: file, line: line)
        }
    }

    /// Every name once in both. Compared as sets: `<` leaves some of these names unordered, an "é" of one scalar against
    /// one of two.
    private func assertSameNames(_ names: [String], _ expectedNames: [String], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(names.count, expectedNames.count, file: file, line: line)
        XCTAssertTrue(Set(names) == Set(expectedNames), "A name is lost or repeated.", file: file, line: line)
    }

    func testRandomNamesAreInTheComparisonsOwnOrder() {
        var generator = SplitMix(state: 7)
        for count in [0, 1, 2, 11, 12, 13, 100, 3_000] {
            let names = randomNames(count: count, using: &generator)
            let ascending = NaturalNameOrder.sorted(names) { name in name }
            assertInOrder(ascending, .orderedAscending)
            assertSameNames(ascending, names)
            assertInOrder(NaturalNameOrder.sorted(names, isDescending: true) { name in name }, .orderedDescending)
        }
    }

    func testNamesTheComparisonContradictsItselfOnAreAllKept() {
        var generator = SplitMix(state: 13)
        let names = randomNames(count: 2_000, with: Self.piecesWithoutOneOrder, using: &generator)
        assertSameNames(NaturalNameOrder.sorted(names) { name in name }, names)
        assertSameNames(NaturalNameOrder.sorted(names, isDescending: true) { name in name }, names)
    }

    func testNamesAsPeopleWriteThemAreInTheOrderFinderShows() {
        let names = ["Lecture 10", "Lecture 9", "lecture 1", "_Index", "Été 2026", "Etage", "2026-01-02", "2026-1-3", "(draft)", "Zoo", "Notes", "notes 2", "Notes 02b"]
        XCTAssertEqual(NaturalNameOrder.sorted(names) { name in name }, names.sorted { left, right in left.localizedStandardCompare(right) == .orderedAscending })
    }

    func testItemsOfOneNameAreInTheOrderAskedFor() {
        let items = (0..<40).map { number in (name: ["B", "A"][number % 2], number: (number * 7) % 40) }
        let sorted = NaturalNameOrder.sorted(items, name: { item in item.name }, precedesWithEqualNames: { left, right in left.number < right.number })
        XCTAssertEqual(sorted.map(\.name), Array(repeating: "A", count: 20) + Array(repeating: "B", count: 20))
        XCTAssertEqual(sorted.prefix(20).map(\.number), sorted.prefix(20).map(\.number).sorted())
        XCTAssertEqual(sorted.suffix(20).map(\.number), sorted.suffix(20).map(\.number).sorted())
    }

    /// The keys put names as people write them in the comparison's order already, which is what makes the sort quick.
    func testTheKeysOfOrdinaryNamesAreInTheComparisonsOrder() {
        let names = ["Lecture 1", "Lecture 2", "Lecture 10", "lecture 010 b", "Été", "Etage", "2026-01-02 Meeting", "2026-11-02 Meeting", "Notes_a", "Notes a", "Notes-a", "Zoo (2)", "Zoo"]
        let byKey = names.sorted { left, right in
            NaturalNameOrder.approximateKey(left).lexicographicallyPrecedes(NaturalNameOrder.approximateKey(right))
        }
        XCTAssertEqual(byKey, names.sorted { left, right in left.localizedStandardCompare(right) == .orderedAscending })
    }

    func testEverySortOrderOfTheFileTreeKeepsItsRule() {
        var generator = SplitMix(state: 11)
        let entries = randomNames(count: 600, using: &generator).compactMap { name -> VaultEntry? in
            guard let path = try? VaultPath(name), !path.rawValue.isEmpty else { return nil } // A name such as "." is no path.
            return VaultEntry(path: path, isDirectory: Int.random(in: 0..<4, using: &generator) == 0, size: 1,
                              modified: Date(timeIntervalSince1970: Double(Int.random(in: 0..<50, using: &generator))),
                              created: Date(timeIntervalSince1970: Double(Int.random(in: 0..<50, using: &generator))))
        }
        for sortOrder in FileSortOrder.allCases {
            let sorted = sortOrder.sorted(entries)
            XCTAssertEqual(sorted.count, entries.count)
            XCTAssertEqual(sorted.map(\.isDirectory), sorted.map(\.isDirectory).sorted { left, right in left && !right }, "Folders come first (\(sortOrder)).")
            assertInOrder(sorted.filter(\.isDirectory).map(\.path.name), sortOrder == .alphabeticalReverse ? .orderedDescending : .orderedAscending)
            let files = sorted.filter { entry in !entry.isDirectory }
            guard sortOrder != .alphabetical, sortOrder != .alphabeticalReverse else {
                assertInOrder(files.map(\.path.name), sortOrder == .alphabeticalReverse ? .orderedDescending : .orderedAscending)
                continue
            }
            let isNewestFirst = sortOrder == .byModifiedTime || sortOrder == .byCreatedTime
            for (file, nextFile) in zip(files, files.dropFirst()) {
                let date = sortOrder.shownDate(of: file), nextDate = sortOrder.shownDate(of: nextFile)
                if date == nextDate { assertInOrder([file.path.name, nextFile.path.name], .orderedAscending) } else { XCTAssertEqual(date > nextDate, isNewestFirst) }
            }
        }
    }

    func testTagsAndPropertiesOfOneCountAreInNameOrder() {
        var generator = SplitMix(state: 13)
        let items = randomNames(count: 300, using: &generator).map { name in (name: name, count: Int.random(in: 0..<5, using: &generator)) }
        for sortOrder in [VaultListSortOrder.frequencyDescending, .frequencyAscending] {
            let sorted = sortOrder.sorted(items, name: \.name, count: \.count)
            for (item, nextItem) in zip(sorted, sorted.dropFirst()) {
                if item.count == nextItem.count { assertInOrder([item.name, nextItem.name], .orderedAscending) } else {
                    XCTAssertEqual(item.count > nextItem.count, sortOrder == .frequencyDescending)
                }
            }
        }
        assertInOrder(VaultListSortOrder.nameDescending.sorted(items, name: \.name, count: \.count).map(\.name), .orderedDescending)
    }
}
