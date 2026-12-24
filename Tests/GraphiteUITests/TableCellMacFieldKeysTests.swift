/**
 * File: TableCellMacFieldKeysTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The keys of a Live Preview table's cell on the Mac, sent to the cell's real text field and its field editor as AppKit
 *              sends them: Tab, Shift-Tab, Return, Escape, the arrows inside a cell and at its edges, Shift-arrows, Backspace on
 *              selected cells, ⌘Z and ⇧⌘Z, ⌘C, ⌘X and ⌘V.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 23/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class TableCellMacFieldKeysTests: XCTestCase {
    private var window: NSWindow?
    private var note = ""
    private var undos: [Bool] = []
    private var caretSides: [RenderedBlockSide] = []
    private let editor = LivePreviewTableEditor()
    private var host: NSHostingView<AnyView>?
    /// The note's text around the cell's field, for a test of what the note's text view does with a key.
    private var noteScrollView: NSScrollView?

    private static let note = "Intro\n\n| Name | Value |\n| ---- | :---: |\n| alpha | 1 |\n| beta | 2 |\n\nAfter\n"

    override func setUp() async throws {
        try await super.setUp()
        note = Self.note
        editor.pasteboard = TablePasteboard(name: "TableCellMacFieldKeysTests-\(UUID().uuidString)")
        viewUpdates()
    }

    override func tearDown() async throws {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        noteScrollView = nil
        try await super.tearDown()
    }

    private var tableBlock: LivePreviewBlock? {
        LivePreviewBlockScanner.blocks(in: note as NSString).first { block in block.kind == .table }
    }

    /// What the note's editor gives the table's editor at each update, as `LivePreviewTableKeysAndSelectionTests` does.
    private func viewUpdates() {
        guard let block = tableBlock else { return }
        editor.update(source: block.sourceLines, textSize: 16, sourceEditing: RenderedBlockSourceEditing(replaceSource: { [unowned self] _, transform in
            guard let block = self.tableBlock else { return }
            let source = self.note as NSString
            guard let replacement = transform(source.substring(with: block.range)) else { return }
            self.note = source.replacingCharacters(in: block.range, with: replacement)
            self.viewUpdates()
        }, setIsEditingInView: { _, _ in }, placeCaretBesideBlock: { [unowned self] _, side in self.caretSides.append(side) },
           undoInNote: { [unowned self] isRedo in self.undos.append(isRedo) }))
    }

    /// The cell's field as the editing layer makes it, in a window of its own, with the keyboard.
    private func fieldEditor(editing cell: TableCellPosition) async throws -> (TableCellMacTextField, NSTextView) {
        editor.beginEditing(cell)
        if host == nil {
            let editor = editor
            let view = CellField(editor: editor).frame(width: 240)
            let host = NSHostingView(rootView: AnyView(view))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = noteScrollView ?? host
            if let noteTextView = noteScrollView?.documentView {
                host.frame = NSRect(x: 0, y: 0, width: 240, height: 80)
                noteTextView.addSubview(host)
            }
            self.window = window
            self.host = host
        }
        var found: (TableCellMacTextField, NSTextView)?
        try await waitUntil("the cell's field takes the keyboard", timeoutSeconds: 5) {
            self.host?.layoutSubtreeIfNeeded()
            guard let field = self.host.flatMap(Self.cellField(in:)), let fieldEditor = field.currentEditor() as? NSTextView,
                  fieldEditor.string == self.editor.draftText else { return false }
            found = (field, fieldEditor)
            return true
        }
        return try XCTUnwrap(found)
    }

    private struct CellField: View {
        @Bindable var editor: LivePreviewTableEditor
        var body: some View {
            TableCellTextField(text: $editor.draftText, font: .systemFont(ofSize: 16), focusRequest: editor.focusRequest, caret: { [editor] in editor.caret },
                               keptSelection: editor.keptSelection, handleKey: editor.handle, actions: editor.fieldActions, hidesCaret: editor.hasCellSelection,
                               focusDidChange: { [editor] isFocused in if !isFocused { editor.focusDidLeave() } })
        }
    }

    private static func cellField(in view: NSView) -> TableCellMacTextField? {
        if let field = view as? TableCellMacTextField { return field }
        return view.subviews.lazy.map(cellField(in:)).first { found in found != nil } ?? nil
    }

    private func keyEquivalent(_ characters: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
    }

    func testTabShiftTabReturnAndEscape() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 1))
        XCTAssertEqual(fieldEditor.string, "1", "The next cell's text is in the field at once.")
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 0, length: 1), "Tab selects the whole text of the cell it goes to.")
        fieldEditor.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 0))
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 0, length: 5))
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 2, column: 0), "Return goes to the cell below.")
        fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertNil(editor.editingCell, "Escape closes the editor.")
    }

    /// The table's view can be made again while a cell is edited. After Tab the new field selected all of the cell's text,
    /// and the next letter replaced what had been typed.
    func testAFieldMadeAgainWhileItsCellIsEditedKeepsTheCaret() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        fieldEditor.insertText("new", replacementRange: fieldEditor.selectedRange())
        fieldEditor.setSelectedRange(NSRange(location: 2, length: 0))

        try makeFieldAgain()

        var fieldEditorOfNewField: NSTextView?
        try await waitUntil("the new field takes the keyboard", timeoutSeconds: 5) {
            self.host?.layoutSubtreeIfNeeded()
            fieldEditorOfNewField = self.host.flatMap(Self.cellField(in:))?.currentEditor() as? NSTextView
            return fieldEditorOfNewField?.selectedRange() == NSRange(location: 2, length: 0)
        }
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 1))
        try XCTUnwrap(fieldEditorOfNewField).insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(editor.draftText, "ne!w")
    }

    /// The field made again answers for the cell from then on: the keyboard going elsewhere still closes it, as does the table
    /// going with nothing in its place, and what was typed is in the note.
    func testAFieldMadeAgainStillClosesItsCellWhenItLosesTheKeyboard() async throws {
        let cell = TableCellPosition(row: 1, column: 0)
        for isTableRemoved in [false, true] {
            _ = try await fieldEditor(editing: cell)
            try makeFieldAgain()
            let (_, fieldEditor) = try await fieldEditorOfFieldMadeAgain()
            fieldEditor.insertText(isTableRemoved ? "gamma" : "omega", replacementRange: NSRange(location: 0, length: (fieldEditor.string as NSString).length))

            if isTableRemoved { host?.rootView = AnyView(EmptyView()); host?.layoutSubtreeIfNeeded() } else { window?.makeFirstResponder(nil) }

            XCTAssertNil(editor.editingCell)
            XCTAssertTrue(note.contains(isTableRemoved ? "| gamma | 1 |" : "| omega | 1 |"), note)
        }
    }

    private func fieldEditorOfFieldMadeAgain() async throws -> (TableCellMacTextField, NSTextView) {
        var found: (TableCellMacTextField, NSTextView)?
        try await waitUntil("the new field takes the keyboard", timeoutSeconds: 5) {
            self.host?.layoutSubtreeIfNeeded()
            guard let field = self.host.flatMap(Self.cellField(in:)), let fieldEditor = field.currentEditor() as? NSTextView else { return false }
            found = (field, fieldEditor)
            return true
        }
        return try XCTUnwrap(found)
    }

    /// A cell opened with Tab had all of its text selected again when the note's cell changed, as by a sync, and the next
    /// letter replaced it.
    func testTheCaretStaysInACellWhoseTextChangesInTheNote() async throws {
        let (field, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        fieldEditor.insertText("new", replacementRange: fieldEditor.selectedRange())
        editor.commitDraft()
        XCTAssertTrue(note.contains("| alpha | new |"), note)

        note = note.replacingOccurrences(of: "| alpha | new |", with: "| alpha | a new |")
        viewUpdates()
        try await waitUntil("the field shows the note's text", timeoutSeconds: 5) {
            self.host?.layoutSubtreeIfNeeded()
            return field.stringValue == "a new"
        }
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 5, length: 0), "After the word typed.")
    }

    /// The table's update for Tab comes after the key, and put the caret there again: a letter typed before it was selected,
    /// and the next one replaced it.
    func testLettersTypedRightAfterTabStayWhenTheTableIsUpdatedForTheKey() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        fieldEditor.insertText("n", replacementRange: fieldEditor.selectedRange())
        viewUpdates()
        for _ in 0..<5 {
            host?.layoutSubtreeIfNeeded()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
        fieldEditor.insertText("e", replacementRange: fieldEditor.selectedRange())
        XCTAssertEqual(editor.draftText, "ne")
    }

    /// Left after the letter leaves the caret at the very place where Return had put it, and the update for Return took it for
    /// a caret nobody had moved and put it at the end.
    func testTheCaretStaysAfterALetterAndLeftTypedRightAfterReturn() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 4, length: 0), "At the end of the cell below.")
        fieldEditor.insertText("s", replacementRange: fieldEditor.selectedRange())
        fieldEditor.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        viewUpdates()
        for _ in 0..<5 {
            host?.layoutSubtreeIfNeeded()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
        fieldEditor.insertText("x", replacementRange: fieldEditor.selectedRange())
        XCTAssertEqual(editor.draftText, "betaxs")
    }

    private func makeFieldAgain() throws {
        let host = try XCTUnwrap(host)
        let fieldBefore = try XCTUnwrap(Self.cellField(in: host))
        host.rootView = AnyView(CellField(editor: editor).id(UUID()).frame(width: 240))
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(Self.cellField(in: host) === fieldBefore)
    }

    func testShiftReturnPutsALineBreakInTheCell() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.insertLineBreak(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 0))
        XCTAssertEqual(fieldEditor.string, "alpha\n")
    }

    func testArrowsMoveInsideACellAndLeaveItOnlyAtItsEdges() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertFalse(editor.handleArrowFromField(fieldEditor, #selector(NSResponder.moveLeft(_:))), "Inside the text, Left is the text's.")
        fieldEditor.setSelectedRange(NSRange(location: 5, length: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.moveRight(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 1), "Right at the end goes to the next cell.")
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 0, length: 0), "Its caret at the start.")
        fieldEditor.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 0))
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 5, length: 0), "Left at the start goes to the end of the cell before.")
        fieldEditor.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 0, column: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertNil(editor.editingCell, "Up from the header leaves the table.")
        XCTAssertEqual(caretSides, [.before])
    }

    func testShiftArrowsSelectCellsAndBackspaceEmptiesThem() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 1))
        fieldEditor.setSelectedRange(NSRange(location: 1, length: 0))
        fieldEditor.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:)))
        XCTAssertEqual(editor.selectedRange, MarkdownTableCellRange(rows: 1...2, columns: 1...1), "Shift-Down on the cell's last line starts a rectangle.")
        fieldEditor.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
        XCTAssertEqual(editor.selectedRange, MarkdownTableCellRange(rows: 1...2, columns: 0...1), "While cells are selected the arrows grow it.")
        fieldEditor.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        XCTAssertEqual(editor.selectedRange, MarkdownTableCellRange(rows: 1...2, columns: 1...1), "And shrink it.")
        fieldEditor.insertText("x", replacementRange: fieldEditor.selectedRange())
        XCTAssertEqual(editor.draftText, "1", "Typing is off while cells are selected.")
        fieldEditor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(note, "Intro\n\n| Name | Value |\n| ---- | :---: |\n| alpha |  |\n| beta |  |\n\nAfter\n")
    }

    func testCommandZAndShiftCommandZWriteTheTypingThenUndoTheNote() async throws {
        let (field, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 2, column: 0))
        fieldEditor.insertText("!", replacementRange: NSRange(location: 4, length: 0))
        XCTAssertEqual(editor.draftText, "beta!")
        XCTAssertTrue(field.performKeyEquivalent(with: try keyEquivalent("z", [.command, .capsLock])), "Caps Lock is no key held down (HUNT-564).")
        XCTAssertTrue(note.contains("| beta! | 2 |"), "The typing is in the note before the note's undo.")
        XCTAssertTrue(field.performKeyEquivalent(with: try keyEquivalent("z", [.command, .shift])))
        XCTAssertEqual(undos, [false, true])
    }

    /// The Z key of a Russian layout types "я", and "z" with ⌘.
    func testCommandZOfARussianLayoutUndoesTheNote() async throws {
        let (field, _) = try await fieldEditor(editing: TableCellPosition(row: 2, column: 0))
        let commandZ = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                      windowNumber: window?.windowNumber ?? 0, context: nil, characters: "z",
                                                      charactersIgnoringModifiers: "я", isARepeat: false, keyCode: 6))
        XCTAssertTrue(field.performKeyEquivalent(with: commandZ))
        XCTAssertEqual(undos, [false])
    }

    /// An input method's text, not confirmed yet, is what AppKit still marks as the field ends its editing.
    func testTextBeingComposedIsKeptWhenTheFieldLosesTheKeyboard() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 2, column: 0))
        fieldEditor.setSelectedRange(NSRange(location: 4, length: 0))
        fieldEditor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(editor.draftText, "beta", "Text being composed is not the cell's yet.")
        window?.makeFirstResponder(nil)
        XCTAssertNil(editor.editingCell)
        XCTAssertTrue(note.contains("| betani | 2 |"), note)
    }

    /// The field stays the same one as the editor goes to another cell, and with it what was being composed.
    func testTextBeingComposedStaysInItsCellWhenAnotherCellIsClicked() async throws {
        let (_, composingEditor) = try await fieldEditor(editing: TableCellPosition(row: 2, column: 0))
        composingEditor.setSelectedRange(NSRange(location: 4, length: 0))
        composingEditor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        XCTAssertFalse(fieldEditor.hasMarkedText())
        XCTAssertEqual(fieldEditor.string, "alpha")
        XCTAssertTrue(note.contains("| alpha | 1 |\n| betani | 2 |"), note)
    }

    func testCommandCXAndVCopyCutAndPasteSelectedCells() async throws {
        let (field, _) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        XCTAssertFalse(field.performKeyEquivalent(with: try keyEquivalent("c", .command)), "With no cells selected ⌘C copies the text.")
        editor.selectCells(from: TableCellPosition(row: 1, column: 0), to: TableCellPosition(row: 2, column: 0))
        XCTAssertTrue(field.performKeyEquivalent(with: try keyEquivalent("c", .command)))
        XCTAssertTrue(field.performKeyEquivalent(with: try keyEquivalent("x", .command)))
        XCTAssertEqual(note, "Intro\n\n| Name | Value |\n| ---- | :---: |\n|  | 1 |\n|  | 2 |\n\nAfter\n", "⌘X empties the cells after copying them.")
        editor.beginEditing(TableCellPosition(row: 1, column: 1))
        XCTAssertTrue(field.performKeyEquivalent(with: try keyEquivalent("v", .command)))
        let cells = try XCTUnwrap(MarkdownTable.parse(editor.tableSource ?? "")).rows.map { $0.map(\.source) }
        XCTAssertEqual(cells, [["Name", "Value"], ["", "alpha"], ["", "beta"]], "⌘V writes the copied cells from the edited one.")
    }

    // MARK: The Format and Insert menus

    /// What the menus did to the note, at the cursor it had before the cell was edited.
    private final class NoteChanges {
        var commands = 0, edits = 0, colors = 0
        var blocks: [String] = []
    }

    /// The menu bar's actions on a note whose table is this test's; `firstResponder` has the window's keyboard.
    private func menuActions(changing changes: NoteChanges, firstResponder: NSResponder?, blockViews: RenderedBlockViewsOfNote) -> EditorContextMenuActions {
        EditorContextMenuActions(run: { _ in changes.commands += 1 }, noteState: { ("", NSRange(location: 0, length: 0)) },
                                 apply: { _ in changes.edits += 1 }, insertBlock: { block in changes.blocks.append(block) }, colors: nil,
                                 insertColor: { _, _ in changes.colors += 1 }, linkToNote: {}, template: nil)
            .followingEditedTableCell(in: blockViews, paletteHexByName: [:], firstResponder: { [weak firstResponder] in firstResponder })
    }

    func testTheFormatMenuFormatsTheCellBeingEditedNotTheNotesCursor() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        let blockViews = RenderedBlockViewsOfNote(), changes = NoteChanges()
        blockViews.takeTableCellCommands(TableCellCommandTarget(editor: editor))
        let actions = menuActions(changing: changes, firstResponder: fieldEditor, blockViews: blockViews)
        fieldEditor.setSelectedRange(NSRange(location: 0, length: 5))
        actions.run(.bold)
        XCTAssertEqual(editor.draftText, "**alpha**")
        actions.run(.bold)
        XCTAssertEqual(editor.draftText, "alpha", "Bold again takes it away: the text is still selected.")
        fieldEditor.setSelectedRange(NSRange(location: 0, length: 5))
        actions.insertColor("#e93147", "Red")
        XCTAssertEqual(editor.draftText, "~={#e93147}alpha=~")
        actions.insertColor("#086ddd", "Blue")
        XCTAssertEqual(editor.draftText, "~={#086ddd}alpha=~", "Coloured text takes the new colour.")
        fieldEditor.setSelectedRange(NSRange(location: 13, length: 0))
        actions.insertColor("#e93147", "Red")
        XCTAssertEqual(editor.draftText, "~={#e93147}alpha=~", "At a cursor in the word no color's name is written into it.")
        actions.run(.heading(1))
        actions.apply(MarkdownTextEdit(range: NSRange(location: 0, length: 0), replacement: "> ", selectionAfter: NSRange(location: 2, length: 0)))
        XCTAssertEqual(editor.draftText, "~={#e93147}alpha=~", "A cell holds no heading and no quote.")
        XCTAssertEqual([changes.commands, changes.edits, changes.colors], [0, 0, 0], "Nothing was written at the note's own cursor.")
        editor.endEditing()
        actions.run(.bold)
        XCTAssertEqual(changes.commands, 1, "With no cell edited the menu acts on the note's text.")
    }

    func testABlockInsertedWhileACellIsEditedGoesBelowTheTable() async throws {
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        let blockViews = RenderedBlockViewsOfNote(), changes = NoteChanges()
        blockViews.takeTableCellCommands(TableCellCommandTarget(editor: editor))
        menuActions(changing: changes, firstResponder: fieldEditor, blockViews: blockViews).insertBlock("---")
        XCTAssertEqual(caretSides, [.after])
        XCTAssertNil(editor.editingCell)
        XCTAssertEqual(changes.blocks, ["---"])
    }

    func testFilesAndAddPropertyLeaveTheCellBeingEditedBeforeTheyReadTheNotesCursor() async throws {
        let blockViews = RenderedBlockViewsOfNote()
        for title in [NoteAddMenuEntry.files.insertMenuTitle, "Add Property…"] {
            let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
            blockViews.takeTableCellCommands(TableCellCommandTarget(editor: editor))
            let actions = menuActions(changing: NoteChanges(), firstResponder: fieldEditor, blockViews: blockViews)
            caretSides = []
            var caretSidesWhenRun: [RenderedBlockSide]?
            var paneActions = EditorActions()
            paneActions.attach = { [weak self] in caretSidesWhenRun = self?.caretSides }
            paneActions.addProperty = paneActions.attach
            let groups = EditorContextMenuContent.insertMenuEntries(actions: actions, editorActions: paneActions)
            let entries = groups.flatMap { group -> [EditorContextMenuEntry] in
                guard case .group(let entries) = group.content else { return [] }
                return entries
            }
            guard case .action(_, let perform) = try XCTUnwrap(entries.first { entry in entry.title == title }).content else {
                return XCTFail("\(title) is an action.")
            }
            perform()
            XCTAssertEqual(caretSidesWhenRun, [.after], title)
            XCTAssertNil(editor.editingCell, title)
        }
    }

    func testCommandBFormatsTheCellBeingEdited() async throws {
        let scrollView = MarkdownMacTextView.makeScrollableTextView()
        noteScrollView = scrollView
        let noteTextView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        let (_, fieldEditor) = try await fieldEditor(editing: TableCellPosition(row: 1, column: 0))
        fieldEditor.setSelectedRange(NSRange(location: 0, length: 5))
        let commandB = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                      windowNumber: window?.windowNumber ?? 0, context: nil, characters: "b",
                                                      charactersIgnoringModifiers: "b", isARepeat: false, keyCode: 11))
        XCTAssertTrue(noteTextView.performKeyEquivalent(with: commandB))
        XCTAssertEqual(editor.draftText, "**alpha**")
    }
}

private extension LivePreviewTableEditor {
    /// Sends `selector` as the field editor does and says whether the table took it.
    func handleArrowFromField(_ fieldEditor: NSTextView, _ selector: Selector) -> Bool {
        let before = (editingCell, fieldEditor.selectedRange())
        fieldEditor.doCommand(by: selector)
        return before.0 != editingCell
    }
}
#endif
