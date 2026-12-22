import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport
#if os(macOS)
import AppKit
#endif

/// A vault's `.obsidian/hotkeys.json` reaching the menu bar, the editor and the command palette,
/// and Settings › Keyboard Shortcuts writing it (`OB-18`, `ED-28`).
@MainActor
final class VaultKeyboardShortcutsTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    /// Bold on ⌃⌘B, a new note on ⌥⌘N, and an entry of an Obsidian plugin Graphite does not have.
    private let hotkeys = """
    {
      "editor:toggle-bold": [{"modifiers": ["Mod", "Ctrl"], "key": "B"}],
      "file-explorer:new-file": [{"modifiers": ["Mod", "Alt"], "key": "N"}],
      "obsidian-git:commit": [{"modifiers": ["Alt"], "key": "G"}]
    }
    """

    private func openedWorkspace(hotkeysFile: String?) async throws -> (WorkspaceModel, TemporaryVault) {
        var files = ["Note.md": "# Note\n"]
        if let hotkeysFile { files[HotkeyFile.configurationPath] = hotkeysFile }
        let vault = try TemporaryVault.make(prefix: "ShortcutsVault", files: files, for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        return (workspace, vault)
    }

    private func makeWindowActions() -> WindowActions {
        WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {}, showSidebar: {},
                      showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {}, toggleFocusMode: {})
    }

    func testTheVaultsFileReachesTheMenuBarTheEditorAndThePalette() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: hotkeys)
        let shortcuts = workspace.keyboardShortcuts

        XCTAssertEqual(shortcuts.menuShortcut(for: .newNote), KeyboardShortcut("n", modifiers: [.command, .option]))
        XCTAssertEqual(shortcuts.menuShortcut(for: .newTab), KeyboardShortcut("t", modifiers: .command), "A command the file does not name keeps its default.")
        XCTAssertEqual(shortcuts.editorKeyCommands.command(matching: KeyCombination([.command, .control], .character("B"))), .toggleBold)
        XCTAssertNil(shortcuts.editorKeyCommands.command(matching: KeyCombination(.command, .character("B"))))

        let paletteCommand = try XCTUnwrap(WorkspaceCommandList.commands(for: workspace, window: makeWindowActions()).first { command in command.id == "new-note" })
        XCTAssertEqual(paletteCommand.shortcut, "⌥⌘N")
    }

    /// The iPad's View › More Shortcuts holds an item for every shortcut after a command's first.
    func testEveryFurtherShortcutOfACommandGetsAnItemOnTheIPad() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: """
        {
          "file-explorer:new-file": [{"modifiers": ["Mod"], "key": "N"}, {"modifiers": ["Mod", "Alt"], "key": "U"}, {"modifiers": [], "key": "J"}],
          "workspace:new-tab": [{"modifiers": ["Mod"], "key": "T"}, {"modifiers": ["Mod", "Alt"], "key": "Y"}],
          "file-recovery:open": [{"modifiers": ["Mod", "Alt"], "key": "Y"}]
        }
        """)
        let commands = WorkspaceCommandList.commands(for: workspace, window: makeWindowActions())
        let furtherShortcuts = FurtherShortcut.all(of: commands, in: workspace.keyboardShortcuts.builtInTable)
        XCTAssertEqual(furtherShortcuts.map(\.command.id), ["new-note"], "Not a letter alone, which types, nor a shortcut two commands share.")
        XCTAssertEqual(furtherShortcuts.map(\.combination), [KeyCombination([.command, .option], .character("U"))])
        let listedTwice = FurtherShortcut.all(of: commands + commands, in: workspace.keyboardShortcuts.builtInTable)
        XCTAssertEqual(listedTwice.map(\.combination), furtherShortcuts.map(\.combination), "A shortcut has one item.")
        XCTAssertTrue(FurtherShortcut.isAnyAssigned(in: workspace.keyboardShortcuts.builtInTable))

        let (plainWorkspace, _) = try await openedWorkspace(hotkeysFile: hotkeys)
        XCTAssertFalse(FurtherShortcut.isAnyAssigned(in: plainWorkspace.keyboardShortcuts.builtInTable))
    }

    #if os(macOS)
    /// Obsidian gives a command as many shortcuts as the person likes. The menu item holds the first, and the others did nothing.
    func testEveryShortcutOfAMenuCommandWorksOnTheMac() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: """
        {
          "file-explorer:new-file": [{"modifiers": ["Mod", "Shift"], "key": "U"}, {"modifiers": ["Mod", "Alt", "Ctrl"], "key": "ArrowUp"},
                                     {"modifiers": [], "key": "F6"}],
          "editor:toggle-bold": [{"modifiers": ["Mod"], "key": "B"}, {"modifiers": ["Mod", "Ctrl"], "key": "ArrowUp"}]
        }
        """)
        let shortcuts = workspace.keyboardShortcuts
        let text = NSTextView()
        text.string = "Text"
        let menuBar = menuBar(selectingTextOf: text, keyEquivalent: "u", modifiers: [.command, .shift])

        let upArrow: UInt16 = 126, functionKey6: UInt16 = 97
        let presses: [(keyCode: UInt16, modifiers: NSEvent.ModifierFlags)] = [(upArrow, [.command, .option, .control, .function]), (functionKey6, [.function])]
        for (keyCode, modifiers) in presses {
            text.setSelectedRange(NSRange(location: 0, length: 0))
            let press = try keyPress(keyCode: keyCode, modifiers: modifiers)
            XCTAssertTrue(FurtherMenuShortcutMonitor.runsFurtherShortcut(press, shortcuts: shortcuts, pluginCommands: [], window: nil, menuBar: menuBar),
                          "Key \(keyCode) reaches New Note.")
            XCTAssertEqual(text.selectedRange().length, 4)
            let handedOn = try XCTUnwrap(shortcuts.furtherShortcutPress(for: press, pluginCommands: []))
            XCTAssertNil(KeyCombination(event: handedOn.keyPress), "The editor takes it for no shortcut of its own.")
        }
        let furtherBold = try keyPress(keyCode: upArrow, modifiers: [.command, .control, .function])
        XCTAssertNil(shortcuts.furtherShortcutPress(for: furtherBold, pluginCommands: []), "The editor answers all its shortcuts itself.")
        shortcuts.beginRecording(commandIdentifier: GraphiteCommand.newTab.identifier)
        let recorded = try keyPress(keyCode: functionKey6, modifiers: .function)
        XCTAssertNil(shortcuts.furtherShortcutPress(for: recorded, pluginCommands: []), "A shortcut being recorded is the key pressed.")
    }

    /// The press that stands for a further shortcut went on to the text where no menu item took it: ⌥U typed a letter there.
    /// It also ran another command that shares the first shortcut, and Edit › Select All for the canvas's own Select All.
    func testAFurtherShortcutWhoseCommandIsNotInTheMenusLeavesTheKeyAsItIs() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: """
        {
          "file-explorer:new-file": [{"modifiers": ["Alt"], "key": "U"}, {"modifiers": [], "key": "F6"}],
          "workspace:new-tab": [{"modifiers": ["Mod"], "key": "L"}, {"modifiers": [], "key": "F7"}],
          "editor:save-file": [{"modifiers": ["Mod"], "key": "L"}],
          "graphite:canvas-select-all": [{"modifiers": ["Mod"], "key": "A"}, {"modifiers": [], "key": "F8"}]
        }
        """)
        let shortcuts = workspace.keyboardShortcuts
        let text = NSTextView()
        text.string = "Text"
        text.setSelectedRange(NSRange(location: 4, length: 0))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = text
        XCTAssertTrue(window.makeFirstResponder(text))
        let functionKey6: UInt16 = 97, functionKey7: UInt16 = 98, functionKey8: UInt16 = 100

        func isTaken(_ keyCode: UInt16, menuBar: NSMenu) throws -> Bool {
            FurtherMenuShortcutMonitor.runsFurtherShortcut(try keyPress(keyCode: keyCode, modifiers: .function), shortcuts: shortcuts, pluginCommands: [],
                                                           window: window, menuBar: menuBar)
        }
        XCTAssertFalse(try isTaken(functionKey6, menuBar: NSMenu()), "The menus do not hold the command now.")
        XCTAssertEqual(text.string, "Text")
        XCTAssertFalse(try isTaken(functionKey7, menuBar: menuBar(selectingTextOf: text, keyEquivalent: "l", modifiers: .command)), "⌘L is Save's too.")
        XCTAssertFalse(try isTaken(functionKey8, menuBar: menuBar(selectingTextOf: text, keyEquivalent: "a", modifiers: .command)), "Edit › Select All.")

        let newNoteMenuBar = menuBar(selectingTextOf: text, keyEquivalent: "u", modifiers: .option)
        text.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(try isTaken(functionKey6, menuBar: newNoteMenuBar), "The keys are the input method's while it composes.")
        text.unmarkText()
        XCTAssertTrue(try isTaken(functionKey6, menuBar: newNoteMenuBar))
    }

    /// A menu whose one item, with this shortcut, selects all of `text`.
    private func menuBar(selectingTextOf text: NSTextView, keyEquivalent: String, modifiers: NSEvent.ModifierFlags) -> NSMenu {
        let menu = NSMenu()
        let item = NSMenuItem(title: "Item", action: #selector(NSText.selectAll(_:)), keyEquivalent: keyEquivalent)
        item.keyEquivalentModifierMask = modifiers
        item.target = text
        menu.addItem(item)
        return menu
    }

    private func keyPress(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
    }
    #endif

    func testEveryPaletteShortcutIsTheOneTheListGivesItsCommand() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: hotkeys)
        await workspace.open(try VaultPath("Note.md"))
        let table = workspace.keyboardShortcuts.builtInTable

        for command in WorkspaceCommandList.commands(for: workspace, window: makeWindowActions()) {
            let identifier = try XCTUnwrap(command.shortcutCommandIdentifier, "“\(command.title)” is in the list of commands.")
            XCTAssertNotNil(GraphiteCommand(rawValue: identifier), identifier)
            XCTAssertEqual(command.shortcutCombination, table.combinations(for: identifier).first, identifier)
        }
    }

    /// The canvas's own commands are buttons of its pane, and a button answers one shortcut: a further one did nothing on the
    /// iPad, and on the Mac neither did one of Delete, nor any of Select All but ⌘A.
    func testTheCanvasAnswersEveryShortcutOfItsOwnCommands() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: """
        {
          "graphite:canvas-delete-selection": [{"modifiers": [], "key": "Backspace"}, {"modifiers": ["Mod", "Alt"], "key": "K"}, {"modifiers": [], "key": "J"}],
          "graphite:canvas-duplicate-selection": [{"modifiers": ["Mod"], "key": "D"}, {"modifiers": ["Mod", "Alt"], "key": "U"},
                                                  {"modifiers": ["Mod", "Alt"], "key": "Y"}],
          "graphite:canvas-select-all": [{"modifiers": ["Mod"], "key": "A"}, {"modifiers": ["Mod", "Alt"], "key": "L"}],
          "workspace:new-tab": [{"modifiers": ["Mod", "Alt"], "key": "Y"}]
        }
        """)
        let shortcuts = workspace.keyboardShortcuts
        let answered = CanvasSelectionShortcuts.answered(as: shortcuts, isFocusedSide: true, areFilesChosen: false, isNameTyped: false)
        XCTAssertEqual(answered.furtherDeleteSelection, [KeyCombination([.command, .option], .character("K"))], "Not a letter alone, which types.")
        XCTAssertEqual(answered.furtherDuplicateSelection, [KeyCombination([.command, .option], .character("U"))], "⌥⌘Y is New Tab's too.")
        #if os(macOS)
        let selectAllShortcuts = [KeyCombination([.command, .option], .character("L"))]
        #else
        let selectAllShortcuts = [KeyCombination(.command, .character("A")), KeyCombination([.command, .option], .character("L"))]
        #endif
        XCTAssertEqual(shortcuts.furtherCanvasShortcuts(for: .canvasSelectAll, pluginCommands: []), selectAllShortcuts)
        XCTAssertEqual(CanvasSelectionShortcuts.answered(as: shortcuts, isFocusedSide: false, areFilesChosen: false, isNameTyped: false),
                       CanvasSelectionShortcuts())
        shortcuts.beginRecording(commandIdentifier: GraphiteCommand.newTab.identifier)
        XCTAssertEqual(shortcuts.furtherCanvasShortcuts(for: .canvasSelectAll, pluginCommands: []), [], "The recorder gets the keys.")
        shortcuts.endRecording()

        #if os(macOS)
        var answeredPresses = 0
        let buttons = FurtherShortcutButtons(title: "Delete", combinations: answered.furtherDeleteSelection) { answeredPresses += 1 }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: Color.clear.frame(width: 200, height: 100).background { buttons })
        window.layoutIfNeeded()
        func press(_ character: String, keyCode: UInt16) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: character,
                                           charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode))
        }
        let furtherPress = try press("k", keyCode: 40)
        try await waitUntil("the button answers its shortcut") { window.performKeyEquivalent(with: furtherPress) }
        XCTAssertEqual(answeredPresses, 1)
        XCTAssertFalse(try window.performKeyEquivalent(with: press("u", keyCode: 32)), "Another command's shortcut.")
        #endif
    }

    /// Select All in the canvas's closed More menu answers nothing, so a shortcut given in ⌘A's place did nothing.
    func testASelectAllShortcutInPlaceOfCommandAIsTheCanvasButtonsOnTheMac() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: """
        { "graphite:canvas-select-all": [{"modifiers": ["Mod", "Alt"], "key": "L"}] }
        """)
        XCTAssertEqual(workspace.keyboardShortcuts.furtherCanvasShortcuts(for: .canvasSelectAll, pluginCommands: []),
                       [KeyCombination([.command, .option], .character("L"))])
    }

    /// ⌥L types a character in a card's text, where it must not choose every card for the next key to replace or delete.
    func testAFurtherSelectAllShortcutIsLeftToTheTextOfACardAndToANameField() async throws {
        let (workspace, vault) = try await openedWorkspace(hotkeysFile: """
        { "graphite:canvas-select-all": [{"modifiers": ["Mod"], "key": "A"}, {"modifiers": ["Alt"], "key": "L"}] }
        """)
        let board = #"{"nodes":[{"id":"card","type":"text","text":"Typed","x":0,"y":0,"width":200,"height":100}],"edges":[]}"#
        try Data(board.utf8).write(to: vault.root.appendingPathComponent("Board.canvas"))
        let path = try VaultPath("Board.canvas"), store = try XCTUnwrap(workspace.store)
        let session = try CanvasSession(path: path, snapshot: try await store.read(path), store: store, clock: ManualClock(),
                                        deviceDefaults: device.defaults) { _ in }
        let selectAll = CanvasFurtherSelectAll(session: session, keyboardShortcuts: workspace.keyboardShortcuts, plugins: workspace.communityPlugins)
        XCTAssertEqual(selectAll.combinations, [], "The board is only read.")
        session.isWriting = true
        XCTAssertEqual(selectAll.combinations.last, KeyCombination(.option, .character("L")))
        let combinationCount = selectAll.combinations.count

        session.beginEditingText(of: "card")
        XCTAssertEqual(selectAll.combinations, [])
        session.endEditing()
        session.nameRequest = .webAddress
        XCTAssertEqual(selectAll.combinations, [])
        session.nameRequest = nil
        XCTAssertEqual(selectAll.combinations.count, combinationCount)
    }

    /// HUNT-654: ⌘D on a file chosen in the tree, or in the note beside a canvas, duplicated the canvas's selected cards.
    func testACanvasLeavesItsKeysToTheFilesChosenAndToTheOtherSideOfASplit() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: nil)
        let shortcuts = workspace.keyboardShortcuts
        let answered = CanvasSelectionShortcuts.answered(as: shortcuts, isFocusedSide: true, areFilesChosen: false, isNameTyped: false)
        XCTAssertEqual(answered.duplicateSelection, KeyboardShortcut("d", modifiers: .command))
        XCTAssertEqual(answered.deleteSelection, KeyboardShortcut(.delete, modifiers: []))

        XCTAssertEqual(CanvasSelectionShortcuts.answered(as: shortcuts, isFocusedSide: false, areFilesChosen: false, isNameTyped: false),
                       CanvasSelectionShortcuts())
        XCTAssertEqual(CanvasSelectionShortcuts.answered(as: shortcuts, isFocusedSide: true, areFilesChosen: true, isNameTyped: false),
                       CanvasSelectionShortcuts(), "⌘D is File › Duplicate's while the tree has the keyboard.")
        XCTAssertEqual(CanvasSelectionShortcuts.answered(as: shortcuts, isFocusedSide: true, areFilesChosen: false, isNameTyped: true),
                       CanvasSelectionShortcuts(), "⌘D duplicated the group whose name was typed (HUNT-669).")
    }

    func testWhileAShortcutIsRecordedTheMenuBarGivesUpItsShortcuts() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: nil)
        let shortcuts = workspace.keyboardShortcuts

        shortcuts.beginRecording(commandIdentifier: GraphiteCommand.toggleBold.identifier)
        XCTAssertNil(shortcuts.menuShortcut(for: .newNote))
        shortcuts.endRecording()
        XCTAssertEqual(shortcuts.menuShortcut(for: .newNote), KeyboardShortcut("n", modifiers: .command))
    }

    func testAChangeIsWrittenToTheVaultsFileKeepingCommandsGraphiteDoesNotHave() async throws {
        let (workspace, vault) = try await openedWorkspace(hotkeysFile: hotkeys)

        await workspace.changeKeyboardShortcuts(.assign(KeyCombination(.command, .character("T")), commandIdentifier: GraphiteCommand.newNotebook.identifier))

        XCTAssertNil(workspace.errorMessage)
        let written = try HotkeyFile(configurationData: Data(contentsOf: vault.location(of: HotkeyFile.configurationPath)))
        XCTAssertEqual(written.assignedCombinations(for: GraphiteCommand.newNotebook.identifier), [KeyCombination(.command, .character("T"))])
        XCTAssertEqual(written.assignedCombinations(for: GraphiteCommand.newTab.identifier), [], "New Tab gave ⌘T up.")
        XCTAssertEqual(written.assignedCombinations(for: "obsidian-git:commit"), [KeyCombination(.option, .character("G"))])
        XCTAssertNil(workspace.keyboardShortcuts.menuShortcut(for: .newTab))
        XCTAssertEqual(workspace.keyboardShortcuts.menuShortcut(for: .newNotebook), KeyboardShortcut("t", modifiers: .command))

        await workspace.changeKeyboardShortcuts(.resetAll)
        let reset = try HotkeyFile(configurationData: Data(contentsOf: vault.location(of: HotkeyFile.configurationPath)))
        XCTAssertEqual(Array(reset.entries.keys), ["obsidian-git:commit"])
    }

    func testADamagedFileLeavesTheDefaultsAndTheFileAsTheyWere() async throws {
        let damaged = "{ \"editor:toggle-bold\": ["
        let (workspace, vault) = try await openedWorkspace(hotkeysFile: damaged)

        XCTAssertNotNil(workspace.keyboardShortcuts.fileReading.unreadableReason)
        XCTAssertNotNil(workspace.errorMessage, "The person is told once.")
        XCTAssertEqual(workspace.keyboardShortcuts.menuShortcut(for: .newNote), KeyboardShortcut("n", modifiers: .command))
        workspace.errorMessage = nil

        await workspace.changeKeyboardShortcuts(.remove(commandIdentifier: GraphiteCommand.newNote.identifier))

        XCTAssertNotNil(workspace.errorMessage, "A change is refused while the file cannot be read.")
        XCTAssertEqual(try String(contentsOf: vault.location(of: HotkeyFile.configurationPath), encoding: .utf8), damaged)
        workspace.errorMessage = nil
        await workspace.reloadVaultSettings()
        XCTAssertNil(workspace.errorMessage, "Reading the same damaged file again does not tell the person again.")
    }

    func testCommunityPluginCommandsJoinTheListWithTheirDeclaredShortcuts() async throws {
        let (workspace, _) = try await openedWorkspace(hotkeysFile: hotkeys)
        let declared = CommunityPluginCommand(id: "obsidian-git:commit", name: "Git: Commit", needsEditor: false, pluginIdentifier: "obsidian-git",
                                              defaultCombinations: [KeyCombination([.command, .shift], .character("G"))])
        let other = CommunityPluginCommand(id: "quick-add:run", name: "QuickAdd: Run", needsEditor: false, pluginIdentifier: "quick-add",
                                           defaultCombinations: [KeyCombination([.command, .shift], .character("Q"))])

        let table = workspace.keyboardShortcuts.table(pluginCommands: [declared, other])

        XCTAssertEqual(table.combinations(for: "obsidian-git:commit"), [KeyCombination(.option, .character("G"))], "The vault's file changes a plugin's shortcut.")
        XCTAssertEqual(table.combinations(for: "quick-add:run"), [KeyCombination([.command, .shift], .character("Q"))])
        XCTAssertEqual(workspace.keyboardShortcuts.table(pluginCommands: []).combinations(for: "quick-add:run"), [], "A plugin turned off leaves the list.")
    }
}
