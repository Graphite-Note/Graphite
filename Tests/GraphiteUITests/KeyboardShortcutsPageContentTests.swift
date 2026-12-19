/**
 * File: KeyboardShortcutsPageContentTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: What Settings › Keyboard Shortcuts lists: groups, search, clashes and the system's notes.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 19/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI

/// What Settings › Keyboard Shortcuts lists: groups, search, clashes and the system's notes.
@MainActor
final class KeyboardShortcutsPageContentTests: XCTestCase {
    private let pluginCommand = CommunityPluginCommand(id: "quick-add:run", name: "QuickAdd: Run", needsEditor: false, pluginIdentifier: "quick-add",
                                                       defaultCombinations: [KeyCombination([.command, .shift], .character("Q"))])

    private func content(file: HotkeyFile = HotkeyFile(), platform: ShortcutPlatform = .macOS, enabled: Set<CorePlugin> = Set(CorePlugin.allCases),
                         systemSettingsShortcuts: [String: KeyCombination?] = [:],
                         menuBarShortcuts: [String: KeyCombination] = [:]) -> KeyboardShortcutsPageContent {
        let commands = GraphiteCommand.available(on: platform).map(\.defaults)
            + [ShortcutCommandDefaults(identifier: pluginCommand.id, defaultCombinations: pluginCommand.defaultCombinations)]
        return KeyboardShortcutsPageContent(table: KeyboardShortcutTable(commands: commands, file: file), platform: platform, pluginCommands: [pluginCommand],
                                            pluginName: { identifier in identifier == "quick-add" ? "QuickAdd" : nil },
                                            isCorePluginEnabled: { plugin in enabled.contains(plugin) }, systemSettingsShortcuts: systemSettingsShortcuts,
                                            menuBarShortcuts: menuBarShortcuts)
    }

    private func row(_ identifier: String, in content: KeyboardShortcutsPageContent) throws -> KeyboardShortcutRow {
        try XCTUnwrap(content.sections(matching: "").flatMap(\.rows).first { row in row.id == identifier }, identifier)
    }

    func testListsGraphitesGroupsThenEachPluginByName() {
        let titles = content().sections(matching: "").map(\.title)
        XCTAssertEqual(titles, ["File", "View", "Go", "Editor", "Canvas", "PDF", "QuickAdd"])
        XCTAssertEqual(content(platform: .iPadOS).sections(matching: "").map(\.title), ["File", "View", "Go", "Editor", "Canvas", "QuickAdd"],
                       "The iPad has no PDF markup commands.")
    }

    func testFindsCommandsByTitleBySymbolsAndBySpokenShortcut() {
        let byTitle = content().sections(matching: "bold").flatMap(\.rows).map(\.id)
        XCTAssertEqual(byTitle, [GraphiteCommand.toggleBold.identifier])
        let bySymbols = content().sections(matching: "⌘B").flatMap(\.rows).map(\.id)
        XCTAssertEqual(bySymbols, [GraphiteCommand.toggleBold.identifier])
        let byWords = content().sections(matching: "shift command q").flatMap(\.rows).map(\.id)
        XCTAssertEqual(byWords, [pluginCommand.id])
    }

    func testExportToPDFIsListedUnderFileWithShiftCommandEAndCanBeChanged() throws {
        for platform in [ShortcutPlatform.macOS, .iPadOS] {
            let page = content(platform: platform)
            let fileRows = try XCTUnwrap(page.sections(matching: "").first { section in section.title == "File" }).rows.map(\.id)
            XCTAssertTrue(fileRows.contains(GraphiteCommand.exportToPDF.identifier), "\(platform)")
            XCTAssertEqual(page.sections(matching: "⇧⌘E").flatMap(\.rows).map(\.id), [GraphiteCommand.exportToPDF.identifier], "\(platform)")
            let row = try row(GraphiteCommand.exportToPDF.identifier, in: page)
            XCTAssertEqual(row.sharedWithTitles, [], "\(platform)")
            XCTAssertTrue(row.systemShortcuts.isEmpty, "\(platform)")
        }
        var file = HotkeyFile()
        file.assign([KeyCombination([.command, .option], .character("E"))], to: GraphiteCommand.exportToPDF.identifier)
        let changed = try row(GraphiteCommand.exportToPDF.identifier, in: content(file: file))
        XCTAssertTrue(changed.isChanged)
        XCTAssertEqual(changed.combinations.map(\.symbols), ["⌥⌘E"])
    }

    /// The Live Preview table's cell commands are listed under Editor on both platforms, with no
    /// shortcut until one is given.
    func testTheTableCommandsAreListedUnderEditorWithoutAShortcutAndCanBeGivenOne() throws {
        let tableCommands = TableCellCommand.allCases.map(\.graphiteCommand)
        for platform in [ShortcutPlatform.macOS, .iPadOS] {
            let editorRows = try XCTUnwrap(content(platform: platform).sections(matching: "").first { section in section.title == "Editor" }).rows
            for command in tableCommands {
                let row = try XCTUnwrap(editorRows.first { row in row.id == command.identifier }, "\(command.identifier) on \(platform)")
                XCTAssertTrue(row.combinations.isEmpty, command.identifier)
            }
        }
        XCTAssertEqual(content().sections(matching: "sort by column").flatMap(\.rows).map(\.id),
                       [GraphiteCommand.tableSortAscending.identifier, GraphiteCommand.tableSortDescending.identifier])
        var file = HotkeyFile()
        file.assign([KeyCombination([.command, .control, .option], .character("Z"))], to: GraphiteCommand.tableSortDescending.identifier)
        let changed = try row(GraphiteCommand.tableSortDescending.identifier, in: content(file: file))
        XCTAssertTrue(changed.isChanged)
        XCTAssertEqual(changed.combinations.map(\.symbols), ["⌃⌥⌘Z"])
        XCTAssertEqual(changed.sharedWithTitles, [], "No other command has the shortcut.")
    }

    func testMarksBothCommandsOfAClashAndTheSystemsShortcuts() throws {
        var file = HotkeyFile()
        file.assign([KeyCombination(.command, .character("B"))], to: GraphiteCommand.newNotebook.identifier)
        file.assign([KeyCombination(.command, .named(.tab))], to: GraphiteCommand.newTab.identifier)
        file.assign([KeyCombination(.command, .character("Q"))], to: GraphiteCommand.closeTab.identifier)
        let page = content(file: file)

        XCTAssertEqual(try row(GraphiteCommand.newNotebook.identifier, in: page).sharedWithTitles, ["Toggle bold"])
        XCTAssertEqual(try row(GraphiteCommand.toggleBold.identifier, in: page).sharedWithTitles, ["Create new notebook"])
        XCTAssertEqual(try row(GraphiteCommand.newTab.identifier, in: page).systemShortcuts.map(\.kind), [.reserved])
        XCTAssertEqual(try row(GraphiteCommand.closeTab.identifier, in: page).systemShortcuts.map(\.purpose), [.quit])
        XCTAssertTrue(try row(GraphiteCommand.closeTab.identifier, in: page).isChanged)
    }

    func testShowsTheMacsSystemSettingsShortcutOnTheRowOfItsMenuItem() throws {
        let override = KeyCombination([.command, .option], .character("N"))
        let page = content(systemSettingsShortcuts: ["New Note": override, "Close Tab": nil])

        XCTAssertEqual(try row(GraphiteCommand.newNote.identifier, in: page).systemSettingsOverride, .some(override))
        XCTAssertEqual(try row(GraphiteCommand.closeTab.identifier, in: page).systemSettingsOverride, .some(nil))
        XCTAssertEqual(try row(GraphiteCommand.newTab.identifier, in: page).systemSettingsOverride, nil as KeyCombination??)
    }

    /// On Swiss French macOS gives Back's ⌘[ the key ⌘é and Forward's ⌘] the key ⌘à (Apple's table of
    /// the layout, read on macOS 27 on 2026-12-19); the row says which key works.
    func testShowsTheKeyTheMacsMenuBarAnswersOnThisKeyboardLayout() throws {
        let commandEAcute = KeyCombination(.command, .character("É"))
        let page = content(menuBarShortcuts: ["Back": commandEAcute, "Forward": KeyCombination(.command, .character("]")),
                                              "New Note": KeyCombination([.command, .option], .character("N"))])

        XCTAssertEqual(try row(GraphiteCommand.goBack.identifier, in: page).keyboardLayoutCombination, commandEAcute)
        XCTAssertNil(try row(GraphiteCommand.goForward.identifier, in: page).keyboardLayoutCombination, "The menu bar answers the row's own ⌘].")
        XCTAssertNil(try row(GraphiteCommand.newNote.identifier, in: page).keyboardLayoutCombination,
                     "A letter is never fitted to the layout, so another key on its item is not the layout's.")
        XCTAssertNil(try row(GraphiteCommand.goBack.identifier, in: content(platform: .iPadOS, menuBarShortcuts: ["Back": commandEAcute])).keyboardLayoutCombination)
        let overridden = content(systemSettingsShortcuts: ["Back": KeyCombination([.command, .control], .character("B"))], menuBarShortcuts: ["Back": commandEAcute])
        XCTAssertNil(try row(GraphiteCommand.goBack.identifier, in: overridden).keyboardLayoutCombination, "System Settings' shortcut is shown instead.")
    }

    func testCommandsOfACorePluginThatIsOffAreNotListedAndTheIPadKeepsItsOwnCommands() {
        let withoutCanvas = content(enabled: Set(CorePlugin.allCases).subtracting([.canvas])).sections(matching: "")
        XCTAssertFalse(withoutCanvas.map(\.title).contains("Canvas"))
        XCTAssertFalse(withoutCanvas.flatMap(\.rows).contains { row in row.id == GraphiteCommand.newCanvas.identifier })

        let macRows = content(platform: .macOS).sections(matching: "").flatMap(\.rows).map(\.id)
        let iPadRows = content(platform: .iPadOS).sections(matching: "").flatMap(\.rows).map(\.id)
        XCTAssertTrue(macRows.contains(GraphiteCommand.followLink.identifier) && iPadRows.contains(GraphiteCommand.followLink.identifier))
        XCTAssertFalse(macRows.contains(GraphiteCommand.openSettings.identifier), "Settings' ⌘, belongs to the Mac's app menu.")
        XCTAssertTrue(iPadRows.contains(GraphiteCommand.openSettings.identifier))
    }
}
