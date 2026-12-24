#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A Live Preview table's cells are edited in place, in its view: each edit the view makes
/// changes only that cell's characters in the note, through the text view so it can be undone,
/// and the view that made it stays (a new one would lose the cell being typed in), though the
/// edit gives the table a new key.
@MainActor
final class UiEditorMacTableEditingTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    private static let tableNote = "Intro line\n\n| Year | Rate |\n| --- | --- |\n| 2024 | 2.0 |\n| 2025 | 1.8 |\n\nAfter the table\n"
    private static var tableLocation: Int { (tableNote as NSString).range(of: "| Year").location }

    private func makeEditor(text: String) async throws -> (NativeMarkdownEditor.Coordinator, MarkdownMacTextView) {
        let vault = try TemporaryVault.make(prefix: "Vault", for: self).root
        try Data(text.utf8).write(to: vault.appendingPathComponent("Note.md"))
        let store = VaultStore(root: vault)
        let notePath = try VaultPath("Note.md")
        let session = try MarkdownSession(path: notePath, snapshot: try await store.read(notePath), store: store, didSave: { _ in })
        var configuration = EditorConfiguration()
        configuration.mode = .livePreview
        let coordinator = NativeMarkdownEditor.Coordinator(session: session, configuration: configuration)
        coordinator.environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                         resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        let scrollView = MarkdownMacTextView.makeScrollableTextView()
        let textView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.textContainerInset = CGSize(width: 32, height: 32)
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.delegate = coordinator
        coordinator.connect(textView)
        coordinator.restyleEverything(in: textView)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = scrollView
        window.makeFirstResponder(textView)
        scrollView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        textView.frame.size.width = 700
        scrollView.layoutSubtreeIfNeeded()
        return (coordinator, textView)
    }

    private func blockViews(in textView: NSTextView) -> [NSView] {
        textView.subviews.filter { subview in subview is NSHostingView<AnyView> }
    }

    private func isConcealed(_ location: Int, in textView: NSTextView) -> Bool {
        ((textView.textStorage?.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.maximumLineHeight ?? 0) == 0.01
    }

    /// `waitUntil`, with the windows laid out and drawn before each check, as AppKit does
    /// between run-loop turns, so that the block views the editor adds have their frames.
    private func awaitConditionAfterLayout(timeoutSeconds: TimeInterval = 5, _ condition: () -> Bool) async throws {
        try await waitUntil(timeoutSeconds: timeoutSeconds) {
            windows.forEach { window in window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded() }
            return condition()
        }
    }

    func testEditsFromTheTablesViewChangeOnlyTheirCellsKeepTheViewAndUndo() async throws {
        let (coordinator, textView) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let tableView = try XCTUnwrap(blockViews(in: textView).first)
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        let editor = ObjectIdentifier(self)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: Self.tableLocation, owner: editor)

        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "2.1", in: source)
        }, in: textView)
        let afterFirstEdit = Self.tableNote.replacingOccurrences(of: "| 2024 | 2.0 |", with: "| 2024 | 2.1 |")
        XCTAssertEqual(textView.string, afterFirstEdit)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 && self.isConcealed(Self.tableLocation, in: textView) }
        XCTAssertTrue(blockViews(in: textView).first === tableView, "The view that made the edit stays")

        // Made with the key the view had before: the table is found at its place.
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 2, column: 0, with: "2026 | est.", in: source)
        }, in: textView)
        let afterSecondEdit = afterFirstEdit.replacingOccurrences(of: "| 2025 | 1.8 |", with: "| 2026 \\| est. | 1.8 |")
        XCTAssertEqual(textView.string, afterSecondEdit, "A pipe typed in a cell is escaped")
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 && self.isConcealed(Self.tableLocation, in: textView) }
        XCTAssertTrue(blockViews(in: textView).first === tableView)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0), "The note's cursor stays where it was")

        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.insertingRow(atBodyIndex: 2, in: source)
        }, in: textView)
        XCTAssertEqual(textView.string, afterSecondEdit.replacingOccurrences(of: "| 1.8 |\n", with: "| 1.8 |\n|  |  |\n"))

        let undoManager = try XCTUnwrap(textView.undoManager)
        while undoManager.canUndo, textView.string != Self.tableNote { undoManager.undo() }
        XCTAssertEqual(textView.string, Self.tableNote, "Each edit can be undone")
    }

    func testAnEditThatChangesNothingLeavesTheNoteAlone() async throws {
        let (coordinator, textView) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: ObjectIdentifier(self), using: { _ in nil }, in: textView)
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: ObjectIdentifier(self), using: { source in
            MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "Year", in: source)
        }, in: textView)
        XCTAssertEqual(textView.string, Self.tableNote)
        XCTAssertFalse(textView.undoManager?.canUndo ?? false)
    }

    /// Two identical tables: after an edit of the first, the second takes the key the first
    /// had. Edits from the first table's editor still reach the first table.
    func testAnEditedTableIsFoundAtItsPlaceNotByAKeyAnIdenticalTableTookOver() async throws {
        let table = "| A | B |\n| --- | --- |\n| 1 | 2 |\n"
        let note = "Intro\n\n" + table + "\nBetween\n\n" + table + "\nEnd\n"
        let (coordinator, textView) = try await makeEditor(text: note)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 2 }
        let firstKey = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: note as NSString)).first)
        let firstLocation = (note as NSString).range(of: "| A").location
        let editor = ObjectIdentifier(self)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: firstKey, at: firstLocation, owner: editor)
        coordinator.replaceSource(ofBlockWithKey: firstKey, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "one", in: source)
        }, in: textView)
        // At once, as Return past the last row does: the stale key now names the second table.
        coordinator.replaceSource(ofBlockWithKey: firstKey, editedBy: editor, using: { source in
            MarkdownTableEditing.insertingRow(atBodyIndex: 1, in: source)
        }, in: textView)
        let editedTable = "| A | B |\n| --- | --- |\n| one | 2 |\n|  |  |\n"
        XCTAssertEqual(textView.string, "Intro\n\n" + editedTable + "\nBetween\n\n" + table + "\nEnd\n")
    }

    /// Another side, window or device puts a second table right above the one being edited, which begins with the same
    /// characters: the edits went into the new table.
    func testATableBeingEditedIsFoundAfterAnotherWasPutAboveIt() async throws {
        let (coordinator, textView) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        let editor = ObjectIdentifier(self)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: Self.tableLocation, owner: editor)
        let newTable = "| x | y |\n| --- | --- |\n| 7 | 8 |\n\n"
        let noteWithBoth = (Self.tableNote as NSString).replacingCharacters(in: NSRange(location: Self.tableLocation, length: 0), with: newTable)
        coordinator.replaceText(with: noteWithBoth, in: textView)
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 0, column: 0, with: "Year", in: source)
        }, in: textView)
        let tables = LivePreviewBlockScanner.blocks(in: textView.string as NSString).filter { block in block.kind == .table }
        XCTAssertEqual(tables.map { block in block.sourceLines.contains("Year") }, [false, true], textView.string)
    }

    /// The table being edited is taken out on another side and the next one stands in its place, or a copy of it is put in
    /// below: what was typed went into that other table.
    func testATableTakenOutOrCopiedBelowLeavesTheOtherTableAlone() async throws {
        let table = "| Plan | b |\n| --- | --- |\n| 1 | 2 |\n", other = "| Plan | b |\n| --- | --- |\n| 3 | 4 |\n"
        let note = "Above\n\n" + table + "\n" + other + "\nBelow\n"
        let withoutIt = "Above\n\n" + other + "\nBelow\n", withACopy = "Above\n\n" + table + "\n" + table + "\n" + other + "\nBelow\n"
        let typedAboveTheCopy = "Above\n\n" + table.replacingOccurrences(of: "| 1 |", with: "| typed |") + "\n" + table + "\n" + other + "\nBelow\n"
        for (changed, expected) in [(withoutIt, withoutIt), (withACopy, typedAboveTheCopy)] {
            let (coordinator, textView) = try await makeEditor(text: note)
            defer { withExtendedLifetime(coordinator) {} }
            try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 2 }
            let blocks = LivePreviewBlockScanner.blocks(in: note as NSString)
            let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: blocks).first), location = try XCTUnwrap(blocks.first).range.location
            let editor = ObjectIdentifier(self)
            coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: location, owner: editor)
            coordinator.replaceText(with: changed, in: textView)
            coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
                MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "typed", in: source)
            }, in: textView)
            XCTAssertEqual(textView.string, expected)
        }
    }

    /// A word is replaced all over the note on another side, above the table being edited, in it and below it: the table's
    /// place was lost, its cell closed and what had just been typed in it with it.
    func testATableBeingEditedIsKeptWhenAWordIsReplacedAllOverTheNote() async throws {
        let table = "| Plan | b |\n| --- | --- |\n| 1 | plan |\n", other = "| Other | plan |\n| --- | --- |\n| 3 | 4 |\n"
        let note = "The plan\n\n" + other + "\nBetween\n\n" + table + "\nEnd of the plan\n"
        let (coordinator, textView) = try await makeEditor(text: note)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 2 }
        let blocks = LivePreviewBlockScanner.blocks(in: note as NSString)
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: blocks).last), location = try XCTUnwrap(blocks.last).range.location
        let editor = ObjectIdentifier(self)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: location, owner: editor)
        let replaced = note.replacingOccurrences(of: "plan", with: "schedule", options: .caseInsensitive)
        coordinator.replaceText(with: replaced, in: textView)
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 1, column: 0, with: "typed", in: source)
        }, in: textView)
        XCTAssertEqual(textView.string, replaced.replacingOccurrences(of: "| 1 |", with: "| typed |"))
    }

    /// A cell of the first of two equal tables is changed and changed back while its view is open. The second table's view
    /// stayed in the note under the key the first took back, over the text, beside the view the second was given (HUNT-936).
    func testATableEditedBackToTheSameAsTheNextLeavesOneViewForEach() async throws {
        let table = "| A | B |\n| --- | --- |\n| 1 | 2 |\n"
        let note = "Intro\n\n" + table + "\nBetween\n\n" + table + "\nEnd\n"
        let (coordinator, textView) = try await makeEditor(text: note)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 2 }
        let viewsFromTheTop = blockViews(in: textView).sorted { first, second in first.frame.minY < second.frame.minY }
        let editedView = try XCTUnwrap(viewsFromTheTop.first)
        var secondTableView = try XCTUnwrap(viewsFromTheTop.last)
        let firstKey = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: note as NSString)).first)
        let firstLocation = (note as NSString).range(of: "| A").location
        let editor = ObjectIdentifier(self)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: firstKey, at: firstLocation, owner: editor)
        let editedNote = (note as NSString).replacingCharacters(in: (note as NSString).range(of: "| 1 |"), with: "| one |")
        for (value, expectedNote) in [("one", editedNote), ("1", note)] {
            coordinator.replaceSource(ofBlockWithKey: firstKey, editedBy: editor, using: { source in
                MarkdownTableEditing.replacingCell(row: 1, column: 0, with: value, in: source)
            }, in: textView)
            XCTAssertEqual(textView.string, expectedNote)
            // The edited table keeps its view; the second one, whose key each edit changes, gets a new one in place of its earlier view.
            try await awaitConditionAfterLayout {
                let views = self.blockViews(in: textView)
                return views.count == 2 && views.contains { view in view === editedView } && !views.contains { view in view === secondTableView }
            }
            secondTableView = try XCTUnwrap(blockViews(in: textView).first { view in view !== editedView })
        }
    }

    /// Text added above a table while its cell is edited moves the table; the editor's next
    /// edits still reach it.
    func testAnEditedTableIsFollowedWhenTextAboveItMovesIt() async throws {
        let (coordinator, textView) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        let editor = ObjectIdentifier(self)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: Self.tableLocation, owner: editor)
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 1, column: 1, with: "2.1", in: source)
        }, in: textView)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText("New first line\n", replacementRange: NSRange(location: 0, length: 0))
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        try await awaitConditionAfterLayout { self.isConcealed(Self.tableLocation + 15, in: textView) }
        coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: { source in
            MarkdownTableEditing.replacingCell(row: 2, column: 1, with: "1.9", in: source)
        }, in: textView)
        let expected = "New first line\n" + Self.tableNote.replacingOccurrences(of: "| 2024 | 2.0 |", with: "| 2024 | 2.1 |")
            .replacingOccurrences(of: "| 2025 | 1.8 |", with: "| 2025 | 1.9 |")
        XCTAssertEqual(textView.string, expected)
    }

    /// The view stayed over the text after its table was gone, and what was typed in it was lost.
    func testAnEditedTablesViewLeavesWithItsTableAndTheNoteTakesTheKeyboard() async throws {
        let (coordinator, textView) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let tableView = try XCTUnwrap(blockViews(in: textView).first)
        let field = NSTextField(string: "a cell")
        tableView.addSubview(field)
        let window = try XCTUnwrap(textView.window)
        XCTAssertTrue(window.makeFirstResponder(field))
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: Self.tableLocation, owner: ObjectIdentifier(self))
        let tableRange = NSRange(location: Self.tableLocation, length: (Self.tableNote as NSString).range(of: "After").location - Self.tableLocation)
        textView.insertText("", replacementRange: tableRange)
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        try await awaitConditionAfterLayout { self.blockViews(in: textView).isEmpty }
        XCTAssertTrue(window.firstResponder === textView, "The next key goes into the note")
        XCTAssertNil(coordinator.styling.renderedBlocks.blockEditedInItsView)
    }

    private static let tableBetweenParagraphs = (1...12).map { number in "Paragraph \(number) before the table." }.joined(separator: "\n\n")
        + "\n\n| Year | Rate |\n| --- | --- |\n" + (1...8).map { row in "| \(2010 + row) | \(row).0 |\n" }.joined() + "\n"
        + (1...60).map { number in "Paragraph \(number) after the table." }.joined(separator: "\n\n")

    /// Scrolled past before its view had settled, a table took its real height as it came back from above, and every line
    /// under it jumped by the difference while the note was being scrolled (#269).
    func testATableHalfAboveTheScreenTakesItsHeightWithoutMovingTheTextUnderIt() async throws {
        let (coordinator, textView) = try await makeEditor(text: Self.tableBetweenParagraphs)
        defer { withExtendedLifetime(coordinator) {} }
        let source = textView.string as NSString
        let layoutManager = try XCTUnwrap(textView.textLayoutManager), clipView = try XCTUnwrap(textView.enclosingScrollView?.contentView)
        let entry = try XCTUnwrap(coordinator.styling.textState.blockEntries.first)
        func distanceBelowTop(of location: Int) throws -> CGFloat {
            let line = try XCTUnwrap(layoutManager.location(layoutManager.documentRange.location, offsetBy: location))
            return try XCTUnwrap(layoutManager.textLayoutFragment(for: line)).layoutFragmentFrame.minY + textView.textContainerOrigin.y - clipView.bounds.minY
        }
        func reservedHeight() -> CGFloat {
            var height: CGFloat = 0
            textView.textStorage?.enumerateAttribute(.paragraphStyle, in: entry.range) { style, _, _ in
                height = max(height, (style as? NSParagraphStyle)?.paragraphSpacing ?? 0)
            }
            return height
        }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 && reservedHeight() > 150 }
        let lineBelow = source.range(of: "Paragraph 1 after the table.").location
        // Scrolled again until it is there: the text view has its whole height only a few layout passes after it opened.
        try await awaitConditionAfterLayout {
            guard let distance = try? distanceBelowTop(of: lineBelow) else { return false }
            if abs(distance - 120) >= 30 { textView.scroll(CGPoint(x: 0, y: clipView.bounds.minY + distance - 120)) }
            return abs(distance - 120) < 30
        }
        let heightBefore = reservedHeight(), placeBefore = try distanceBelowTop(of: lineBelow)

        for change in [72.0, -40.0] {
            let height = heightBefore + change
            coordinator.styling.renderedBlocks.markViewSettled(forBlockWithKey: entry.key)
            coordinator.styling.reserveMeasuredHeight(height, forBlockWithKey: entry.key, isFrontmatter: false, in: textView)
            XCTAssertEqual(reservedHeight(), height, accuracy: 1)
            layoutManager.textViewportLayoutController.layoutViewport()
            XCTAssertEqual(try distanceBelowTop(of: lineBelow), placeBefore, accuracy: 1, "The table's height changed by \(change) points.")
        }
    }

    /// One table's editor ending, as a tap moves editing to another table, leaves the other
    /// table's view kept.
    func testOnlyTheEditorThatBeganLetsTheViewGo() async throws {
        let blocks = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 8)
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        let firstEditorObject = NSObject()
        let firstEditor = ObjectIdentifier(firstEditorObject)
        let secondEditorObject = NSObject()
        let secondEditor = ObjectIdentifier(secondEditorObject)
        blocks.beginEditingInView(blockWithKey: key, at: Self.tableLocation, owner: secondEditor)
        blocks.endEditingInView(owner: firstEditor)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(blocks.locationEditedInItsView(by: secondEditor), Self.tableLocation)
        blocks.endEditingInView(owner: secondEditor)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertNil(blocks.locationEditedInItsView(by: secondEditor))
        withExtendedLifetime((firstEditorObject, secondEditorObject)) {}
    }
}
#endif
