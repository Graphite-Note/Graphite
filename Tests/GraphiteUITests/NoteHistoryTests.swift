/**
 * File: NoteHistoryTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The one history of Undo of a note on the iPad and the iPhone: its steps, their order and its bounds.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class NoteHistoryTests: XCTestCase {
    /// A note whose text changes only through what its history records and takes.
    @MainActor
    private final class Note {
        let history: NoteHistory
        private(set) var text: String
        private(set) var cursors: [NSRange]
        private(set) var changeCount = 0
        private let places = [NSObject(), NSObject()]

        init(_ text: String, limits: NoteHistory.Limits = NoteHistory.standardLimits) {
            self.text = text
            history = NoteHistory(limits: limits)
            cursors = places.map { _ in NSRange(location: 0, length: 0) }
        }

        func put(_ newText: String, over range: NSRange, on side: Int, as kind: NoteHistory.Edit.Kind = .typing) {
            let oldText = text as NSString
            let cursorAfter = NSRange(location: range.location + newText.utf16.count, length: 0)
            text = oldText.replacingCharacters(in: range, with: newText)
            guard let change = NoteTextChange(from: oldText, to: text as NSString) else { return }
            changeCount += 1
            history.record(change, madeBy: NoteHistory.Edit(place: ObjectIdentifier(places[side]), kind: kind,
                                                            selectionBefore: cursors[side], selectionAfter: cursorAfter))
            cursors[side] = cursorAfter
        }

        /// Types at the side's cursor, each letter in a turn of its own.
        func type(_ word: String, on side: Int) {
            for letter in word {
                put(String(letter), over: cursors[side], on: side)
                nextTurn()
            }
        }

        func deleteBackward(on side: Int) {
            let letter = (text as NSString).rangeOfComposedCharacterSequence(at: cursors[side].location - 1)
            put("", over: letter, on: side)
            nextTurn()
        }

        func moveCursor(to location: Int, on side: Int) {
            cursors[side] = NSRange(location: location, length: 0)
        }

        func select(_ range: NSRange, on side: Int) {
            cursors[side] = range
            history.beginStepOfItsOwn()
        }

        func nextTurn() {
            // One run of the loop may serve something else first.
            while history.isStepOpen { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1)) }
        }

        @discardableResult
        func take(_ direction: NoteHistory.Direction) -> NoteHistory.Step? {
            var takenStep: NoteHistory.Step?
            history.take(direction) { step in
                guard let newText = NoteTextChange.text(after: step.changes(taking: direction), in: text) else { return false }
                takenStep = step
                text = newText
                return true
            }
            return takenStep
        }
    }

    func testAWordIsOneStepAndTheCursorComesBack() {
        let note = Note("First.")
        note.moveCursor(to: 5, on: 0)
        note.type(" one", on: 0)
        XCTAssertEqual(note.text, "First one.")
        XCTAssertEqual(note.history.undoStepCount, 1)

        XCTAssertEqual(note.take(.undo)?.selectionBefore, NSRange(location: 5, length: 0))
        XCTAssertEqual(note.text, "First.")
        XCTAssertFalse(note.history.canUndo)
        XCTAssertEqual(note.take(.redo)?.selectionAfter, NSRange(location: 9, length: 0))
        XCTAssertEqual(note.text, "First one.")
        XCTAssertFalse(note.history.canRedo)
    }

    func testTypingOfTwoSidesIsNeverOneStep() {
        let note = Note("First.")
        note.moveCursor(to: 5, on: 0)
        note.type("ab", on: 0)
        note.moveCursor(to: 7, on: 1)
        note.type("cd", on: 1)
        note.moveCursor(to: 9, on: 0)
        note.type("ef", on: 0)
        for text in ["Firstabcd.", "Firstab.", "First."] {
            note.take(.undo)
            XCTAssertEqual(note.text, text)
        }
    }

    func testLettersDeletedOnTheWayAreOfTheSameStepAndTypingElsewhereIsNot() {
        let note = Note("word")
        note.moveCursor(to: 4, on: 0)
        note.type("ab", on: 0)
        note.deleteBackward(on: 0)
        note.type("c", on: 0)
        note.moveCursor(to: 1, on: 0)
        note.type("x", on: 0)
        for text in ["wordac", "word"] {
            note.take(.undo)
            XCTAssertEqual(note.text, text)
        }
        XCTAssertFalse(note.history.canUndo)
    }

    func testLettersTypedAndDeletedAgainLeaveNoStep() {
        let note = Note("word")
        note.type("a", on: 0)
        note.deleteBackward(on: 0)
        XCTAssertFalse(note.history.canUndo)
        XCTAssertNil(note.take(.undo))
        XCTAssertEqual(note.text, "word")
    }

    /// The autocorrection puts a word in the place of the one before the cursor.
    func testACorrectionIsAStepBetweenTheTypingAroundIt() {
        let note = Note("")
        note.type("teh", on: 0)
        note.put("the", over: NSRange(location: 0, length: 3), on: 0)
        note.nextTurn()
        note.type(" x", on: 0)
        for text in ["the", "teh", ""] {
            note.take(.undo)
            XCTAssertEqual(note.text, text)
        }
    }

    /// An input method writes letters and replaces them with the word meant.
    func testAComposedWordIsOneStepApartFromTheOneBeforeIt() {
        let note = Note("")
        for word in ["你", "好"] {
            let start = note.text.utf16.count
            note.put("n", over: NSRange(location: start, length: 0), on: 0, as: .beginningOfComposition)
            note.nextTurn()
            for (letters, length) in [("ni", 1), (word, 2)] {
                note.put(letters, over: NSRange(location: start, length: length), on: 0, as: .composition)
                note.nextTurn()
            }
        }
        for text in ["你", ""] {
            note.take(.undo)
            XCTAssertEqual(note.text, text)
        }
    }

    /// Both sides change the note in one turn of the run loop, as when one follows what the other did.
    func testChangesOfTwoSidesInOneTurnAreTwoSteps() {
        let note = Note("ab")
        note.put("1", over: NSRange(location: 0, length: 0), on: 0)
        note.put("2", over: NSRange(location: 3, length: 0), on: 1)
        XCTAssertEqual(note.history.undoStepCount, 2)
    }

    func testACommandIsAStepBetweenTheTypingAroundIt() {
        let note = Note("")
        note.type("ab", on: 0)
        note.put("**", over: NSRange(location: 2, length: 0), on: 0, as: .command)
        note.nextTurn()
        note.type("cd", on: 0)
        for text in ["ab**", "ab", ""] {
            note.take(.undo)
            XCTAssertEqual(note.text, text)
        }
    }

    /// The edits of a command that needs several, such as a link and the mark it points to.
    func testTheChangesOfOneTurnAreOneStep() {
        let note = Note("one two three")
        note.put("THREE", over: NSRange(location: 8, length: 5), on: 0, as: .command)
        note.put("ONE", over: NSRange(location: 0, length: 3), on: 0, as: .command)
        note.nextTurn()
        XCTAssertEqual(note.history.undoStepCount, 1)
        note.take(.undo)
        XCTAssertEqual(note.text, "one two three")
        note.take(.redo)
        XCTAssertEqual(note.text, "ONE two THREE")
    }

    func testStepsOfAnotherTextAreForgottenAndChangeNothing() {
        let note = Note("First.")
        note.type("ab", on: 0)
        XCTAssertFalse(note.history.take(.undo) { _ in false })
        XCTAssertFalse(note.history.canUndo)
        XCTAssertFalse(note.history.canRedo)
        XCTAssertEqual(note.text, "abFirst.")
    }

    func testMemoryIsBoundedAndTheNewestStepsStay() {
        let limits = NoteHistory.Limits(stepCount: 5, characterCount: 40)
        let note = Note("", limits: limits)
        for number in 0..<20 {
            note.put("\(number % 10)", over: NSRange(location: note.text.utf16.count, length: 0), on: 0, as: .command)
            note.nextTurn()
        }
        XCTAssertEqual(note.history.undoStepCount, 5)
        note.put(String(repeating: "x", count: 100), over: NSRange(location: 0, length: 0), on: 0, as: .command)
        note.nextTurn()
        XCTAssertEqual(note.history.undoStepCount, 1, "A step larger than all the room is still there to take back.")
        note.take(.undo)
        XCTAssertEqual(note.text, "01234567890123456789")
        XCTAssertFalse(note.history.canUndo)
    }

    /// A step made and taken back without an editor, as a tick in the reading view.
    func testAStepTakenBackElsewhereMovesInTheHistory() throws {
        let note = Note("- [ ] Task")
        let tick = try XCTUnwrap(NoteTextChange(from: "- [ ] Task", to: "- [x] Task"))
        note.history.record(tick, madeBy: nil, named: "Change Task")
        note.nextTurn()
        XCTAssertEqual(note.history.actionName(of: .undo), "Change Task")
        note.history.follow(.undo, madeOf: tick.reversed, named: "Change Task")
        XCTAssertFalse(note.history.canUndo)
        XCTAssertEqual(note.history.actionName(of: .redo), "Change Task")
        note.history.follow(.redo, madeOf: tick, named: "Change Task")
        XCTAssertTrue(note.history.canUndo)
        XCTAssertFalse(note.history.canRedo)
    }

    /// Letters that are more than one unit, and words that begin as others end.
    func testRandomEditsOfTwoSidesGoBackAndForthAsOneListOfTexts() {
        let words = ["one", " two", "é", "👩‍👩‍👧", "\r\n", "- ", "aaa", "你", "x"]
        for seed in 1...40 {
            var random = SeededRandomNumberGenerator(seed: UInt64(seed))
            let note = Note("aa bé\r\n👍 aa")
            var states = [note.text], current = 0
            for _ in 0..<60 {
                switch Int.random(in: 0..<10, using: &random) {
                case 0..<3:
                    note.take(.undo)
                    current = max(current - 1, 0)
                case 3..<5:
                    note.take(.redo)
                    current = min(current + 1, states.count - 1)
                default:
                    let side = Int.random(in: 0...1, using: &random), before = note.text, changeCount = note.changeCount, range = Self.randomRange(in: note.text, using: &random)
                    // A place of its own, so the word does not go on with the one before it.
                    note.select(range, on: side)
                    // A command in one turn, or a word letter by letter over what was selected.
                    let word = words.randomElement(using: &random) ?? "x"
                    if Bool.random(using: &random) {
                        note.put(word, over: range, on: side, as: .command)
                        note.nextTurn()
                    } else {
                        note.type(word, on: side)
                    }
                    guard note.changeCount > changeCount else { break }
                    states = Array(states[...current])
                    // Typed over the same text: nothing to take back.
                    guard !(note.text as NSString).isEqual(to: before) else { break }
                    states.append(note.text)
                    current += 1
                }
                XCTAssertTrue((note.text as NSString).isEqual(to: states[current]), "Seed \(seed)")
                XCTAssertEqual(note.history.undoStepCount, current, "Seed \(seed)")
                XCTAssertEqual(note.history.redoStepCount, states.count - 1 - current, "Seed \(seed)")
            }
        }
    }

    func testTwoChangesAsOneGiveTheTextOfBoth() {
        for seed in 1...300 {
            var random = SeededRandomNumberGenerator(seed: UInt64(seed))
            let first = "abcdé👍gh"
            func edited(_ text: String) -> String {
                (text as NSString).replacingCharacters(in: Self.randomRange(in: text, using: &random), with: ["", "x", "yz", "👍"].randomElement(using: &random) ?? "")
            }
            let second = edited(first), third = edited(second)
            guard let change = NoteTextChange(from: first as NSString, to: second as NSString),
                  let laterChange = NoteTextChange(from: second as NSString, to: third as NSString),
                  let both = change.followed(by: laterChange) else { continue }
            XCTAssertEqual(NoteTextChange.text(after: [both], in: first), third, "Seed \(seed)")
            XCTAssertEqual(NoteTextChange.text(after: [both.reversed], in: third), first, "Seed \(seed)")
        }
    }

    func testTheRangesOfSeveralChangesAreOnesOfTheTextBeforeThem() {
        let changes = [NoteTextChange(range: NSRange(location: 2, length: 1), replacedText: "c", replacement: "XYZ"),
                       NoteTextChange(range: NSRange(location: 8, length: 1), replacedText: "g", replacement: ""),
                       NoteTextChange(range: NSRange(location: 0, length: 1), replacedText: "a", replacement: "")]
        XCTAssertEqual(NoteTextChange.text(after: changes, in: "abcdefgh"), "bXYZdefh")
        XCTAssertEqual(NoteTextChange.rangesReplaced(by: changes), [NSRange(location: 2, length: 1), NSRange(location: 6, length: 1), NSRange(location: 0, length: 1)])
    }

    /// A range of whole characters, often empty.
    private static func randomRange(in text: String, using random: inout SeededRandomNumberGenerator) -> NSRange {
        let source = text as NSString
        guard source.length > 0 else { return NSRange(location: 0, length: 0) }
        let start = source.rangeOfComposedCharacterSequence(at: Int.random(in: 0..<source.length, using: &random)).location
        guard Bool.random(using: &random) else { return NSRange(location: start, length: 0) }
        return source.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: min(Int.random(in: 1...4, using: &random), source.length - start)))
    }
}
