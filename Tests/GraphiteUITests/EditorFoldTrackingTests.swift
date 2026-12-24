import XCTest
import GraphiteCore
@testable import GraphiteUI

/// Where folds go as the text around them is edited.
@MainActor
final class EditorFoldTrackingTests: XCTestCase {
    /// What each folded section hides after `inserted` was put into `note` at the start of `line`, which was folded.
    private func hiddenTexts(of note: String, foldedAt line: String, inserting inserted: String) throws -> [String] {
        let before = note as NSString
        let headerRange = before.range(of: line, options: .backwards)
        let tracking = EditorFoldTracking()
        tracking.update(source: before, editSinceLastUpdate: nil)
        let foldedKey = try XCTUnwrap(tracking.regions.first { region in region.headerRange == headerRange }?.key)
        tracking.recordEditAboutToBeMade(at: headerRange.location, textLength: before.length, foldedKeys: [foldedKey])

        let after = before.replacingCharacters(in: NSRange(location: headerRange.location, length: 0), with: inserted) as NSString
        let insertedLength = (inserted as NSString).length
        let edit = CharacterEdit(editedRange: NSRange(location: headerRange.location, length: insertedLength), changeInLength: insertedLength)
        tracking.update(source: after, editSinceLastUpdate: (edit, before))
        let foldedKeys = tracking.carryFoldsAcrossEdit(textLength: after.length, foldedKeys: [foldedKey]).foldedKeys
        return tracking.folded(foldedKeys: foldedKeys).map { region in after.substring(with: region.hiddenRange) }
    }

    /// The pasted section was folded away and the one below it opened.
    func testASectionPastedRightBeforeAFoldedOneLeavesTheFoldWhereItWas() throws {
        let note = "## Aims\nshown\n## Notes\nhidden\n"
        XCTAssertEqual(try hiddenTexts(of: note, foldedAt: "## Notes", inserting: "## New\npasted\n"), ["\nhidden"])
        XCTAssertEqual(try hiddenTexts(of: note, foldedAt: "## Notes", inserting: "## Notes\npasted\n"), ["\nhidden"], "Also one with the same heading.")
        XCTAssertEqual(try hiddenTexts(of: "- one\n  - a\n- two\n  - b\n", foldedAt: "- two", inserting: "- new\n  - c\n"), ["\n  - b"])
    }

    /// A fold inside a folded section is seen only once the outer one opens: it had jumped to the pasted section's heading.
    func testAFoldInsideAFoldedSectionStaysWithItsHeading() throws {
        let note = "## Aims\nshown\n## Notes\ntext\n### Detail\nhidden\n" as NSString
        let tracking = EditorFoldTracking()
        tracking.update(source: note, editSinceLastUpdate: nil)
        let foldedKeys = Set(tracking.regions.dropFirst().map(\.key))
        XCTAssertEqual(foldedKeys.count, 2)
        for location in [0, note.range(of: "## Notes").location] {
            tracking.update(source: note, editSinceLastUpdate: nil)
            tracking.recordEditAboutToBeMade(at: location, textLength: note.length, foldedKeys: foldedKeys)
            let pasted = "## New\npasted\n### Detail\nits own\n"
            let after = note.replacingCharacters(in: NSRange(location: location, length: 0), with: pasted) as NSString
            tracking.update(source: after, editSinceLastUpdate: nil)
            let carriedKeys = tracking.carryFoldsAcrossEdit(textLength: after.length, foldedKeys: foldedKeys).foldedKeys
            let hidden = tracking.regions.filter { region in carriedKeys.contains(region.key) }.map { region in after.substring(with: region.hiddenRange) }
            XCTAssertEqual(hidden, ["\ntext\n### Detail\nhidden", "\nhidden"])
        }
    }

    /// Undo takes the pasted section out again, and redo puts it back.
    func testAFoldStaysWhereItWasThroughUndoAndRedo() throws {
        let note = "## Aims\nshown\n## Notes\nhidden\n" as NSString, pasted = "## Notes\npasted\n"
        let location = note.range(of: "## Notes").location
        let after = note.replacingCharacters(in: NSRange(location: location, length: 0), with: pasted) as NSString
        let tracking = EditorFoldTracking()
        tracking.update(source: note, editSinceLastUpdate: nil)
        var foldedKeys: Set<String> = [try XCTUnwrap(tracking.regions.last?.key)]
        for (before, next) in [(note, after), (after, note), (note, after)] {
            tracking.recordEditAboutToBeMade(at: location, textLength: before.length, foldedKeys: foldedKeys)
            tracking.update(source: next, editSinceLastUpdate: nil)
            foldedKeys = tracking.carryFoldsAcrossEdit(textLength: next.length, foldedKeys: foldedKeys).foldedKeys
            XCTAssertEqual(tracking.folded(foldedKeys: foldedKeys).map { region in next.substring(with: region.hiddenRange) }, ["\nhidden"])
        }
    }

    /// UIKit asks about Undo and Redo as about any edit: the section put back in place of the folded one took its fold.
    func testASectionMovedBackByUndoKeepsItsFold() throws {
        let moved = "## Two\nb\n## One\na\n" as NSString, original = "## One\na\n## Two\nb\n" as NSString
        let tracking = EditorFoldTracking()
        tracking.update(source: moved, editSinceLastUpdate: nil)
        var foldedKeys: Set<String> = [try XCTUnwrap(tracking.regions.first?.key)]
        for (before, after) in [(moved, original), (original, moved)] {
            tracking.recordEditAboutToBeMade(at: 0, textLength: before.length, foldedKeys: foldedKeys,
                                             rangeOfHistoryChange: NSRange(location: 0, length: before.length))
            tracking.update(source: after, editSinceLastUpdate: nil)
            foldedKeys = tracking.carryFoldsAcrossEdit(textLength: after.length, foldedKeys: foldedKeys).foldedKeys
            XCTAssertEqual(tracking.folded(foldedKeys: foldedKeys).map { region in after.substring(with: region.hiddenRange) }, ["\nb"])
        }
    }

    func testWhatIsTypedAtTheStartOfAFoldedLineKeepsItFolded() throws {
        let note = "## Notes\nshown\n## Notes\nhidden\n"
        XCTAssertEqual(try hiddenTexts(of: note, foldedAt: "## Notes", inserting: "\n"), ["\nhidden"], "An empty line above it.")
        XCTAssertEqual(try hiddenTexts(of: note, foldedAt: "## Notes", inserting: "#"), ["\nhidden"], "A lower level.")
    }
}
