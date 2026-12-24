/**
 * File: UiEditorMacTableMenuTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: In the Mac's Live Preview, a table's cell menu offers Obsidian's items and sorts the note's rows as one
 *              undoable edit; the Edit menu's Table submenu offers them for the cell being edited, with the shortcut
 *              Settings › Keyboard Shortcuts gives them; the pointer over a table draws its strips.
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
@testable import GraphiteUI
import GraphiteTestSupport

/// The table's view in the Mac's own text view, in a window shown invisibly, its menu asked for
/// as a secondary click asks for it.
@MainActor
final class UiEditorMacTableMenuTests: XCTestCase {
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

    private func makeEditor(text: String) async throws -> (NativeMarkdownEditor.Coordinator, MarkdownMacTextView, MarkdownSession) {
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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = scrollView
        window.showInvisibly()
        window.makeFirstResponder(textView)
        scrollView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        textView.frame.size.width = 700
        scrollView.layoutSubtreeIfNeeded()
        return (coordinator, textView, session)
    }

    private func tableView(in textView: NSTextView) -> NSView? {
        textView.subviews.first { subview in subview is NSHostingView<AnyView> }
    }

    private func awaitConditionAfterLayout(_ description: String, timeoutSeconds: TimeInterval = 5, _ condition: () -> Bool) async throws {
        try await waitUntil(description, timeoutSeconds: timeoutSeconds) {
            windows.forEach { window in window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded() }
            return condition()
        }
    }

    /// A point in the first column of the table's first body row, in the table view: the
    /// header and two body rows are about as tall as each other.
    private func pointInFirstBodyCell(of tableView: NSView) -> CGPoint {
        CGPoint(x: 40, y: tableView.isFlipped ? tableView.bounds.height * 0.45 : tableView.bounds.height * 0.55)
    }

    func testTheCellMenuOffersObsidiansItemsAndSortsTheNotesRows() async throws {
        let (coordinator, textView, session) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout("The table is drawn") { self.tableView(in: textView) != nil }
        let tableView = try XCTUnwrap(tableView(in: textView) as? RenderedBlockHostingView)
        let window = try XCTUnwrap(tableView.window)
        let point = tableView.convert(pointInFirstBodyCell(of: tableView), to: nil)
        let rightClick = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(tableView.menu(for: rightClick))
        XCTAssertEqual(menu.items.map(\.title), ["Row", "Column", "Sort by column (A to Z)", "Sort by column (Z to A)", "", "Edit Source"])
        XCTAssertEqual(menu.items[0].submenu?.items.map(\.title), ["Add row above", "Add row below", "Move row up", "Move row down", "Duplicate row", "Delete row"])
        XCTAssertEqual(menu.items[1].submenu?.items.filter { item in item.title.hasPrefix("Align") }.map(\.state), [.off, .off, .off])

        menu.performActionForItem(at: 3)
        XCTAssertEqual(textView.string, Self.tableNote.replacingOccurrences(of: "| 2024 | 2.0 |\n| 2025 | 1.8 |\n", with: "| 2025 | 1.8 |\n| 2024 | 2.0 |\n"))
        XCTAssertNotNil(session.blockViews.tableCellCommandTarget, "As in Obsidian, the cell the menu was opened on stays edited after its command.")
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, Self.tableNote, "The sort is one edit.")
    }

    /// A command from the table's menu leaves its cell being edited: the next right-click there is the cell's text's.
    func testTheCellBeingEditedOffersTheTablesCommandsAboveThoseOfItsText() async throws {
        let (coordinator, textView, session) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout("The table is drawn") { self.tableView(in: textView) != nil }
        let tableView = try XCTUnwrap(tableView(in: textView) as? RenderedBlockHostingView)
        let point = tableView.convert(pointInFirstBodyCell(of: tableView), to: nil)
        let rightClick = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: tableView.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        try XCTUnwrap(tableView.menu(for: rightClick)).performActionForItem(at: 3)
        XCTAssertNotNil(session.blockViews.tableCellCommandTarget)
        var fieldEditor: NSTextView?
        try await awaitConditionAfterLayout("The cell is edited") {
            fieldEditor = self.cellField(in: textView)?.currentEditor() as? NSTextView
            return fieldEditor != nil
        }
        let menu = try XCTUnwrap(fieldEditor?.menu(for: rightClick))
        XCTAssertEqual(menu.items.prefix(5).map(\.title), ["Row", "Column", "Sort by column (A to Z)", "Sort by column (Z to A)", ""])
        XCTAssertGreaterThan(menu.items.count, 5, "The text's own commands follow.")
        XCTAssertEqual(menu.items[1].submenu?.items.first { item in item.title == "Move column left" }?.isEnabled, false)
    }

    /// Half a second after the last letter the cell is written into the note and the table drawn from it. The table was built
    /// again then, its new field selected all of the cell's text, and the next letter replaced it.
    func testTheFieldOfACellStaysWithItsCaretWhenWhatWasTypedIsWrittenIntoTheNote() async throws {
        let (coordinator, textView, session) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout("The table is drawn") { self.tableView(in: textView) != nil }
        let tableView = try XCTUnwrap(tableView(in: textView) as? RenderedBlockHostingView)
        let point = tableView.convert(pointInFirstBodyCell(of: tableView), to: nil)
        let rightClick = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: tableView.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        try XCTUnwrap(tableView.menu(for: rightClick)).performActionForItem(at: 3)
        let editor = try XCTUnwrap(session.blockViews.tableCellCommandTarget?.editor)
        editor.beginEditing(TableCellPosition(row: 1, column: 0), caret: .all)
        var field: TableCellMacTextField?
        try await awaitConditionAfterLayout("The cell's text is selected") {
            field = self.cellField(in: textView)
            return field?.currentEditor()?.selectedRange == NSRange(location: 0, length: 4)
        }
        let fieldEditor = try XCTUnwrap(field?.currentEditor() as? NSTextView)
        fieldEditor.insertText("new", replacementRange: NSRange(location: 0, length: 4))

        editor.commitDraft()
        try await awaitConditionAfterLayout("The table is drawn from the note") {
            textView.string.contains("| new |") && editor.tableSource?.contains("| new |") == true
        }
        // The change of the drawn table comes with SwiftUI's next update.
        for _ in 0..<5 {
            await Task.yield()
            windows.forEach { window in window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded() }
        }

        XCTAssertTrue(cellField(in: textView) === field, "The same field.")
        XCTAssertEqual(field?.currentEditor()?.selectedRange, NSRange(location: 3, length: 0))
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 0))
    }

    private func cellField(in view: NSView) -> TableCellMacTextField? {
        (view as? TableCellMacTextField) ?? view.subviews.lazy.map(cellField(in:)).first { field in field != nil } ?? nil
    }

    /// HUNT-389: the pointer moving over the table in the note's own text view draws its "+" strips and the cell's grips,
    /// with no cell edited, and leaving it takes them away: the block's hosting view follows the pointer, which SwiftUI's
    /// hover under the text selection's AppKit view did not.
    func testThePointerOverTheTableDrawsItsStripsAndLeavingTakesThemAway() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout("The table is drawn") { self.tableView(in: textView) != nil }
        let tableView = try XCTUnwrap(tableView(in: textView) as? RenderedBlockHostingView)
        let window = try XCTUnwrap(tableView.window)
        let before = try picture(of: tableView)

        let point = tableView.convert(pointInFirstBodyCell(of: tableView), to: nil)
        let moved = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        tableView.mouseMoved(with: moved)
        var drawnWithPointer = before
        try await awaitConditionAfterLayout("The strips are drawn with the pointer over the table") {
            drawnWithPointer = (try? self.picture(of: tableView)) ?? before
            return drawnWithPointer != before
        }

        let exited = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseExited, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        tableView.mouseExited(with: exited)
        try await awaitConditionAfterLayout("The strips go when the pointer leaves") { (try? self.picture(of: tableView)) == before }
        XCTAssertNil(textView.subviews.compactMap { $0 as? NSTextField }.first { field in field.currentEditor() != nil }, "No cell was edited.")
    }

    /// The view as drawn, pixel for pixel.
    private func picture(of view: NSView) throws -> Data {
        let representation = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: representation)
        return try XCTUnwrap(representation.representation(using: .png, properties: [:]))
    }

    /// Begins editing the first body row's first cell, with the table's editor given what the
    /// note's editor gives the table's view (`NativeMarkdownEditor.Coordinator.widgetRootView`):
    /// its edits go through the text view, and a cell beginning editing offers its commands to
    /// the note. Clicks sent to a test window do not reach SwiftUI's tap on the table.
    private func editFirstBodyCell(coordinator: NativeMarkdownEditor.Coordinator, textView: MarkdownMacTextView,
                                   session: MarkdownSession) throws -> LivePreviewTableEditor {
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: textView.string as NSString).first { block in block.kind == .table })
        let key = try XCTUnwrap(LivePreviewBlockKey.keys(for: [block]).first)
        let editor = LivePreviewTableEditor()
        let sourceEditing = RenderedBlockSourceEditing(replaceSource: { [weak coordinator, weak textView] editor, transform in
            guard let coordinator, let textView else { return }
            coordinator.replaceSource(ofBlockWithKey: key, editedBy: editor, using: transform, in: textView)
        }, setIsEditingInView: { [weak coordinator] isEditing, editor in
            guard let coordinator else { return }
            if isEditing {
                coordinator.styling.renderedBlocks.beginEditingInView(blockWithKey: key, at: block.range.location, owner: editor)
            } else {
                coordinator.styling.renderedBlocks.endEditingInView(owner: editor)
            }
        }, offerCellCommands: { [weak session] target in session?.blockViews.takeTableCellCommands(target) })
        editor.update(source: block.sourceLines, textSize: 17, sourceEditing: sourceEditing)
        editor.beginEditing(TableCellPosition(row: 1, column: 0))
        return editor
    }

    /// The Edit menu's Table submenu as SwiftUI makes it into an AppKit menu: the same view the
    /// menu bar's Edit menu holds (`GraphiteCommands.textEditingItems`), in a view's menu, which
    /// a test can open without the app's menu bar.
    private func editMenu(target: TableCellCommandTarget?, shortcut: @escaping (GraphiteCommand) -> KeyboardShortcut?) throws -> NSMenu {
        let hosting = NSHostingView(rootView: Text("Note").frame(width: 200, height: 100).contentShape(Rectangle()).contextMenu {
            TableCellCommandsMenu(target: target, shortcut: shortcut)
        })
        hosting.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = hosting
        window.showInvisibly()
        hosting.layoutSubtreeIfNeeded()
        let rightClick = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: 100, y: 50), modifierFlags: [], timestamp: 0,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(hosting.menu(for: rightClick), "The view has the Table submenu as its menu.")
        let table = try XCTUnwrap(menu.items.first { item in item.title == "Table" }?.submenu, "The Edit menu has Table.")
        table.update()
        table.items.compactMap(\.submenu).forEach { submenu in submenu.update() }
        return table
    }

    private func item(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        menu.items.first { item in item.title == title } ?? menu.items.lazy.compactMap(\.submenu).compactMap { submenu in self.item(title, in: submenu) }.first
    }

    private func choose(_ item: NSMenuItem) throws {
        let menu = try XCTUnwrap(item.menu)
        menu.performActionForItem(at: menu.index(of: item))
    }

    /// While a cell is edited, Edit › Table shows the cell's commands, those that cannot apply
    /// dimmed, and choosing one changes the note's source as one undoable edit.
    func testEditTableShowsTheEditedCellsCommandsAndChoosingOneChangesTheNote() async throws {
        let (coordinator, textView, session) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        let noCell = try editMenu(target: session.blockViews.tableCellCommandTarget, shortcut: { _ in nil })
        XCTAssertNil(session.blockViews.tableCellCommandTarget)
        XCTAssertEqual(noCell.items.map(\.title), ["Row", "Column", "Sort by column (A to Z)", "Sort by column (Z to A)"])
        XCTAssertFalse(try XCTUnwrap(item("Sort by column (A to Z)", in: noCell)).isEnabled, "Nothing to act on before a cell is edited.")

        let editor = try editFirstBodyCell(coordinator: coordinator, textView: textView, session: session)
        let target = try XCTUnwrap(session.blockViews.tableCellCommandTarget, "The cell being edited offers its commands.")
        defer { withExtendedLifetime(editor) {} }
        XCTAssertTrue(target.editor === editor)
        let menu = try editMenu(target: target, shortcut: { _ in nil })
        XCTAssertEqual(menu.items.map(\.title), ["Row", "Column", "Sort by column (A to Z)", "Sort by column (Z to A)"])
        XCTAssertEqual(menu.items[0].submenu?.items.map(\.title), ["Add row above", "Add row below", "Move row up", "Move row down", "Duplicate row", "Delete row"])
        XCTAssertEqual(menu.items[1].submenu?.items.map(\.title), ["Add column to the left", "Add column to the right", "Move column left", "Move column right",
                                                                   "Align left", "Align center", "Align right", "Duplicate column", "Delete column"])
        XCTAssertTrue(try XCTUnwrap(item("Move row up", in: menu)).isEnabled, "As in Obsidian, the first body row moves up into the header.")
        XCTAssertTrue(try XCTUnwrap(item("Move row down", in: menu)).isEnabled)

        try choose(try XCTUnwrap(item("Move row down", in: menu)))
        let moved = Self.tableNote.replacingOccurrences(of: "| 2024 | 2.0 |\n| 2025 | 1.8 |\n", with: "| 2025 | 1.8 |\n| 2024 | 2.0 |\n")
        XCTAssertEqual(textView.string, moved)
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, Self.tableNote, "The command is one edit.")
    }

    /// A shortcut given in Settings › Keyboard Shortcuts, written to the vault's hotkeys file,
    /// is the Table submenu item's key equivalent, and pressing it runs the command.
    func testAShortcutAssignedInSettingsRunsATableCommand() async throws {
        let (coordinator, textView, session) = try await makeEditor(text: Self.tableNote)
        defer { withExtendedLifetime(coordinator) {} }
        let shortcuts = VaultKeyboardShortcuts(platform: .macOS)
        XCTAssertNil(shortcuts.menuShortcut(for: .tableSortDescending), "No table command has a shortcut by default.")
        let combination = KeyCombination([.command, .control, .option], .character("Z"))
        try await shortcuts.apply(.assign(combination, commandIdentifier: GraphiteCommand.tableSortDescending.identifier), pluginCommands: [],
                                  in: VaultStore(root: session.vaultRoot))
        XCTAssertEqual(shortcuts.menuShortcut(for: .tableSortDescending), KeyboardShortcut("z", modifiers: [.command, .control, .option]))

        let editor = try editFirstBodyCell(coordinator: coordinator, textView: textView, session: session)
        defer { withExtendedLifetime(editor) {} }
        let menu = try editMenu(target: session.blockViews.tableCellCommandTarget, shortcut: shortcuts.menuShortcut)
        let sortItem = try XCTUnwrap(item("Sort by column (Z to A)", in: menu))
        XCTAssertEqual(sortItem.keyEquivalent.lowercased(), "z")
        XCTAssertEqual(sortItem.keyEquivalentModifierMask.intersection([.command, .control, .option, .shift]), [.command, .control, .option])
        XCTAssertEqual(try XCTUnwrap(item("Sort by column (A to Z)", in: menu)).keyEquivalent, "", "Commands without a shortcut keep none.")

        let window = try XCTUnwrap(textView.window)
        let press = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .control, .option], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, characters: "z", charactersIgnoringModifiers: "z",
                                                   isARepeat: false, keyCode: 6))
        XCTAssertTrue(menu.performKeyEquivalent(with: press), "The shortcut is the item's.")
        let sorted = Self.tableNote.replacingOccurrences(of: "| 2024 | 2.0 |\n| 2025 | 1.8 |\n", with: "| 2025 | 1.8 |\n| 2024 | 2.0 |\n")
        try await awaitConditionAfterLayout("The rows are sorted from Z to A") { textView.string == sorted }
    }

    /// A table indented under a list item is a table of its own, its cells edited in place and
    /// its menu the same.
    func testATableInAListItemGetsTheSameMenu() async throws {
        let note = "- Item\n\n  | Year | Rate |\n  | --- | --- |\n  | 2024 | 2.0 |\n  | 2025 | 1.8 |\n\nAfter\n"
        let (coordinator, textView, _) = try await makeEditor(text: note)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout("The table is drawn") { self.tableView(in: textView) != nil }
        let tableView = try XCTUnwrap(tableView(in: textView) as? RenderedBlockHostingView)
        let menu = try XCTUnwrap(tableView.blockMenu?.makeMenu(at: pointInFirstBodyCell(of: tableView), isFlipped: tableView.isFlipped, height: tableView.bounds.height))
        XCTAssertEqual(menu.items.map(\.title), ["Row", "Column", "Sort by column (A to Z)", "Sort by column (Z to A)", "", "Edit Source"])
        menu.performActionForItem(at: 3)
        XCTAssertEqual(textView.string, note.replacingOccurrences(of: "  | 2024 | 2.0 |\n  | 2025 | 1.8 |\n", with: "  | 2025 | 1.8 |\n  | 2024 | 2.0 |\n"))
    }
}
#endif
