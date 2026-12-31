/**
 * File: NoteUndoOnBothSidesHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of Undo and Redo in a note open on both sides of a split on the iPad.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 31/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// A note is one document with one history, on the iPad as on the Mac (`MacSharedNoteHistoryTests`): Undo and Redo go in the
/// order of the edits, whichever side made them and whichever is asked.
@MainActor
final class NoteUndoOnBothSidesHostedTests: XCTestCase {
    /// A table's delimiter row and the properties' lines, which the system's smart dashes once turned into em dashes.
    private static let original = "---\ntopic: heat\n---\n\nFirst.\n\n| a | b |\n| --- | --- |\n| 1 | 2 |\n\nSecond.\n"

    private typealias Sides = (left: MarkdownTextView, right: MarkdownTextView, sessions: [MarkdownSession])

    private var window: UIWindow?

    override func tearDown() async throws {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// Shows the note, open on one side or both, and gives the workspace and the editor of a session of it.
    private func show(_ text: String, onBothSides: Bool) async throws -> (workspace: WorkspaceModel, sessions: () -> [MarkdownSession], editor: (MarkdownSession) -> MarkdownTextView?) {
        let vault = try TemporaryVault.make(prefix: "NoteUndoOnBothSides", files: ["Note.md": text], for: self)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault.root)
        workspace.store = VaultStore(root: vault.root)
        workspace.index = try VaultIndex(databaseURL: vault.root.appendingPathComponent("index.sqlite"))
        let notePath = try VaultPath("Note.md")
        await workspace.open(notePath, placement: .currentTab)
        if onBothSides { workspace.splitRight() }
        func tabs() -> [UUID] { workspace.layout.groups.compactMap { group in workspace.layout.tabID(showing: notePath, inGroup: group.id) } }
        XCTAssertEqual(tabs().count, onBothSides ? 2 : 1, "Split Right shows the note on the new side.")
        for tab in tabs() { await workspace.loadDocumentIfNeeded(for: tab) }

        let controller = UIHostingController(rootView: GraphiteRootView(workspace: workspace))
        controller.traitOverrides.horizontalSizeClass = .regular
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { connectedScene in connectedScene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        self.window = window
        window.frame = CGRect(origin: .zero, size: CGSize(width: 1194, height: 834))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        return (workspace, { tabs().compactMap { tab in workspace.document(for: tab).markdownSession } }, { session in
            Self.editors(in: controller.view).first { editor in (editor.delegate as? NativeMarkdownEditor.Coordinator)?.session === session && editor.window != nil }
        })
    }

    /// The editors of the note on both sides, from left to right.
    private func openOnBothSides(_ text: String = original) async throws -> Sides {
        let shown = try await show(text, onBothSides: true)
        let sessions = shown.sessions()
        XCTAssertEqual(sessions.count, 2)
        for session in sessions { session.viewMode = .source }
        try await waitUntil("the note's editors on both sides") { sessions.allSatisfy { session in shown.editor(session)?.text == text } }
        return (try XCTUnwrap(shown.editor(sessions[0])), try XCTUnwrap(shown.editor(sessions[1])), sessions)
    }

    private static func editors(in parent: UIView) -> [MarkdownTextView] {
        parent.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + editors(in: child) }
    }

    private static func showsItsCursor(_ editor: MarkdownTextView) -> Bool {
        guard let cursor = editor.selectedTextRange?.end else { return false }
        return editor.bounds.intersects(editor.caretRect(for: cursor))
    }

    /// Types with the keyboard in `editor`, each letter in an event of its own.
    private func type(_ word: String, after precedingText: String, in editor: MarkdownTextView) async throws {
        try await type(word, over: NSRange(location: NSMaxRange((editor.text as NSString).range(of: precedingText)), length: 0), in: editor)
    }

    private func type(_ word: String, over range: NSRange, in editor: MarkdownTextView) async throws {
        // As the app asks: the text view takes the keyboard only after a touch or this.
        editor.beginEditing()
        XCTAssertTrue(editor.isFirstResponder)
        editor.selectedRange = range
        for character in word {
            let expectedText = (editor.text as NSString).replacingCharacters(in: editor.selectedRange, with: String(character))
            editor.insertText(String(character))
            XCTAssertEqual(editor.text, expectedText)
            try await waitForTheNextTurn(in: editor)
        }
    }

    /// Lets the run loop turn, as between two keys: the step of what is typed at once ends with it.
    private func waitForTheNextTurn(in editor: MarkdownTextView) async throws {
        try await waitUntil("the turn has ended") { editor.undoManager?.groupingLevel == 0 }
    }

    /// Undo or Redo as ⌘Z and the Edit menu ask for them: sent to what has the keyboard.
    private func press(_ command: String, in editor: MarkdownTextView) {
        editor.beginEditing()
        let action = NSSelectorFromString(command)
        XCTAssertTrue(editor.canPerformAction(action, withSender: nil), command)
        XCTAssertTrue(UIApplication.shared.sendAction(action, to: nil, from: nil, for: nil), command)
    }

    private func assertBothSidesShow(_ text: String, _ sides: Sides, _ step: String = "") async throws {
        for session in sides.sessions { XCTAssertEqual(session.text, text, step) }
        try await waitUntil("both sides show it, \(step)") { sides.left.text == text && sides.right.text == text }
    }

    /// Whatever the histories hold, both sides show the same text after each step, and it is one the note had.
    func testUndoAndRedoOfEitherSideLeaveBothSidesAlikeAndNothingGarbled() async throws {
        let sides = try await openOnBothSides()
        let withFirst = Self.original.replacingOccurrences(of: "First.", with: "First one.")
        let withBoth = withFirst.replacingOccurrences(of: "Second.", with: "Second two.")
        try await type(" one", after: "First", in: sides.left)
        try await assertBothSidesShow(withFirst, sides, "typed on the left")
        try await type(" two", after: "Second", in: sides.right)
        try await assertBothSidesShow(withBoth, sides, "typed on the right")

        for (editor, isUndo) in [(sides.left, true), (sides.right, true), (sides.right, false), (sides.left, true), (sides.left, false)] {
            // Also with the keyboard on the other side, as the Undo button of a side is used.
            if isUndo { editor.undoManager?.undo() } else { editor.undoManager?.redo() }
            let text = sides.sessions[0].text
            try await assertBothSidesShow(text, sides, isUndo ? "after an Undo" : "after a Redo")
            XCTAssertEqual(text.filter { character in character == "-" }.count, Self.original.filter { character in character == "-" }.count)
            XCTAssertTrue(text.hasPrefix("---\ntopic: heat\n---\n\nFirst"), text)
            XCTAssertTrue(text.contains("| --- | --- |\n| 1 | 2 |\n\nSecond"), text)
        }
    }

    private static let threeLines = "First.\n\nSecond.\n\nThird.\n"

    /// A word goes at a time, the newest first, whichever side is asked.
    func testUndoGoesThroughTheWordsOfBothSidesFromEitherSide() async throws {
        let sides = try await openOnBothSides(Self.threeLines)
        let states = [Self.threeLines, "First one.\n\nSecond.\n\nThird.\n", "First one.\n\nSecond two.\n\nThird.\n", "First one.\n\nSecond two.\n\nThird three.\n"]
        for (index, editor) in [sides.left, sides.right, sides.left].enumerated() {
            try await type([" one", " two", " three"][index], after: ["First", "Second", "Third"][index], in: editor)
            try await assertBothSidesShow(states[index + 1], sides)
        }

        for (editor, state) in [(sides.right, states[2]), (sides.left, states[1]), (sides.right, states[0])] {
            press("undo:", in: editor)
            try await assertBothSidesShow(state, sides, "after an Undo")
        }
        for session in sides.sessions {
            XCTAssertFalse(session.undoAvailability.canUndo)
            XCTAssertTrue(session.undoAvailability.canRedo)
        }
        XCTAssertFalse(sides.left.canPerformAction(NSSelectorFromString("undo:"), withSender: nil))
        for (editor, state) in [(sides.left, states[1]), (sides.right, states[2]), (sides.left, states[3])] {
            press("redo:", in: editor)
            try await assertBothSidesShow(state, sides, "after a Redo")
        }
        for session in sides.sessions {
            XCTAssertTrue(session.undoAvailability.canUndo)
            XCTAssertFalse(session.undoAvailability.canRedo)
        }
    }

    func testTypingOfTwoSidesIsNeverOneStep() async throws {
        let sides = try await openOnBothSides(Self.threeLines)
        try await type("ab", after: "First", in: sides.left)
        try await assertBothSidesShow("Firstab.\n\nSecond.\n\nThird.\n", sides)
        try await type("cd", after: "Firstab", in: sides.right)
        try await assertBothSidesShow("Firstabcd.\n\nSecond.\n\nThird.\n", sides)
        try await type("ef", after: "Firstabcd", in: sides.left)
        try await assertBothSidesShow("Firstabcdef.\n\nSecond.\n\nThird.\n", sides)
        for (editor, word) in [(sides.right, "Firstabcd"), (sides.left, "Firstab"), (sides.right, "First")] {
            press("undo:", in: editor)
            try await assertBothSidesShow(word + ".\n\nSecond.\n\nThird.\n", sides)
        }
    }

    func testTheSideAskedShowsWhatChangedAndTheOtherStaysWhereItWas() async throws {
        let lines = (1...200).map { number in "Line \(number) of the lecture." }.joined(separator: "\n\n")
        let sides = try await openOnBothSides(lines)
        try await type("END", after: "Line 190", in: sides.left)
        try await waitUntil("the word is on the right") { sides.right.text == sides.left.text }
        try await type("TOP", after: "Line 2", in: sides.right)
        try await waitUntil("the word is on the left") { sides.right.text == sides.left.text }
        try await waitUntil("the left is at the end") { sides.left.contentOffset.y > 1_000 }
        sides.right.setContentOffset(CGPoint(x: 0, y: -sides.right.adjustedContentInset.top), animated: false)
        let cursorOnTheRight = sides.right.selectedRange, placeOnTheRight = sides.right.contentOffset.y

        press("undo:", in: sides.left)
        try await waitUntil("the word is gone on the right") { sides.right.text == sides.left.text }
        XCTAssertEqual(sides.left.selectedRange, NSRange(location: NSMaxRange((sides.left.text as NSString).range(of: "Line 2")), length: 0), "The cursor goes to the other side's edit.")
        try await waitUntil("it is scrolled to, at \(sides.left.contentOffset.y)") { Self.showsItsCursor(sides.left) }
        XCTAssertLessThan(sides.left.contentOffset.y, 1_000)
        XCTAssertEqual(sides.right.selectedRange.location, cursorOnTheRight.location - 3, "The cursor stays behind its words.")

        press("undo:", in: sides.left)
        try await assertBothSidesShow(lines, sides)
        try await waitUntil("the left is at the end again") { sides.left.contentOffset.y > 1_000 && Self.showsItsCursor(sides.left) }
        XCTAssertEqual(sides.right.contentOffset.y, placeOnTheRight, accuracy: 1, "The side not asked stays where it was.")
        XCTAssertEqual(sides.right.selectedRange.location, cursorOnTheRight.location - 3)
    }

    /// A scroll takes a third of a second, in which a change made elsewhere may arrive.
    func testAScrollUnderWayGoesOnWhenTheOtherSidesTextArrives() async throws {
        let lines = (1...200).map { number in "Line \(number) of the lecture." }.joined(separator: "\n\n")
        let sides = try await openOnBothSides(lines)
        var hasArrivedDuringAScroll = false
        for attempt in 1...5 {
            sides.left.setContentOffset(.zero, animated: false)
            sides.left.setContentOffset(CGPoint(x: 0, y: 3_000), animated: true)
            XCTAssertNotNil(sides.left.offsetBeingScrolledTo)
            sides.sessions[1].text = lines.replacingOccurrences(of: "Line 2 of", with: "Line 2 (\(attempt)) of")
            try await waitUntil("the change is on the left") { sides.left.text == sides.sessions[1].text }
            if sides.left.contentOffset.y < 2_999 { hasArrivedDuringAScroll = true }
            try await waitUntil("the scroll has ended") { sides.left.offsetBeingScrolledTo == nil }
            XCTAssertEqual(sides.left.contentOffset.y, 3_000, accuracy: 1)
        }
        XCTAssertTrue(hasArrivedDuringAScroll, "Nothing was tested: each change arrived after its scroll.")
    }

    func testASideOpenedLaterUndoesAndRedoesWhatWasTypedBefore() async throws {
        let shown = try await show(Self.threeLines, onBothSides: false)
        let firstSession = try XCTUnwrap(shown.sessions().first)
        firstSession.viewMode = .source
        try await waitUntil("the note's editor") { shown.editor(firstSession)?.text == Self.threeLines }
        let first = try XCTUnwrap(shown.editor(firstSession))
        try await type(" one", after: "First", in: first)
        try await type(" two", after: "Second", in: first)
        shown.workspace.splitRight()
        try await waitUntil("the note is on both sides") { shown.sessions().count == 2 }
        let laterSession = try XCTUnwrap(shown.sessions().first { session in session !== firstSession })
        laterSession.viewMode = .source
        try await waitUntil("the later side's editor") { shown.editor(laterSession)?.text == firstSession.text && shown.editor(firstSession) != nil }
        let later = try XCTUnwrap(shown.editor(laterSession)), sides = (left: try XCTUnwrap(shown.editor(firstSession)), right: later, sessions: [firstSession, laterSession])
        XCTAssertTrue(laterSession.undoAvailability.canUndo)

        press("undo:", in: later)
        try await assertBothSidesShow("First one.\n\nSecond.\n\nThird.\n", sides)
        press("undo:", in: later)
        try await assertBothSidesShow(Self.threeLines, sides)
        XCTAssertFalse(laterSession.undoAvailability.canUndo)
        press("redo:", in: later)
        try await assertBothSidesShow("First one.\n\nSecond.\n\nThird.\n", sides)
    }

    func testAWordBeingComposedStaysWhileTheOtherSideUndoes() async throws {
        let sides = try await openOnBothSides(Self.threeLines)
        try await type(" one", after: "First", in: sides.left)
        try await assertBothSidesShow("First one.\n\nSecond.\n\nThird.\n", sides)
        sides.right.beginEditing()
        sides.right.selectedRange = NSRange(location: NSMaxRange((sides.right.text as NSString).range(of: "Third")), length: 0)
        sides.right.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        try await waitForTheNextTurn(in: sides.right)
        // Without the keyboard, which would end the composition, as with the other side's Undo button.
        sides.left.undoManager?.undo()
        XCTAssertNotNil(sides.right.markedTextRange, "The other side goes on composing.")
        sides.right.insertText("你")
        try await waitForTheNextTurn(in: sides.right)

        XCTAssertTrue(sides.right.text.contains("Third你."), sides.right.text)
        try await assertBothSidesShow(sides.right.text, sides)
        for _ in 0..<8 where sides.left.undoManager?.canUndo == true { sides.left.undoManager?.undo() }
        try await assertBothSidesShow(Self.threeLines, sides)
    }

    /// Undo while a word is composed here takes back the word and leaves nothing of it marked.
    func testUndoWhileAWordIsComposedTakesTheWordBack() async throws {
        let sides = try await openOnBothSides(Self.threeLines)
        try await type(" one", after: "First", in: sides.left)
        sides.left.selectedRange = NSRange(location: NSMaxRange((sides.left.text as NSString).range(of: "Third")), length: 0)
        sides.left.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        try await waitForTheNextTurn(in: sides.left)
        press("undo:", in: sides.left)
        XCTAssertNil(sides.left.markedTextRange)
        try await assertBothSidesShow("First one.\n\nSecond.\n\nThird.\n", sides)
        press("undo:", in: sides.left)
        try await assertBothSidesShow(Self.threeLines, sides)
    }

    /// A command is one step, with the cursor where it was before it and after it.
    func testACommandIsOneStepOnBothSides() async throws {
        let sides = try await openOnBothSides(Self.threeLines)
        let coordinator = try XCTUnwrap(sides.left.delegate as? NativeMarkdownEditor.Coordinator)
        try await type(" one", after: "First", in: sides.left)
        let selected = (sides.left.text as NSString).range(of: "Second")
        sides.left.selectedRange = selected
        coordinator.run(.bold, in: sides.left)
        let selectionAfter = sides.left.selectedRange
        try await waitForTheNextTurn(in: sides.left)
        let withBold = "First one.\n\n**Second**.\n\nThird.\n"
        try await assertBothSidesShow(withBold, sides)

        press("undo:", in: sides.left)
        try await assertBothSidesShow("First one.\n\nSecond.\n\nThird.\n", sides)
        XCTAssertEqual(sides.left.selectedRange, selected)
        press("redo:", in: sides.left)
        try await assertBothSidesShow(withBold, sides)
        XCTAssertEqual(sides.left.selectedRange, selectionAfter)
        press("undo:", in: sides.right)
        press("undo:", in: sides.right)
        try await assertBothSidesShow(Self.threeLines, sides)
    }

    /// A task ticked in the reading view of one side is a step on the other, and so is its Undo in the window.
    func testATickInTheReadingViewAndItsUndoAreStepsOnTheOtherSide() async throws {
        let tasks = "- [ ] First\n- [ ] Second\n", typed = "- [ ] First typed\n- [ ] Second\n", tickedAndTyped = "- [ ] First typed\n- [x] Second\n"
        let sides = try await openOnBothSides(tasks), reader = sides.sessions[0]
        try await type(" typed", after: "First", in: sides.right)
        reader.viewMode = .reading
        let windowHistory = UndoManager(), readingView = NSObject()
        let statusOffset = NSMaxRange((reader.text as NSString).range(of: "- [ ] Second")) - " ] Second".utf16.count
        XCTAssertTrue(reader.toggleTask(at: try XCTUnwrap(ReadingTasks.location(ofStatusAt: statusOffset, in: reader.text))))
        try await waitUntil("the tick is on the other side") { sides.right.text == tickedAndTyped }
        XCTAssertEqual(sides.right.undoManager?.undoActionName, "Change Task")
        // Given to this history only now: the reading view on screen gives its steps to the history of its window.
        reader.readingViewSteps.inWindow.show(in: windowHistory, by: readingView)
        windowHistory.undo()
        XCTAssertEqual(sides.sessions[1].text, typed)
        XCTAssertEqual(sides.right.undoManager?.redoActionName, "Change Task")
        windowHistory.redo()
        XCTAssertEqual(sides.sessions[1].text, tickedAndTyped)
        try await waitUntil("the tick is there again") { sides.right.text == tickedAndTyped }

        press("undo:", in: sides.right)
        XCTAssertEqual(reader.text, typed)
        XCTAssertFalse(windowHistory.canUndo, "The tick has been taken back on the other side.")
        press("undo:", in: sides.right)
        XCTAssertEqual(reader.text, tasks)
    }

    /// Any edits of two sides, taken back and made again from either: always the texts the note had, in their order.
    func testRandomEditsOfTwoSidesGoBackAndForthAsOneListOfTexts() async throws {
        let words = ["one", "👍", "é", "- ", " 你好", "aaa"]
        let sides = try await openOnBothSides(Self.threeLines)
        var random = SeededRandomNumberGenerator(seed: 1_874)
        var states = [Self.threeLines], current = 0
        for step in 0..<80 {
            let editor = Bool.random(using: &random) ? sides.left : sides.right
            switch Int.random(in: 0..<10, using: &random) {
            case 0..<3:
                editor.undoManager?.undo()
                current = max(current - 1, 0)
            case 3..<5:
                editor.undoManager?.redo()
                current = min(current + 1, states.count - 1)
            default:
                let source = editor.text as NSString
                let start = source.rangeOfComposedCharacterSequence(at: Int.random(in: 0..<source.length, using: &random)).location
                let length = Int.random(in: 0...2, using: &random) == 0 ? min(3, source.length - start) : 0
                let range = length > 0 ? source.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: length)) : NSRange(location: start, length: 0)
                // So the word does not go on with the one before it where both are at one place.
                sides.sessions[0].history.beginStepOfItsOwn()
                try await type(words.randomElement(using: &random) ?? "x", over: range, in: editor)
                if editor.text != states[current] {
                    states = Array(states[...current]) + [editor.text]
                    current += 1
                }
            }
            try await assertBothSidesShow(states[current], sides, "step \(step)")
        }
        while sides.left.undoManager?.canUndo == true { sides.left.undoManager?.undo() }
        try await assertBothSidesShow(Self.threeLines, sides, "all taken back")
        while sides.right.undoManager?.canRedo == true { sides.right.undoManager?.redo() }
        try await assertBothSidesShow(try XCTUnwrap(states.last), sides, "all made again")
    }
}
#endif
