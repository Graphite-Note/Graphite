/**
 * File: GraphiteCommandTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The one list of commands that the menu bar, the editor and the palette read: identifiers, default
 *              shortcuts, where each is listened for, and on which platform it exists.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.9
 * Date: 24/12/2026
 */
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The one list of commands that the menu bar, the editor and the palette read (`EX-09`).
final class GraphiteCommandTests: XCTestCase {
    func testIdentifiersAreObsidiansFormAndGraphitesOwnStartWithGraphite() {
        let obsidianWithoutColon: Set<String> = ["daily-notes", "insert-template"]
        for command in GraphiteCommand.allCases {
            XCTAssertTrue(command.identifier.contains(":") || obsidianWithoutColon.contains(command.identifier), command.identifier)
        }
        XCTAssertEqual(GraphiteCommand.toggleBold.identifier, "editor:toggle-bold")
        XCTAssertEqual(GraphiteCommand.quickSwitcher.identifier, "switcher:open")
    }

    func testNoTwoCommandsShareADefaultShortcutOnAPlatform() {
        for platform in [ShortcutPlatform.macOS, .iPadOS] {
            let table = KeyboardShortcutTable(commands: GraphiteCommand.available(on: platform).map(\.defaults), file: HotkeyFile())
            for command in GraphiteCommand.available(on: platform) {
                XCTAssertEqual(table.commandIdentifiersSharingShortcuts(with: command.identifier), [], "\(command.identifier) on \(platform)")
            }
        }
    }

    func testTheMenuBarAndEditorDefaultsAreTheShortcutsGraphiteHadInCode() {
        let table = KeyboardShortcutTable(commands: GraphiteCommand.allCases.map(\.defaults), file: HotkeyFile())
        func symbols(_ command: GraphiteCommand) -> [String] { table.combinations(for: command.identifier).map(\.symbols) }
        let expected: [GraphiteCommand: String] = [
            .newNote: "⌘N", .newFolder: "⇧⌘N", .newTab: "⌘T", .quickSwitcher: "⌘O", .closeTab: "⌘W", .reopenClosedTab: "⇧⌘T", .save: "⌘S", .openSettings: "⌘,",
            .searchAllFiles: "⇧⌘F", .filterFiles: "⌥⌘J", .toggleReadingView: "⌘E", .goBack: "⌘[", .goForward: "⌘]", .nextTab: "⌃⇥",
            .previousTab: "⌃⇧⇥", .goToTab1: "⌘1", .goToTab8: "⌘8", .goToLastTab: "⌘9", .increaseFontSize: "⌘+", .decreaseFontSize: "⌘-",
            .resetFontSize: "⌘0", .toggleBold: "⌘B", .toggleItalics: "⌘I", .toggleChecklist: "⌘L", .insertLink: "⌘K", .toggleHighlight: "⇧⌘H",
            .toggleStrikethrough: "⇧⌘X", .toggleCode: "⌃⌘C", .toggleComment: "⌘/", .findInNote: "⌘F", .findAndReplaceInNote: "⌥⌘F",
            .heading1: "⌃⌘1", .heading6: "⌃⌘6", .swapLineUp: "⌥⌘↑", .swapLineDown: "⌥⌘↓", .unindentList: "⇧⇥", .followLink: "⌥↩",
            .openLinkInNewTab: "⌘↩", .openLinkOnOtherSide: "⌥⌘↩", .canvasSelectAll: "⌘A", .canvasDeleteSelection: "⌫", .canvasDuplicateSelection: "⌘D",
        ]
        for (command, shortcut) in expected { XCTAssertEqual(symbols(command), [shortcut], command.identifier) }
    }

    func testCommandPPrintsOnTheMacAndOpensTheCommandPaletteOnTheIPad() {
        let table = KeyboardShortcutTable(commands: GraphiteCommand.allCases.map(\.defaults), file: HotkeyFile())
        func symbols(_ command: GraphiteCommand) -> [String] { table.combinations(for: command.identifier).map(\.symbols) }
        switch ShortcutPlatform.current {
        case .macOS:
            XCTAssertEqual(symbols(.printNote), ["⌘P"])
            XCTAssertEqual(symbols(.commandPalette), ["⇧⌘P"])
        case .iPadOS:
            XCTAssertEqual(symbols(.printNote), [])
            XCTAssertEqual(symbols(.commandPalette), ["⌘P"])
        }
        XCTAssertEqual(GraphiteCommand.exportToPDF.identifier, "workspace:export-pdf", "Obsidian's identifier, so its hotkeys.json entry applies.")
        XCTAssertEqual(GraphiteCommand.exportToPDF.macMenuTitles, ["Export as PDF…"])
        XCTAssertEqual(GraphiteCommand.printNote.macMenuTitles, ["Print…"])
    }

    func testExportAsPDFIsShiftCommandEOnBothPlatformsWhichNothingElseTakesAndAVaultCanChange() {
        let exportShortcut = KeyCombination([.command, .shift], .character("E"))
        XCTAssertEqual(GraphiteCommand.exportToPDF.defaults.defaultCombinations, [exportShortcut])
        XCTAssertEqual(exportShortcut.keyboardShortcut, KeyboardShortcut("e", modifiers: [.command, .shift]), "File › Export as PDF… answers it.")
        for platform in [ShortcutPlatform.macOS, .iPadOS] {
            XCTAssertTrue(GraphiteCommand.exportToPDF.isAvailable(on: platform))
            let others = GraphiteCommand.available(on: platform).filter { command in command != .exportToPDF }
            XCTAssertFalse(others.contains { command in command.defaults.defaultCombinations.contains(exportShortcut) }, "\(platform)")
            XCTAssertNil(SystemKeyboardShortcuts(platform: platform).shortcut(matching: exportShortcut), "\(platform)")
        }
        var file = HotkeyFile()
        let chosen = KeyCombination([.command, .option], .character("E"))
        file.assign([chosen], to: GraphiteCommand.exportToPDF.identifier)
        let table = KeyboardShortcutTable(commands: GraphiteCommand.allCases.map(\.defaults), file: file)
        XCTAssertEqual(table.combinations(for: GraphiteCommand.exportToPDF.identifier), [chosen], "Settings › Keyboard Shortcuts can change it.")
    }

    func testEveryCommandIsBoundWhereItsShortcutIsListenedFor() {
        for command in GraphiteCommand.allCases {
            switch command.binding {
            case .menuBar:
                XCTAssertTrue(!command.macMenuTitles.isEmpty || !command.isAvailable(on: .macOS), "\(command.identifier) names its Mac menu item.")
            case .editor(let editorCommand):
                XCTAssertNotNil(command.editorCommand, command.identifier)
                if case .followLink = editorCommand { XCTAssertTrue(command.followsLink) }
            case .canvas:
                XCTAssertEqual(command.group, .canvas)
            case .commandsMenu:
                XCTAssertTrue(command.defaults.defaultCombinations.isEmpty, "\(command.identifier) has no default it could lose to the menu.")
            }
        }
    }

    func testTheGraphsHaveShortcutsNoOtherCommandOrTheSystemTakes() {
        let wholeGraph = KeyCombination([.command, .shift], .character("G"))
        let localGraph = KeyCombination([.command, .option], .character("G"))
        XCTAssertEqual(GraphiteCommand.openGraph.defaults.defaultCombinations, [wholeGraph])
        XCTAssertEqual(GraphiteCommand.openLocalGraph.defaults.defaultCombinations, [localGraph])
        for platform in [ShortcutPlatform.macOS, .iPadOS] {
            let others = GraphiteCommand.available(on: platform).filter { command in ![.openGraph, .openLocalGraph].contains(command) }
            XCTAssertFalse(others.contains { command in command.defaults.defaultCombinations.contains(wholeGraph) || command.defaults.defaultCombinations.contains(localGraph) })
            let system = SystemKeyboardShortcuts(platform: platform)
            XCTAssertNil(system.shortcut(matching: wholeGraph))
            XCTAssertNil(system.shortcut(matching: localGraph))
        }
    }

    func testThePDFMarkupCommandsAreTheMacsWithPreviewsShortcutsExceptStrikethrough() {
        let markupCommands: [GraphiteCommand] = [.toggleMarkupToolbar, .highlightPDFText, .underlinePDFText, .strikethroughPDFText]
        for command in markupCommands {
            XCTAssertTrue(command.isAvailable(on: .macOS), command.identifier)
            XCTAssertFalse(command.isAvailable(on: .iPadOS), "\(command.identifier): the iPad marks text from its selection menu.")
            XCTAssertEqual(command.group, .pdf)
        }
        let table = KeyboardShortcutTable(commands: GraphiteCommand.available(on: .macOS).map(\.defaults), file: HotkeyFile())
        func symbols(_ command: GraphiteCommand) -> [String] { table.combinations(for: command.identifier).map(\.symbols) }
        XCTAssertEqual(symbols(.toggleMarkupToolbar), ["⇧⌘A"])
        XCTAssertEqual(symbols(.highlightPDFText), ["⌃⌘H"])
        XCTAssertEqual(symbols(.underlinePDFText), ["⌃⌘U"])
        XCTAssertEqual(symbols(.strikethroughPDFText), [], "⌃⌘S is the Mac's Show Sidebar.")
        XCTAssertEqual(GraphiteCommand.toggleMarkupToolbar.macMenuTitles, ["Show Markup Toolbar", "Hide Markup Toolbar"])
    }

    func testFindNextInAPDFIsCommandGOnTheMacAndFindPreviousLeavesShiftCommandGToTheGraph() {
        for command in [GraphiteCommand.findNextInPDF, .findPreviousInPDF] {
            XCTAssertTrue(command.isAvailable(on: .macOS), command.identifier)
            XCTAssertFalse(command.isAvailable(on: .iPadOS), "\(command.identifier): the iPad finds with the system's find bar.")
            XCTAssertEqual(command.group, .editor, "Find Next and Find Previous serve a note and a PDF alike.")
        }
        let table = KeyboardShortcutTable(commands: GraphiteCommand.available(on: .macOS).map(\.defaults), file: HotkeyFile())
        func symbols(_ command: GraphiteCommand) -> [String] { table.combinations(for: command.identifier).map(\.symbols) }
        XCTAssertEqual(symbols(.findNextInPDF), ["⌘G"])
        XCTAssertEqual(symbols(.findPreviousInPDF), [], "⇧⌘G is Open graph view.")
        XCTAssertEqual(symbols(.openGraph), ["⇧⌘G"])
        XCTAssertEqual(symbols(.findInNote), ["⌘F"], "Edit › Find in PDF answers the same key as Find in Note.")
        XCTAssertEqual(GraphiteCommand.findNextInPDF.macMenuTitles, ["Find Next"])
        XCTAssertEqual(GraphiteCommand.findPreviousInPDF.macMenuTitles, ["Find Previous"])
    }

    func testTheMacShowsAndHidesTheSidebarAndInspectorAsItsOwnAppsDo() {
        let table = KeyboardShortcutTable(commands: GraphiteCommand.available(on: .macOS).map(\.defaults), file: HotkeyFile())
        func symbols(_ command: GraphiteCommand) -> [String] { table.combinations(for: command.identifier).map(\.symbols) }
        XCTAssertEqual(symbols(.toggleLeftSidebar), ["⌃⌘S"])
        XCTAssertEqual(symbols(.toggleRightSidebar), ["⌥⌘I"])
        let others = GraphiteCommand.available(on: .macOS).filter { command in ![.toggleLeftSidebar, .toggleRightSidebar].contains(command) }
        XCTAssertFalse(others.contains { command in symbols(command).contains("⌃⌘S") || symbols(command).contains("⌥⌘I") })
        XCTAssertEqual(GraphiteCommand.toggleLeftSidebar.macMenuTitles, ["Show Sidebar", "Hide Sidebar"])
        XCTAssertEqual(GraphiteCommand.toggleRightSidebar.macMenuTitles, ["Show Inspector", "Hide Inspector"])
        XCTAssertEqual(LinksInspectorToolbarButton.title, "Inspector", "The same name on the Mac and the iPad.")
        XCTAssertEqual(LinksInspectorToolbarButton.title(on: .pad), "Inspector")
        XCTAssertEqual(LinksInspectorToolbarButton.title(on: .phone), "Links and Outline", "iPhone Duo's button keeps its name when it opens.")
        XCTAssertEqual(LinksInspectorToolbarButton.systemImage(on: .phone), "link")
        XCTAssertEqual(LinksInspectorToolbarButton.help(isShown: false), "Show Inspector")
        XCTAssertEqual(LinksInspectorToolbarButton.help(isShown: true), "Hide Inspector")
    }

    func testMenuShortcutsAreSwiftUIsKeyEquivalents() {
        XCTAssertEqual(KeyCombination(.command, .character("N")).keyboardShortcut, KeyboardShortcut("n", modifiers: .command))
        XCTAssertEqual(KeyCombination([.control, .shift], .named(.tab)).keyboardShortcut, KeyboardShortcut(.tab, modifiers: [.control, .shift]))
        XCTAssertEqual(KeyCombination([], .named(.backspace)).keyboardShortcut, KeyboardShortcut(.delete, modifiers: []))
        XCTAssertNil(KeyCombination(.command, .unknown("NumpadEnter")).keyboardShortcut)
    }

    func testTheEditorTableFollowsTheVaultsChanges() {
        var file = HotkeyFile()
        file.assign([KeyCombination([.command, .control], .character("B"))], to: GraphiteCommand.toggleBold.identifier)
        let editor = EditorKeyCommandTable(table: KeyboardShortcutTable(commands: GraphiteCommand.allCases.map(\.defaults), file: file), platform: .macOS)

        XCTAssertEqual(editor.command(matching: KeyCombination([.command, .control], .character("B"))), .toggleBold)
        XCTAssertNil(editor.command(matching: KeyCombination(.command, .character("B"))))
        XCTAssertEqual(editor.command(matching: KeyCombination(.option, .named(.enter))), .followLink, "⌥↩ follows the link at the cursor, as in Obsidian.")
        XCTAssertTrue(editor.isBound(.toggleItalics, to: KeyCombination(.command, .character("I"))))
    }
}
