/**
 * File: UiEditorEditTrackingTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Live Preview's edit tracking keeps blocks and styling in step with the text whichever path changed it.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 23/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// Live Preview's edit tracking, which keeps blocks and styling in step with the text
/// whichever path changed it. These run the same logic the iPad editor runs.
@MainActor
final class UiEditorEditTrackingTests: XCTestCase {
    /// Replaces `range` of `source` and returns the new text and the edit as the text
    /// storage reports it.
    private func edit(_ source: String, replacing range: NSRange, with replacement: String) -> (text: NSString, edit: CharacterEdit) {
        let newText = (source as NSString).replacingCharacters(in: range, with: replacement) as NSString
        let replacementLength = (replacement as NSString).length
        return (newText, CharacterEdit(editedRange: NSRange(location: range.location, length: replacementLength), changeInLength: replacementLength - range.length))
    }

    private func textState(for source: String) -> LivePreviewTextState {
        let textState = LivePreviewTextState()
        textState.update(source: source as NSString, findsBlocks: true, isRendered: { _ in true })
        return textState
    }

    // MARK: Stale blocks during an edit (C1)

    /// Backspace on the line above a table that ends the note used to style the new text
    /// with the table's old range, which runs past the end and raised NSRangeException.
    func testBlocksNeverRunPastTheTextAfterBackspaceAboveATableAtTheEnd() {
        let source = "Intro line\n| a | b |\n| - | - |\n| 1 | 2 |"
        let textState = textState(for: source)
        XCTAssertEqual(textState.blockEntries.map(\.range), [NSRange(location: 11, length: 29)])
        let (newText, backspace) = edit(source, replacing: NSRange(location: 9, length: 1), with: "")
        XCTAssertTrue(textState.recordCharacterEdit(backspace, revealedRange: NSRange(location: 0, length: 11)))
        // Until the blocks are found again, nothing may style with them.
        XCTAssertTrue(textState.cachesDescribeOldText)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        XCTAssertFalse(textState.cachesDescribeOldText)
        XCTAssertEqual(textState.blockEntries.map(\.range), [NSRange(location: 10, length: 29)])
        for entry in textState.blockEntries { XCTAssertLessThanOrEqual(NSMaxRange(entry.range), newText.length) }
    }

    /// Only the first edit since the caches last described the text schedules a settle.
    func testOnlyTheFirstEditBeforeASettleReportsItself() {
        let textState = textState(for: "one two")
        XCTAssertTrue(textState.recordCharacterEdit(CharacterEdit(editedRange: NSRange(location: 7, length: 1), changeInLength: 1), revealedRange: nil))
        XCTAssertFalse(textState.recordCharacterEdit(CharacterEdit(editedRange: NSRange(location: 8, length: 1), changeInLength: 1), revealedRange: nil))
        XCTAssertEqual(textState.history.revision, 2)
    }

    /// The cursor right after a block that does not end with a line break is inside it; a
    /// block ending in `\r\n` does end with one.
    func testCursorAfterABlockEndingInCarriageReturnLineFeedIsOutsideIt() {
        let crlfSource = "| a |\r\n| - |\r\nnext" as NSString
        XCTAssertFalse(LivePreviewBlockActivity.isActive(blockRange: NSRange(location: 0, length: 14), selection: NSRange(location: 14, length: 0), in: crlfSource))
        let unterminatedSource = "| a |\n| - |" as NSString
        XCTAssertTrue(LivePreviewBlockActivity.isActive(blockRange: NSRange(location: 0, length: 11), selection: NSRange(location: 11, length: 0), in: unterminatedSource))
        // A block that no longer fits the text is never active, and never read past the end.
        XCTAssertFalse(LivePreviewBlockActivity.isActive(blockRange: NSRange(location: 0, length: 40), selection: NSRange(location: 40, length: 0), in: unterminatedSource))
    }

    // MARK: What an edit restyles (F169, F184, F170)

    func testBackspaceInsideAParagraphRestylesOnlyItsLine() {
        let source = "First paragraph here\n\nSome paragraph text here\n\nLast line"
        let textState = textState(for: source)
        let (newText, backspace) = edit(source, replacing: NSRange(location: 30, length: 1), with: "")
        textState.recordCharacterEdit(backspace, revealedRange: NSRange(location: 22, length: 25))
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        let revealedRange = newText.lineRange(for: NSRange(location: 29, length: 0))
        XCTAssertEqual(textState.takeRestylePlan(revealedRange: revealedRange), .ranges([NSRange(location: 22, length: 24)]))
    }

    func testReturnAndTypingOnAnAliasedLinkLineDoNotRestyleEverything() {
        let source = "Intro\n\nSee [[Note|alias]] here\n\nEnd"
        let textState = textState(for: source)
        let (typedText, typing) = edit(source, replacing: NSRange(location: 29, length: 0), with: "s")
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: typedText, findsBlocks: true, isRendered: { _ in true })
        guard case .ranges = textState.takeRestylePlan(revealedRange: nil) else { return XCTFail("Typing on a link line restyled the whole note") }

        let (returnText, newLine) = edit(typedText as String, replacing: NSRange(location: 30, length: 0), with: "\n")
        textState.recordCharacterEdit(newLine, revealedRange: nil)
        textState.update(source: returnText, findsBlocks: true, isRendered: { _ in true })
        guard case .ranges = textState.takeRestylePlan(revealedRange: nil) else { return XCTFail("Return restyled the whole note") }
    }

    /// Typing `>` on the empty line after a callout extends the callout; the whole
    /// callout is restyled, not only the typed line, so none of it stays concealed.
    func testExtendingACalloutRestylesTheWholeCallout() {
        let source = "> [!note] Title\n> body line\n\nnext"
        let textState = textState(for: source)
        XCTAssertEqual(textState.blockEntries.map(\.range), [NSRange(location: 0, length: 28)])
        let (newText, typing) = edit(source, replacing: NSRange(location: 28, length: 0), with: ">")
        textState.recordCharacterEdit(typing, revealedRange: NSRange(location: 28, length: 1))
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        XCTAssertEqual(textState.blockEntries.map(\.range), [NSRange(location: 0, length: 30)])
        guard case .ranges(let ranges) = textState.takeRestylePlan(revealedRange: newText.lineRange(for: NSRange(location: 28, length: 0))) else {
            return XCTFail("Expected a partial restyle")
        }
        XCTAssertTrue(ranges.contains { range in NSIntersectionRange(range, NSRange(location: 0, length: 30)) == NSRange(location: 0, length: 30) })
    }

    func testOpeningACodeFenceRestylesEverything() {
        let source = "``\nlet value = 1\n"
        let textState = textState(for: source)
        let (newText, typing) = edit(source, replacing: NSRange(location: 2, length: 0), with: "`")
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        XCTAssertEqual(textState.takeRestylePlan(revealedRange: nil), .everything)
    }

    /// Whether the edit restyles the whole note, as one that changes the lines below it must.
    private func restylesEverything(_ source: String, replacing fragment: String, with replacement: String) -> Bool {
        let textState = textState(for: source)
        let (newText, change) = edit(source, replacing: (source as NSString).range(of: fragment), with: replacement)
        textState.recordCharacterEdit(change, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        return textState.takeRestylePlan(revealedRange: nil) == .everything
    }

    /// Backspace at the start of a fence joins it to the line above, and Return in front of one gives it its own line: the
    /// lines below kept their old styling, since only the line above was read.
    func testALineBreakTakenOutOrPutInBesideAFenceRestylesEverything() {
        XCTAssertTrue(restylesEverything("```c\nint a;\n}\n```\n\nEnd\n", replacing: "}\n", with: "}"))
        XCTAssertTrue(restylesEverything("Text ```c\nint a;\n\nEnd\n", replacing: "Text ", with: "Text\n"))
        XCTAssertFalse(restylesEverything("Text one\ntwo\n\nEnd\n", replacing: "one\n", with: "one"), "No fence is near.")
    }

    /// Code in a quote ends where the quote does: taking `> ` off one of its lines makes the closing fence open code.
    func testTakingALineOutOfAQuoteWithCodeRestylesEverything() {
        let source = "> ```c\n> int a;\n> int b;\n> ```\nAfter\n"
        XCTAssertTrue(restylesEverything(source, replacing: "> int b;", with: "int b;"))
        XCTAssertTrue(restylesEverything("> ```c\n> int a;\n\n> ```\nAfter\n", replacing: "\n\n>", with: "\n> \n>"))
        XCTAssertFalse(restylesEverything(source, replacing: "int b;", with: "int c;"), "Typing in the code changes its line only.")
        XCTAssertFalse(restylesEverything("> one\n> two\n> three\n", replacing: "> two", with: "two"), "The quote holds no code.")
    }

    /// A fence indented like code is one only in its list item: without the item's marker it is text.
    func testTakingTheMarkerOffAnItemWithCodeRestylesEverything() {
        let source = "1. one\n   - two\n\n     ```c\n     int a;\n     ```\nEnd\n"
        XCTAssertTrue(restylesEverything(source, replacing: "   - two", with: "two"))
        XCTAssertFalse(restylesEverything(source, replacing: "two", with: "twos"))
        XCTAssertFalse(restylesEverything(source, replacing: "   - two\n", with: "   - two\n   - three\n"), "The code is in the same column.")
    }

    /// Undo moves the cursor far from where it was; the lines revealed before the edit are
    /// restyled with it, so their markup does not stay showing.
    func testLinesRevealedBeforeAnEditAreRestyledWithIt() {
        let source = "line one\nline two\nline three\nline four\n"
        let textState = textState(for: source)
        let (newText, undo) = edit(source, replacing: NSRange(location: 0, length: 0), with: "x")
        textState.recordCharacterEdit(undo, revealedRange: NSRange(location: 29, length: 10))
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        guard case .ranges(let ranges) = textState.takeRestylePlan(revealedRange: NSRange(location: 0, length: 10)) else { return XCTFail("Expected a partial restyle") }
        XCTAssertTrue(ranges.contains(NSRange(location: 30, length: 10)), "\(ranges)")
    }

    /// Markup that starts right after the revealed lines shows too, so when an edit moves
    /// the revealed lines away, the line after the old ones is restyled to hide it again.
    func testLineAfterTheLinesRevealedBeforeAnEditIsRestyledWithThem() {
        let source = "line one\nline two\nline three\n**bold** four\nline five\n"
        let textState = textState(for: source)
        let (newText, undo) = edit(source, replacing: NSRange(location: 0, length: 0), with: "x")
        textState.recordCharacterEdit(undo, revealedRange: NSRange(location: 18, length: 11))
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        guard case .ranges(let ranges) = textState.takeRestylePlan(revealedRange: NSRange(location: 0, length: 10)) else { return XCTFail("Expected a partial restyle") }
        let followingLine = newText.range(of: "**bold** four\n")
        XCTAssertTrue(ranges.contains { range in NSIntersectionRange(range, followingLine) == followingLine }, "\(ranges)")
    }

    // MARK: Moving blocks instead of scanning again (F275)

    func testTypingInAParagraphMovesBlocksWithoutFindingThemAgain() {
        let source = "Paragraph\n\n| a |\n| - |\n\nMore"
        let textState = textState(for: source)
        let tableKey = textState.blockEntries.first?.key
        let (newText, typing) = edit(source, replacing: NSRange(location: 4, length: 0), with: "xyz")
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        // The moved range is exactly where a new scan finds the table.
        let scannedRanges = LivePreviewBlockScanner.blocks(in: newText).map(\.range)
        XCTAssertEqual(scannedRanges.count, 1)
        XCTAssertEqual(scannedRanges.first?.location, 14)
        XCTAssertEqual(textState.blockEntries.map(\.range), scannedRanges)
        XCTAssertEqual(textState.blockEntries.first?.key, tableKey)
    }

    func testTypingBlockSyntaxFindsBlocksAgain() {
        let source = "Paragraph\n\nrule\n"
        let textState = textState(for: source)
        XCTAssertTrue(textState.blockEntries.isEmpty)
        let (newText, typing) = edit(source, replacing: NSRange(location: 11, length: 4), with: "---")
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        XCTAssertEqual(textState.blockEntries.map(\.block.kind), [.horizontalRule])
    }

    /// Types `replacement` over `range` and checks that the blocks are those a new scan
    /// finds: their kinds, ranges, sources, and keys.
    private func assertBlocksMatchAScan(afterTyping replacement: String, over range: NSRange, in source: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let textState = textState(for: source)
        let (newText, typing) = edit(source, replacing: range, with: replacement)
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        let scannedBlocks = LivePreviewBlockScanner.blocks(in: newText)
        XCTAssertEqual(textState.blockEntries.map(\.block.kind), scannedBlocks.map(\.kind), file: file, line: line)
        XCTAssertEqual(textState.blockEntries.map(\.range), scannedBlocks.map(\.range), file: file, line: line)
        XCTAssertEqual(textState.blockEntries.map(\.block.markdown), scannedBlocks.map(\.markdown), file: file, line: line)
        XCTAssertEqual(textState.blockEntries.map(\.key), LivePreviewBlockKey.keys(for: scannedBlocks), file: file, line: line)
    }

    func testTypingInAListItemMovesBlocksWithoutFindingThemAgain() {
        let source = "- first item\n- second item\n\n| a |\n| - |\n\nMore"
        let textState = textState(for: source)
        let tableKey = textState.blockEntries.first?.key
        let (newText, typing) = edit(source, replacing: NSRange(location: 7, length: 0), with: "ish")
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        XCTAssertEqual(textState.blockEntries.map(\.range), LivePreviewBlockScanner.blocks(in: newText).map(\.range))
        XCTAssertEqual(textState.blockEntries.first?.key, tableKey)
        assertBlocksMatchAScan(afterTyping: "ish", over: NSRange(location: 7, length: 0), in: source)
        assertBlocksMatchAScan(afterTyping: "x", over: NSRange(location: 2, length: 0), in: "- [ ] task\n\n$$\nx\n$$\n")
    }

    /// A list item that becomes a rule, a table row or a formula finds the blocks again.
    func testListItemsThatCanBecomeBlocksFindTheBlocksAgain() {
        assertBlocksMatchAScan(afterTyping: " -", over: NSRange(location: 9, length: 0), in: "Text\n\n- -\n")
        assertBlocksMatchAScan(afterTyping: " | b", over: NSRange(location: 3, length: 0), in: "- a\n--|--\n")
        assertBlocksMatchAScan(afterTyping: "$$", over: NSRange(location: 6, length: 0), in: "- item\n$$\nx\n$$\n")
    }

    /// Each letter typed in an item with inline math, code or a renamed link scanned the whole note.
    func testTypingInAListItemWithMathCodeOrALinkMovesTheBlocks() {
        for item in ["- Count the stages: $N = 4$", "- `code` first", "* see [[Note|name]]", "  - ~~gone~~ $p$"] {
            let source = "Text\n\n\(item)\n\n| a |\n| - |\n"
            let itemEnd = NSMaxRange((source as NSString).range(of: item))
            let (newText, typing) = edit(source, replacing: NSRange(location: itemEnd, length: 0), with: "s")
            let movedEntries = LivePreviewBlockShifting.entries(textState(for: source).blockEntries, across: typing, sourceBeforeEdit: source as NSString, source: newText)
            XCTAssertNotNil(movedEntries, "Typing in \(item) must not scan the note.")
            assertBlocksMatchAScan(afterTyping: "s", over: NSRange(location: itemEnd, length: 0), in: source)
        }
    }

    /// What opens or joins a block in the middle of a line was drawn only after some other edit scanned the note.
    func testABlockTypedAfterOtherTextIsFoundAtOnce() {
        assertBlocksMatchAScan(afterTyping: "![[A.png]]", over: NSRange(location: 5, length: 0), in: "Text \n\n---\n")
        assertBlocksMatchAScan(afterTyping: "%%", over: NSRange(location: 5, length: 0), in: "Text \n\n---\n\n%%\n")
        // The last character of a marker opens or closes an HTML comment over the lines between.
        assertBlocksMatchAScan(afterTyping: "-", over: NSRange(location: 3, length: 0), in: "<!-\n\n---\n\n-->\n")
        assertBlocksMatchAScan(afterTyping: ">", over: NSRange(location: 23, length: 0), in: "<!--\n\n![[A.png]]\n\nend--\n")
        assertBlocksMatchAScan(afterTyping: "|", over: NSRange(location: 1, length: 0), in: "ab\n--|--\n")
        assertBlocksMatchAScan(afterTyping: ">", over: NSRange(location: 7, length: 0), in: "</table\n\n---\n")
        // The `---` under a line that comes to end in `$$` is a rule, not its underline.
        assertBlocksMatchAScan(afterTyping: "", over: NSRange(location: 13, length: 3), in: "Energy $$E$$ and\n---\n")
    }

    /// The formula or the `---` below was drawn, or left undrawn, until some other edit scanned the note.
    func testAMarkThatChangesWhatTheLinesBelowAreInIsFoundAtOnce() {
        // A backtick takes `$$` into code, or gives it back.
        assertBlocksMatchAScan(afterTyping: "", over: NSRange(location: 5, length: 1), in: "> `$$``\ntext\n$$\n\n---\n")
        assertBlocksMatchAScan(afterTyping: "`", over: NSRange(location: 0, length: 0), in: "`c$$`\ntext\n![[A.png]]\n$$\n")
        // `$$x$$$` is text, which a callout above it takes in.
        assertBlocksMatchAScan(afterTyping: "$", over: NSRange(location: 25, length: 0), in: "> [!note] Title\n> x\n$$x$$\n\n---\n")
        assertBlocksMatchAScan(afterTyping: "a", over: NSRange(location: 0, length: 0), in: "~`~~\n---\n")
        // A formula without an end keeps the comment in it.
        assertBlocksMatchAScan(afterTyping: "x", over: NSRange(location: 15, length: 0), in: "$$\n```\n$$\n$$\ndeep\n%% c %%")
    }

    /// Each letter typed on a line that names `$$` as code scanned the whole note, 160 ms a key in a very long one.
    func testTypingAWordBesideDollarsInCodeMovesBlocksWithoutFindingThemAgain() {
        let source = "Write `$$` around it.\n\n$$\nx\n$$\n"
        let (newText, typing) = edit(source, replacing: NSRange(location: 3, length: 0), with: "a")
        XCTAssertNotNil(LivePreviewBlockShifting.entries(textState(for: source).blockEntries, across: typing, sourceBeforeEdit: source as NSString, source: newText))
        assertBlocksMatchAScan(afterTyping: "a", over: NSRange(location: 3, length: 0), in: source)
        // A letter between two dollars, or after a backslash, changes what they are.
        assertBlocksMatchAScan(afterTyping: "a", over: NSRange(location: 5, length: 0), in: "a `b`$$\ntext\n$$\n\n---\n")
        assertBlocksMatchAScan(afterTyping: "a", over: NSRange(location: 6, length: 0), in: "a `b`$$\ntext\n$$\n\n---\n")
    }

    /// Thousands of made-up edits of made-up notes: whenever the blocks are moved, they are where a scan finds them.
    func testMovedBlocksAreAlwaysThoseAScanFinds() {
        let lines = ["", "", "Text here", "Energy is $$", "Energy $$E$$ and", "$$", "x = 1", "- item", "- $N = 4$ stages", "- `code` first", "  - nested $p$",
                     "- see [[Note|name]]", "1. one", "- [ ] task", "| a | b |", "| --- | --- |", "--|--", "a | b", "---", "```", "    ```", "> [!tip] Title",
                     "> body", "> with $C_L$", "> - `code` item", "> quote", "![[Picture.png]]", "text ![[A.png]] ![[B.png]]", "%% hidden %%", "%%", "# Heading", "**Bold.** text", "~~~",
                     "<table>", "</table>", "    indented", "===", "<!--", "text -->", "a <!-- b --> c", "> <!-- quoted", "> --> on"]
        let insertions = ["a", " ", "$", "$$", "`", "```", "|", "-", "- ", "# ", ">", "> ", "%", "%%", "![[A.png]]", "]]", "1", ".", "~", "=", "<", "\t", "word", "the ", "<!--", "-->", "<!-- x -->"]
        var generator = SeededRandomNumberGenerator(seed: 7)
        var movedCount = 0
        for _ in 0..<6_000 {
            let source = (0..<Int.random(in: 2...8, using: &generator)).map { _ in lines[Int.random(in: 0..<lines.count, using: &generator)] }.joined(separator: "\n")
            let length = (source as NSString).length
            let location = Int.random(in: 0...length, using: &generator)
            let deletes = Int.random(in: 0..<4, using: &generator) == 0
            let range = NSRange(location: location, length: deletes ? min(Int.random(in: 1...3, using: &generator), length - location) : 0)
            let (newText, typing) = edit(source, replacing: range, with: deletes ? "" : insertions[Int.random(in: 0..<insertions.count, using: &generator)])
            let entriesBeforeEdit = textState(for: source).blockEntries
            guard let entries = LivePreviewBlockShifting.entries(entriesBeforeEdit, across: typing, sourceBeforeEdit: source as NSString, source: newText)
                    ?? LivePreviewBlockShifting.entriesFindingEditedCalloutAgain(entriesBeforeEdit, across: typing, sourceBeforeEdit: source as NSString,
                                                                                 source: newText, isRendered: { _ in true }) else { continue }
            movedCount += 1
            let scannedBlocks = LivePreviewBlockScanner.blocks(in: newText)
            XCTAssertEqual(entries.map(\.range), scannedBlocks.map(\.range), "\(source.debugDescription) edited at \(range) to \(newText.debugDescription)")
            XCTAssertEqual(entries.map(\.block.kind), scannedBlocks.map(\.kind), "\(source.debugDescription) edited at \(range)")
        }
        XCTAssertGreaterThan(movedCount, 1_000)
    }

    func testTypingInACalloutFindsOnlyTheCalloutAgain() {
        let source = "> [!tip] Rule\n> A fanout of four\n\n| a |\n| - |\n\n> [!note] Other\n> body\n"
        let textState = textState(for: source)
        let tableKey = textState.blockEntries[1].key
        let otherCalloutKey = textState.blockEntries[2].key
        let typingLocation = (source as NSString).range(of: "four").location + 4
        let (newText, typing) = edit(source, replacing: NSRange(location: typingLocation, length: 0), with: " gives")
        textState.recordCharacterEdit(typing, revealedRange: nil)
        textState.update(source: newText, findsBlocks: true, isRendered: { _ in true })
        XCTAssertEqual(textState.blockEntries.first?.block.markdown, "> [!tip] Rule\n> A fanout of four gives")
        XCTAssertEqual(textState.blockEntries[1].key, tableKey, "A block the edit did not change keeps its key")
        XCTAssertEqual(textState.blockEntries[2].key, otherCalloutKey)
        assertBlocksMatchAScan(afterTyping: " gives", over: NSRange(location: typingLocation, length: 0), in: source)
        // Deleting in a body line, and typing into a callout of the same source as another.
        assertBlocksMatchAScan(afterTyping: "", over: NSRange(location: typingLocation - 4, length: 4), in: source)
        assertBlocksMatchAScan(afterTyping: "y", over: NSRange(location: 14, length: 0), in: "> [!tip] A\n> x\n\n> [!tip] A\n> xy\n")
    }

    func testTypingInACalloutLineWithInlineMathOrCodeFindsOnlyTheCalloutAgain() {
        let source = "> [!tip] Rule\n> with $C_L$ and `code`\n\n| a |\n| - |\n"
        let location = (source as NSString).range(of: "and").location
        let (newText, typing) = edit(source, replacing: NSRange(location: location, length: 0), with: "s")
        XCTAssertNotNil(LivePreviewBlockShifting.entriesFindingEditedCalloutAgain(
            textState(for: source).blockEntries, across: typing, sourceBeforeEdit: source as NSString, source: newText, isRendered: { _ in true }))
        assertBlocksMatchAScan(afterTyping: "s", over: NSRange(location: location, length: 0), in: source)
    }

    /// Edits that change which lines are the callout, or that could open code or math,
    /// scan the note again.
    func testCalloutEditsThatCanChangeBlocksFindTheBlocksAgain() {
        let source = "> [!note] Title\n> body line\n> second\nafter\n"
        // The `>` of a body line removed: the callout ends above it.
        assertBlocksMatchAScan(afterTyping: "", over: NSRange(location: 16, length: 1), in: source)
        // The header no longer names a type.
        assertBlocksMatchAScan(afterTyping: "", over: NSRange(location: 3, length: 1), in: source)
        // A fence or a formula typed in a body line.
        assertBlocksMatchAScan(afterTyping: "```", over: NSRange(location: 18, length: 0), in: source)
        assertBlocksMatchAScan(afterTyping: "$$", over: NSRange(location: 18, length: 0), in: source)
        // A line break typed in the callout.
        assertBlocksMatchAScan(afterTyping: "\n", over: NSRange(location: 20, length: 0), in: source)
        // Code left open above it in the same quote, which makes its comment text: in the callout's lines alone it is one.
        let belowOpenCode = "> ```\n> [!tip] Title\n> %% hidden %%\n> body"
        assertBlocksMatchAScan(afterTyping: "y", over: NSRange(location: (belowOpenCode as NSString).length, length: 0), in: belowOpenCode)
    }

    // MARK: Taps (F185, F172)

    func testQuotedTaskCheckboxCanBeTapped() {
        let source = "> - [ ] quoted task\n" as NSString
        XCTAssertEqual(LivePreviewTapTargets.taskCheckboxRange(at: 5, in: source), NSRange(location: 4, length: 3))
    }

    /// The characters before the box (list marks, indentation) are not the box: the phone reaches the box from them only
    /// inside its area, measured where the box is drawn (`PhoneTapTargets.isOnCheckbox`).
    func testOnlyTheBoxsOwnCharactersAreTheCheckboxAndItsLineFindsIt() {
        let source = "- [ ] task\n> - [x] quoted\nText - [ ] later\n" as NSString
        XCTAssertNil(LivePreviewTapTargets.taskCheckboxRange(at: 0, in: source))
        XCTAssertEqual(LivePreviewTapTargets.taskCheckboxRange(at: 3, in: source), NSRange(location: 2, length: 3))
        XCTAssertNil(LivePreviewTapTargets.taskCheckboxRange(at: 11, in: source))
        XCTAssertEqual(LivePreviewTapTargets.taskMarker(onLineOf: 0, in: source), NSRange(location: 2, length: 3))
        XCTAssertEqual(LivePreviewTapTargets.taskMarker(onLineOf: 11, in: source), NSRange(location: 15, length: 3))
    }

    func testTaskAndLinkInsideCodeAreText() {
        let source = "```\n- [ ] example [[Note]]\n```\nInline `[[Other]]` code\n" as NSString
        XCTAssertNil(LivePreviewTapTargets.taskCheckboxRange(at: 7, in: source))
        XCTAssertTrue(LivePreviewTapTargets.isInsideCode(20, in: source))
        XCTAssertTrue(LivePreviewTapTargets.isInsideCode(42, in: source))
        XCTAssertFalse(LivePreviewTapTargets.isInsideCode(2, in: "a [[Note]]" as NSString))
        XCTAssertFalse(LivePreviewTapTargets.isInsideCode(13, in: "[[#The law $x$]]" as NSString), "A formula in a heading's link is the link's.")
        XCTAssertFalse(LivePreviewTapTargets.isInsideCode(10, in: "[the `sort()` call](Plan.md)" as NSString), "Code in a link's text is the link's.")
    }

    // MARK: Drops onto a selection (F667)

    /// Two images dropped onto a selected word: the first replaces the word and the
    /// second goes after the first, instead of replacing part of its embed.
    func testSecondDroppedItemGoesAfterTheFirst() {
        var history = CharacterEditHistory()
        let selection = NSRange(location: 6, length: 5)
        let request = (range: selection, revision: history.revision)
        let firstEmbed = "![[Pasted image 1.png]]" as NSString
        history.record(CharacterEdit(editedRange: NSRange(location: 6, length: firstEmbed.length), changeInLength: firstEmbed.length - 5))
        XCTAssertEqual(history.insertionTarget(request.range, requestedAt: request.revision), NSRange(location: 6 + firstEmbed.length, length: 0))
    }

    /// Two files dropped at one point, with no selection: the second goes after the first,
    /// not before it, even though typing at that point would stay after both.
    func testItemsDroppedAtAPointKeepTheirOrder() throws {
        var history = CharacterEditHistory()
        var pendingRequests = PendingInsertionRequests()
        let dropRequest = InsertionRequest(range: NSRange(location: 6, length: 0), revision: history.revision)
        pendingRequests.remember(dropRequest)
        pendingRequests.remember(dropRequest)

        let firstRequest = try XCTUnwrap(pendingRequests.take(preparedFor: dropRequest.range))
        XCTAssertEqual(firstRequest.currentTarget(in: history), dropRequest.range)
        let firstEmbed = "![[First.png]]\n" as NSString
        history.record(CharacterEdit(editedRange: NSRange(location: 6, length: firstEmbed.length), changeInLength: firstEmbed.length))
        pendingRequests.placeRemainingItems(of: firstRequest, after: 6 + firstEmbed.length, at: history.revision)

        // Typing before both moves the second item with the text.
        history.record(CharacterEdit(editedRange: NSRange(location: 0, length: 2), changeInLength: 2))
        let secondRequest = try XCTUnwrap(pendingRequests.take(preparedFor: dropRequest.range))
        XCTAssertEqual(secondRequest.currentTarget(in: history), NSRange(location: 8 + firstEmbed.length, length: 0))
        XCTAssertNil(pendingRequests.take(preparedFor: dropRequest.range))
    }

    /// An insertion that answers no paste or drop, such as a command, is made as prepared,
    /// and the oldest requests go once too many wait.
    func testPendingInsertionRequestsMatchOnlyTheirOwnRangeAndStayBounded() {
        var pendingRequests = PendingInsertionRequests()
        pendingRequests.remember(InsertionRequest(range: NSRange(location: 3, length: 0), revision: 0))
        XCTAssertNil(pendingRequests.take(preparedFor: NSRange(location: 4, length: 0)))
        for requestNumber in 0..<(PendingInsertionRequests.maximumCount + 5) {
            pendingRequests.remember(InsertionRequest(range: NSRange(location: 100 + requestNumber, length: 0), revision: 0))
        }
        XCTAssertEqual(pendingRequests.count, PendingInsertionRequests.maximumCount)
        XCTAssertNil(pendingRequests.take(preparedFor: NSRange(location: 3, length: 0)))
    }

    func testDropTargetMovesPastTypingBeforeIt() {
        var history = CharacterEditHistory()
        let requestRevision = history.revision
        history.record(CharacterEdit(editedRange: NSRange(location: 2, length: 3), changeInLength: 3))
        XCTAssertEqual(history.insertionTarget(NSRange(location: 10, length: 0), requestedAt: requestRevision), NSRange(location: 13, length: 0))
        // Typing inside a range a completion was going to replace cancels the replacement.
        XCTAssertNil(history.replacedRange(NSRange(location: 1, length: 4), computedAt: requestRevision))
        XCTAssertEqual(history.replacedRange(NSRange(location: 5, length: 2), computedAt: requestRevision), NSRange(location: 8, length: 2))
    }

    // MARK: Replacing the text in place (F171)

    /// HUNT-063: measured from the text before the composition began, all of what it typed is
    /// carried over a change from elsewhere that never had its first characters.
    func testACompositionIsCarriedOverFromTheTextBeforeIt() {
        XCTAssertEqual(TextDifference.carryingEdit(from: "start\nend\n", to: "startかき\nend\n", onto: "start\nend from another device\n"),
                       "startかき\nend from another device\n")
    }

    /// A writer that worked from the session's text kept the composition published so far: the
    /// final text takes its place, and nothing of it stays beside the final text.
    func testTheFinalTextReplacesThePublishedCompositionTheOtherTextHolds() {
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcかん", to: "abc感じ", onto: "abcかん…X"), "abc感じ…X")
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcかん", to: "abc感じ", onto: "Yabcかん"), "Yabc感じ", "Text added before it.")
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcかん", to: "abc感じ", onto: "abcYかん"), "abcY感じ", "Text added right before it.")
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcかん", to: "abc", onto: "abcかん…X"), "abc…X", "A cancelled composition leaves nothing.")
    }

    /// The other device saved the note with the characters and added to it: they are not typed twice.
    func testACompositionTheOtherTextAlreadyHoldsIsNotDoubled() {
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcか", to: "abcか", onto: "abcかX"), "abcかX")
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcか", to: "abcかん", onto: "abcかX"), "abcかんX")
    }

    /// The other text never had the composition (HUNT-063): all of it is carried, from before it.
    func testACompositionTheOtherTextNeverHadIsCarriedWhole() {
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcか", to: "abcかん", onto: "abcX"), "abcかんX")
        XCTAssertEqual(TextDifference.carryingEdit(from: "abc", published: "abcか", to: "abcかん", onto: "ab"), "abかん")
    }

    /// A plugin's write and typing it did not have: both stay when they are apart, typing the writer had is not
    /// doubled, and one place changed in both is no merge.
    func testTypingIsMergedWithAWriteMadeFromTheSameText() {
        XCTAssertEqual(TextDifference.merging(edit: "Note typed\n", with: "---\na: 1\n---\nNote\n", bothMadeFrom: "Note\n"), "---\na: 1\n---\nNote typed\n")
        XCTAssertEqual(TextDifference.merging(edit: "Note typed\n", with: "---\na: 1\n---\nNote typed\n", bothMadeFrom: "Note\n"),
                       "---\na: 1\n---\nNote typed\n")
        XCTAssertEqual(TextDifference.merging(edit: "Note typed\n", with: "Note typed\n", bothMadeFrom: "Note\n"), "Note typed\n")
        XCTAssertEqual(TextDifference.merging(edit: "Note\n", with: "Other\n", bothMadeFrom: "Note\n"), "Other\n")
        XCTAssertNil(TextDifference.merging(edit: "Note typed \n", with: "Note typed\n", bothMadeFrom: "Note\n"))
        XCTAssertNil(TextDifference.merging(edit: "Nothing\n", with: "Notary\n", bothMadeFrom: "Note\n"))
    }

    /// Typing that repeats what stands beside it (a double letter, a second empty line, another empty task) looked as
    /// if the other text held it already, and was dropped.
    func testTypingThatRepeatsTheTextBesideItIsMergedToo() {
        XCTAssertEqual(TextDifference.merging(edit: "saved: 1\nhell", with: "saved: 2\nhel", bothMadeFrom: "saved: 1\nhel"), "saved: 2\nhell")
        XCTAssertEqual(TextDifference.merging(edit: "saved: 1\ntext\n\n", with: "saved: 2\ntext\n", bothMadeFrom: "saved: 1\ntext\n"), "saved: 2\ntext\n\n")
        XCTAssertEqual(TextDifference.merging(edit: "a\n- [ ] \n- [ ] ", with: "b\n- [ ] \n", bothMadeFrom: "a\n- [ ] \n"), "b\n- [ ] \n- [ ] ")
        XCTAssertEqual(TextDifference.merging(edit: "saved: 1\nhell", with: "saved: 2\nhell", bothMadeFrom: "saved: 1\nhel"), "saved: 2\nhell",
                       "Typing the writer had stays once.")
    }

    func testTextDifferenceReplacesOnlyTheChangedFrontmatter() throws {
        let oldText = "---\ntags: a\n---\nBody typed here\n" as NSString
        let newText = "---\ntags: a, b\n---\nBody typed here\n" as NSString
        let (replacedRange, replacementRange) = try XCTUnwrap(TextDifference.changedRanges(from: oldText, to: newText))
        XCTAssertEqual(oldText.replacingCharacters(in: replacedRange, with: newText.substring(with: replacementRange)), newText as String)
        XCTAssertLessThanOrEqual(replacedRange.length, 1)
        XCTAssertLessThanOrEqual(NSMaxRange(replacedRange), 12)
        XCTAssertNil(TextDifference.changedRanges(from: oldText, to: oldText))
    }

    func testTextDifferenceNeverSplitsAComposedCharacter() throws {
        let oldText = "a👍🏽b" as NSString
        let newText = "a👍🏿b" as NSString
        let (replacedRange, replacementRange) = try XCTUnwrap(TextDifference.changedRanges(from: oldText, to: newText))
        XCTAssertEqual(oldText.substring(with: replacedRange), "👍🏽")
        XCTAssertEqual(newText.substring(with: replacementRange), "👍🏿")
    }

    func testCursorAfterAFrontmatterChangeStaysOnTheSameCharacter() {
        let edit = CharacterEdit(editedRange: NSRange(location: 10, length: 4), changeInLength: 3)
        XCTAssertEqual(TextRangeMapping.insertionTarget(NSRange(location: 25, length: 0), through: edit), NSRange(location: 28, length: 0))
    }
    /// A whole line reported as edited for one typed character narrows to that character, so
    /// blocks and folds move instead of being found again in the whole note.
    func testAnEditReportedAsAWholeLineNarrowsToTheTypedCharacter() {
        let before = "Intro\nPlain text\nEnd" as NSString
        let after = "Intro\nPlain textx\nEnd" as NSString
        let reported = CharacterEdit(editedRange: NSRange(location: 6, length: 12), changeInLength: 1)
        let narrowed = reported.narrowed(before: before, after: after)
        XCTAssertEqual(narrowed.editedRange, NSRange(location: 16, length: 1))
        XCTAssertEqual(narrowed.replacedRange, NSRange(location: 16, length: 0))
        let replacement = CharacterEdit(editedRange: NSRange(location: 6, length: 5), changeInLength: 0)
        XCTAssertEqual(replacement.narrowed(before: before, after: "Intro\nPlein text\nEnd").editedRange, NSRange(location: 8, length: 1))
    }
}
