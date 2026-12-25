/**
 * File: MacSharedNoteHistoryTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A note open on both sides of a split, or in two windows, has one history of Undo.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// One note is one document with one history, as in Xcode: Undo and Redo go in the order of the edits, whichever side made
/// them and whichever side they are asked for on, and the side they are asked for on shows what they changed.
@MainActor
final class MacSharedNoteHistoryTests: XCTestCase {
    private var editors: [MacMarkdownEditorFixture] = []
    private let openNotes = OpenNoteFiles()
    private var store: VaultStore!
    private let notePath = try! VaultPath("Note.md")
    private static let original = "First.\n\nSecond.\n\nThird.\n"

    override func tearDown() async throws {
        for editor in editors { editor.tearDown() }
        editors = []
        try await super.tearDown()
    }

    /// The note, shown on one more side.
    private func openSide(text: String = original) async throws -> MacMarkdownEditorFixture {
        if store == nil {
            let vault = try TemporaryVault.make(prefix: "SharedHistory", for: self)
            try vault.writeFile("Note.md", text: text)
            store = VaultStore(root: vault.root)
        }
        let session = try MarkdownSession(path: notePath, snapshot: try await store.read(notePath), store: store, openNotes: openNotes, didSave: { _ in })
        let editor = try MacMarkdownEditorFixture(showing: session)
        editor.coordinator.resume(editor.scrollView)
        editors.append(editor)
        return editor
    }

    /// Lets the run loop turn, as between two keys: AppKit's step of Undo ends with it.
    private func waitForTheNextTurn() async {
        let turnPassed = expectation(description: "next turn")
        DispatchQueue.main.async { turnPassed.fulfill() }
        await fulfillment(of: [turnPassed], timeout: 5)
    }

    private func type(_ word: String, after precedingText: String, in editor: MacMarkdownEditorFixture) async {
        editor.window.makeFirstResponder(editor.textView)
        editor.textView.setSelectedRange(NSRange(location: NSMaxRange((editor.textView.string as NSString).range(of: precedingText)), length: 0))
        for character in word {
            editor.textView.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
            await waitForTheNextTurn()
        }
    }

    private func press(_ step: (MacEditorUndoManager) -> () -> Void, in editor: MacMarkdownEditorFixture) async {
        editor.window.makeFirstResponder(editor.textView)
        step(editor.coordinator.noteUndoManager)()
        await waitForTheNextTurn()
    }

    private func assertEverySideShows(_ text: String, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        for editor in editors {
            XCTAssertEqual(editor.textView.string, text, message, file: file, line: line)
            XCTAssertEqual(editor.session.text, text, message, file: file, line: line)
        }
    }

    func testUndoAndRedoFollowTheOrderOfTheEditsWhicheverSideMadeThem() async throws {
        let left = try await openSide(), right = try await openSide()
        await type("AAA", after: "First", in: left)
        await type("BBB", after: "Second", in: right)
        await type("CCC", after: "Third", in: left)
        let states = [Self.original, "FirstAAA.\n\nSecond.\n\nThird.\n", "FirstAAA.\n\nSecondBBB.\n\nThird.\n", "FirstAAA.\n\nSecondBBB.\n\nThirdCCC.\n"]
        assertEverySideShows(states[3])

        await press(MacEditorUndoManager.undo, in: right)
        assertEverySideShows(states[2], "The last edit goes first, a word as one step, also on the other side.")
        await press(MacEditorUndoManager.undo, in: left)
        assertEverySideShows(states[1], "Not the other side's Undo taken back.")
        await press(MacEditorUndoManager.undo, in: right)
        assertEverySideShows(states[0])
        for editor in editors { XCTAssertFalse(editor.coordinator.noteUndoManager.canUndo) }

        for (step, editor) in [left, right, left].enumerated() {
            await press(MacEditorUndoManager.redo, in: editor)
            assertEverySideShows(states[step + 1])
        }
        for editor in editors { XCTAssertFalse(editor.coordinator.noteUndoManager.canRedo) }
    }

    func testTypingOfTwoSidesIsNeverOneStep() async throws {
        let left = try await openSide(), right = try await openSide()
        await type("ab", after: "First", in: left)
        await type("cd", after: "Firstab", in: right)
        // Where this side's own typing ended, had the other side not gone on there.
        left.textView.setSelectedRange(NSRange(location: 9, length: 0))
        await type("ef", after: "Firstabcd", in: left)

        for (editor, text) in [(right, "Firstabcd"), (left, "Firstab"), (right, "First")] {
            await press(MacEditorUndoManager.undo, in: editor)
            assertEverySideShows(text + ".\n\nSecond.\n\nThird.\n")
        }
    }

    func testTheSideAskedShowsWhatChangedAndTheOtherStaysWhereItWas() async throws {
        let lines = (1...200).map { number in "Line \(number) of the lecture." }.joined(separator: "\n\n")
        let left = try await openSide(text: lines), right = try await openSide()
        await type("END", after: "Line 190", in: left)
        await type("TOP", after: "Line 2", in: right)
        right.scrollToTop(ofCharacter: 0)
        let cursorOnTheRight = right.textView.selectedRange(), placeOnTheRight = right.textView.visibleRect.minY
        XCTAssertGreaterThan(left.textView.visibleRect.minY, 1000)

        await press(MacEditorUndoManager.undo, in: left)
        XCTAssertEqual(left.textView.selectedRange().location, NSMaxRange((left.textView.string as NSString).range(of: "Line 2")), "The cursor goes to the other side's edit.")
        XCTAssertLessThan(left.textView.visibleRect.minY, 200, "It is scrolled to.")
        XCTAssertEqual(right.textView.selectedRange().location, cursorOnTheRight.location - 3, "The cursor stays behind its words.")

        await press(MacEditorUndoManager.undo, in: left)
        assertEverySideShows(lines)
        XCTAssertGreaterThan(left.textView.visibleRect.minY, 1000)
        XCTAssertEqual(right.textView.visibleRect.minY, placeOnTheRight, accuracy: 1, "The side not asked stays where it was.")
        XCTAssertEqual(right.textView.selectedRange().location, cursorOnTheRight.location - 3)
    }

    func testASideOpenedLaterUndoesAndRedoesWhatWasTypedBefore() async throws {
        let left = try await openSide()
        await type("AAA", after: "First", in: left)
        await type("BBB", after: "Second", in: left)
        let right = try await openSide()
        XCTAssertTrue(right.coordinator.noteUndoManager.canUndo)
        XCTAssertEqual(right.coordinator.noteUndoManager.undoActionName, left.coordinator.noteUndoManager.undoActionName)

        await type("CCC", after: "Third", in: right)
        let states = [Self.original, "FirstAAA.\n\nSecond.\n\nThird.\n", "FirstAAA.\n\nSecondBBB.\n\nThird.\n", "FirstAAA.\n\nSecondBBB.\n\nThirdCCC.\n"]
        for state in states.dropLast().reversed() {
            await press(MacEditorUndoManager.undo, in: right)
            assertEverySideShows(state)
        }
        XCTAssertFalse(right.coordinator.noteUndoManager.canUndo)
        for state in states.dropFirst() {
            await press(MacEditorUndoManager.redo, in: right)
            assertEverySideShows(state)
        }
    }

    func testAnEditorBehindAnotherTabFollowsWhatWasTypedAndUndoneMeanwhile() async throws {
        let left = try await openSide(), right = try await openSide()
        await type("AAA", after: "First", in: left)
        right.coordinator.suspend(right.scrollView)
        await type("BBB", after: "Second", in: left)
        await type("CCC", after: "Third", in: left)
        await press(MacEditorUndoManager.undo, in: left)

        right.hostScrollViewAgain()
        right.coordinator.resume(right.scrollView)
        XCTAssertTrue(right.coordinator.hasTextFromElsewhere)
        right.coordinator.showTextFromElsewhere(in: right.textView)
        await waitForTheNextTurn()
        assertEverySideShows("FirstAAA.\n\nSecondBBB.\n\nThird.\n")

        await press(MacEditorUndoManager.redo, in: right)
        assertEverySideShows("FirstAAA.\n\nSecondBBB.\n\nThirdCCC.\n")
        for text in ["FirstAAA.\n\nSecondBBB.\n\nThird.\n", "FirstAAA.\n\nSecond.\n\nThird.\n", Self.original] {
            await press(MacEditorUndoManager.undo, in: right)
            assertEverySideShows(text)
        }
    }

    /// The editor asked does not follow its text's changes while it is hidden: for one that kept the text's length it gave the
    /// note the text of before.
    func testAnEditorBehindAnotherTabTakesBackWhatTheSideOpenedLaterDoesNotHave() async throws {
        let left = try await openSide()
        await type("1", after: "First", in: left)
        left.textView.setSelectedRange(NSRange(location: 5, length: 1))
        left.textView.insertText("2", replacementRange: NSRange(location: NSNotFound, length: 0))
        await waitForTheNextTurn()
        left.coordinator.suspend(left.scrollView)
        let right = try await openSide()
        assertEverySideShows("First2.\n\nSecond.\n\nThird.\n")

        await press(MacEditorUndoManager.redo, in: right)
        assertEverySideShows("First2.\n\nSecond.\n\nThird.\n", "There is nothing to redo.")
        await press(MacEditorUndoManager.undo, in: right)
        assertEverySideShows("First1.\n\nSecond.\n\nThird.\n")
        XCTAssertTrue(right.coordinator.noteUndoManager.canRedo)
        await press(MacEditorUndoManager.undo, in: right)
        assertEverySideShows(Self.original)
        XCTAssertFalse(right.coordinator.noteUndoManager.canUndo)
    }

    /// Ticks in the reading view, whose editor waits behind it.
    func testChangesMadeWithoutTheEditorAreAStepEach() async throws {
        let editor = try await openSide()
        editor.coordinator.suspend(editor.scrollView)
        let states = [Self.original, "First, done.\n\nSecond.\n\nThird.\n", "First, done.\n\nSecond, done.\n\nThird.\n"]
        for state in states.dropFirst() { editor.session.text = state }

        editor.hostScrollViewAgain()
        editor.coordinator.resume(editor.scrollView)
        editor.coordinator.showTextFromElsewhere(in: editor.textView)
        await waitForTheNextTurn()
        assertEverySideShows(states[2])
        for state in states.dropLast().reversed() {
            await press(MacEditorUndoManager.undo, in: editor)
            assertEverySideShows(state)
        }
    }

    /// A step that leaves the text as it was is still one here and there: the next Undo went one step further on one side.
    func testAStepThatChangesNoTextKeepsTheSidesTogether() async throws {
        let left = try await openSide(), right = try await openSide()
        await type("AAA", after: "First", in: left)
        left.textView.setSelectedRange(NSRange(location: 0, length: 5))
        left.textView.insertText("First", replacementRange: NSRange(location: NSNotFound, length: 0))
        await waitForTheNextTurn()
        await type("BBB", after: "Second", in: right)

        await press(MacEditorUndoManager.undo, in: left)
        assertEverySideShows("FirstAAA.\n\nSecond.\n\nThird.\n")
        await press(MacEditorUndoManager.undo, in: left)
        assertEverySideShows("FirstAAA.\n\nSecond.\n\nThird.\n")
        await press(MacEditorUndoManager.undo, in: left)
        assertEverySideShows(Self.original)
        await press(MacEditorUndoManager.redo, in: right)
        assertEverySideShows("FirstAAA.\n\nSecond.\n\nThird.\n")
    }

    func testAWordBeingComposedStaysWhileTheOtherSideUndoes() async throws {
        let left = try await openSide(), right = try await openSide()
        await type("AAA", after: "First", in: left)
        right.window.makeFirstResponder(right.textView)
        right.textView.setSelectedRange(NSRange(location: NSMaxRange((right.textView.string as NSString).range(of: "Third")), length: 0))
        right.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        await press(MacEditorUndoManager.undo, in: left)
        right.window.makeFirstResponder(right.textView)
        right.textView.insertText("你", replacementRange: NSRange(location: NSNotFound, length: 0))
        await waitForTheNextTurn()

        XCTAssertTrue(right.textView.string.contains("Third你."))
        assertEverySideShows(left.session.text)
        for _ in 0..<8 where left.coordinator.noteUndoManager.canUndo { await press(MacEditorUndoManager.undo, in: left) }
        assertEverySideShows(Self.original)
    }

    /// Two editors behind other tabs asked each other without end what the next step is called, and the app quit.
    func testTheMenuNamesAStepWithTwoEditorsBehindOtherTabs() async throws {
        let left = try await openSide(), middle = try await openSide(), right = try await openSide()
        for hidden in [middle, right] { hidden.coordinator.suspend(hidden.scrollView) }
        await type("AAA", after: "First", in: left)
        await press(MacEditorUndoManager.undo, in: left)

        XCTAssertTrue(left.coordinator.noteUndoManager.canRedo)
        for editor in editors {
            XCTAssertFalse(editor.coordinator.noteUndoManager.redoActionName.contains("\n"))
            XCTAssertEqual(editor.coordinator.noteUndoManager.undoActionName, "")
        }
    }

    /// Text asked for on one side and not put in yet went to where its place had been before the other side's words.
    func testTextWaitingForTheEditorKeepsItsPlaceWhenTheOtherSideTypesAboveIt() async throws {
        let left = try await openSide(), right = try await openSide()
        let placeOfInsertion = NSMaxRange((Self.original as NSString).range(of: "Third"))
        right.session.request(EditorInsertion(text: " asked for", range: NSRange(location: placeOfInsertion, length: 0)))
        await type("AAA", after: "First", in: left)
        // As the pane's next update does.
        while right.session.pendingInsertion != nil { _ = right.coordinator.applyPendingInsertions(to: right.textView) }
        right.coordinator.showTextFromElsewhere(in: right.textView)
        await waitForTheNextTurn()
        assertEverySideShows("FirstAAA.\n\nSecond.\n\nThird asked for.\n")
    }

    /// With changes above and below a word being composed, the word went to the end of all between them.
    func testAWordBeingComposedKeepsItsPlaceBetweenTwoChangesOfTheOtherSide() async throws {
        let left = try await openSide(), right = try await openSide()
        right.window.makeFirstResponder(right.textView)
        right.textView.setSelectedRange(NSRange(location: NSMaxRange((right.textView.string as NSString).range(of: "Second")), length: 0))
        right.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        await type("AAA", after: "First", in: left)
        await type("CCC", after: "Third", in: left)
        right.window.makeFirstResponder(right.textView)
        right.textView.insertText("你", replacementRange: NSRange(location: NSNotFound, length: 0))
        await waitForTheNextTurn()
        assertEverySideShows("FirstAAA.\n\nSecond你.\n\nThirdCCC.\n")
    }

    /// The side that follows an Undo into the code its cursor is in formatted that code as the cursor left it: a new edit.
    func testAnUndoOnOneSideLeavesTheCodeOfTheOtherSidesCursorAsItIs() async throws {
        let code = "Before.\n\n```c\nint main(){\nreturn 0;\n}\n```\n\nAfter.\n"
        let left = try await openSide(text: code), right = try await openSide()
        for editor in editors { editor.coordinator.configuration.formatsCodeBlocks = true }
        await type("2", after: "return 0", in: left)
        right.window.makeFirstResponder(right.textView)
        right.textView.setSelectedRange(NSRange(location: (right.textView.string as NSString).range(of: "return").location, length: 0))
        await waitForTheNextTurn()
        await press(MacEditorUndoManager.undo, in: left)

        right.window.makeFirstResponder(right.textView)
        right.textView.setSelectedRange(NSRange(location: 0, length: 0))
        await waitForTheNextTurn()
        await waitForTheNextTurn()
        assertEverySideShows(code)
        XCTAssertTrue(left.coordinator.noteUndoManager.canRedo)
    }

    /// A task ticked in the reading view of one side is a step on the other, and so is its Undo in the window.
    func testATickInTheReadingViewAndItsUndoAreStepsOnTheOtherSide() async throws {
        let tasks = "- [ ] First\n- [ ] Second\n", ticked = "- [ ] First\n- [x] Second\n"
        let left = try await openSide(text: tasks), right = try await openSide()
        await type(" typed", after: "First", in: right)
        left.coordinator.suspend(left.scrollView)
        left.session.viewMode = .reading
        let windowHistory = UndoManager(), readingView = NSObject()
        left.session.readingViewSteps.inWindow.show(in: windowHistory, by: readingView)
        XCTAssertFalse(windowHistory.canUndo, "What was typed is not in sight as a step.")

        let statusOffset = NSMaxRange((left.session.text as NSString).range(of: "- [ ] Second")) - " ] Second".utf16.count
        XCTAssertTrue(left.session.toggleTask(at: try XCTUnwrap(ReadingTasks.location(ofStatusAt: statusOffset, in: left.session.text))))
        let tickedAndTyped = ticked.replacingOccurrences(of: "First", with: "First typed")
        XCTAssertEqual(right.textView.string, tickedAndTyped)
        XCTAssertEqual(right.coordinator.noteUndoManager.undoActionName, "Change Task")
        windowHistory.undo()
        XCTAssertEqual(right.textView.string, tasks.replacingOccurrences(of: "First", with: "First typed"))
        XCTAssertEqual(right.coordinator.noteUndoManager.redoActionName, "Change Task")
        windowHistory.redo()
        XCTAssertEqual(right.textView.string, tickedAndTyped)
        await waitForTheNextTurn()

        await press(MacEditorUndoManager.undo, in: right)
        await press(MacEditorUndoManager.undo, in: right)
        XCTAssertEqual(right.textView.string, tasks)
        XCTAssertEqual(left.session.text, tasks)
        XCTAssertFalse(windowHistory.canUndo, "The tick has been taken back on the other side.")

        left.hostScrollViewAgain()
        left.session.viewMode = .livePreview
        left.coordinator.resume(left.scrollView)
        left.coordinator.showTextFromElsewhere(in: left.textView)
        await waitForTheNextTurn()
        assertEverySideShows(tasks)
        await press(MacEditorUndoManager.redo, in: left)
        await press(MacEditorUndoManager.redo, in: left)
        assertEverySideShows(tickedAndTyped)
    }
}
#endif
