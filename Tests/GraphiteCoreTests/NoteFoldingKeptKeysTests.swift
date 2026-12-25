/**
 * File: NoteFoldingKeptKeysTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Typing that cannot change a fold's key is told from the typed line alone, without reading the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteFoldingKeptKeysTests: XCTestCase {
    /// Every short edit of a note: where the keys are said to stay, each fold still has its key in the edited text.
    func testAKeyThatIsSaidToStayIsTheKeyOfTheSameLineAfterwards() throws {
        let text = "---\ntags: a\n---\n# One\nab\n\n## Two\nBody\n- item\n  more\n- item\n  less\n\n# One\nend\n$$\n- y\n  z\n$$\n" as NSString
        let regions = NoteFolding.regions(in: text as String)
        var editsThatKeepKeys = 0
        for location in 0...text.length {
            for replacedLength in 0...2 where location + replacedLength <= text.length {
                for replacement in ["", "x", "# ", "- ", "\n", "$", "`"] {
                    let replacedRange = NSRange(location: location, length: replacedLength), insertedLength = (replacement as NSString).length
                    let edited = text.replacingCharacters(in: replacedRange, with: replacement) as NSString
                    let keysByStart = Dictionary(uniqueKeysWithValues: NoteFolding.regions(in: edited as String).map { region in (region.headerRange.location, region.key) })
                    for region in regions where NoteFolding.keepsKeys([region.key], across: replacedRange, replacementLength: insertedLength, before: text, after: edited) {
                        editsThatKeepKeys += 1
                        let start = region.headerRange.location
                        let movedStart = start > location ? start + insertedLength - replacedLength : start
                        XCTAssertEqual(keysByStart[movedStart], region.key, "Replacing \(replacedRange) with \(replacement.debugDescription)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(editsThatKeepKeys, 500, "Typing in a plain line keeps every key.")
    }

    /// With each letter typed on one side of a split, a long note with folds on the other side was searched for its folds twice.
    func testALetterInALongNoteReadsItsLineAndNotTheNote() {
        let paragraph = "The delay grows with the load, and so does the energy.\n"
        let text = "# Part\n" + String(repeating: paragraph, count: 4_000)
        let place = NSRange(location: 7 + 2_000 * (paragraph as NSString).length + 10, length: 0)
        let before = text as NSString, after = before.replacingCharacters(in: place, with: "x") as NSString
        let changed = NSRange(location: place.location, length: 1)
        XCTAssertEqual(NoteFolding.foldedKeys(["h1|# Part|0"], following: text, to: after as String, replacing: place, with: changed), ["h1|# Part|0"])
        let search = processorTime { _ = NoteFolding.regions(in: text) }
        let letter = processorTime {
            _ = NoteFolding.keepsKeys(["h1|# Part|0"], across: place, replacementLength: 1, before: before, after: after)
        }
        XCTAssertLessThan(letter, search / 10)
    }

    func testAnEditOfALineThatAFoldCountsIsLookedAtInTheNote() {
        let text = "# One\na\n# Two\nb\n" as NSString
        let place = text.range(of: "Two"), edited = text.replacingCharacters(in: place, with: "One") as NSString
        XCTAssertFalse(NoteFolding.keepsKeys(["h1|# One|0"], across: place, replacementLength: 3, before: text, after: edited))
        XCTAssertFalse(NoteFolding.keepsKeys(["h1|# Two|0"], across: place, replacementLength: 3, before: text, after: edited))
        XCTAssertTrue(NoteFolding.keepsKeys(["h1|# Three|0"], across: place, replacementLength: 3, before: text, after: edited))
    }

    /// The processor time `work` takes on this thread, which other work on the Mac hardly changes; the least of three.
    private func processorTime(of work: () -> Void) -> UInt64 {
        (0..<3).map { _ in
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            work()
            return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
        }.min() ?? 0
    }
}
