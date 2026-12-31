/**
 * File: InsertIconAndCoverTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Insert › Icon… and Cover open the pickers of the icon and the cover above the note's title, on every
 *              device: the Mac had no way to add either but typing their properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class InsertIconAndCoverTests: XCTestCase {
    private func actions() -> EditorContextMenuActions {
        EditorContextMenuActions(run: { _ in }, noteState: { ("" as NSString, NSRange()) }, apply: { _ in }, insertBlock: { _ in }, colors: nil,
                                 insertColor: { _, _ in }, linkToNote: {}, template: nil)
    }

    private func entry(_ title: String, in entries: [EditorContextMenuEntry]) -> EditorContextMenuEntry? {
        for entry in entries {
            if entry.title == title { return entry }
            if case .group(let inner) = entry.content, let found = self.entry(title, in: inner) { return found }
        }
        return nil
    }

    func testIconAndCoverOpenTheirPickers() throws {
        var openedIconPicker = false
        var coverSources: [NoteCoverSource] = []
        var menuActions = actions()
        menuActions.addIcon = { openedIconPicker = true }
        menuActions.addCover = { source in coverSources.append(source) }
        let entries = EditorContextMenuContent.insertMenuEntries(actions: menuActions, editorActions: EditorActions())

        let icon = try XCTUnwrap(entry("Icon…", in: entries))
        guard case .action(_, let openIcon) = icon.content else { return XCTFail("Icon… is an action") }
        openIcon()
        XCTAssertTrue(openedIconPicker)

        let cover = try XCTUnwrap(entry("Banner", in: entries))
        guard case .submenu(let sources) = cover.content else { return XCTFail("Cover lists the picture's sources") }
        XCTAssertEqual(sources.map(\.title), NoteCoverSource.allCases.map(\.title))
        for source in sources { if case .action(_, let choose) = source.content { choose() } }
        XCTAssertEqual(coverSources, NoteCoverSource.allCases)
    }

    /// A `/` lists what the Insert menu offers, each cover entry saying that it is one, and choosing one takes the query out.
    func testASlashListsTheIconAndTheCoversAndOpensTheirPickers() async throws {
        var openedIconPicker = false
        var coverSources: [NoteCoverSource] = []
        var menuActions = actions()
        menuActions.addIcon = { openedIconPicker = true }
        menuActions.addCover = { source in coverSources.append(source) }
        let text = "Intro\n/"
        let source = SlashCommandSource(menus: SlashCommandSource.NoteMenus(
            actions: menuActions,
            entries: { actions in EditorContextMenuContent.slashMenuEntries(actions: actions, editorActions: EditorActions()) },
            commandEdit: { _, _, _ in nil }, noteText: { text as NSString }), paletteCommands: { [] })
        let query = try XCTUnwrap(SlashCommandTrigger.query(in: text as NSString, cursor: (text as NSString).length))
        let items = source.items(for: query)
        for title in ["Icon…", "Banner from Photos", "Banner from Files", "Banner from Vault"] {
            let item = try XCTUnwrap(items.first { item in item.title == title }, "\(title) is listed: \(items.map(\.title))")
            let edits = try await item.makeEdits(.slashCommand(query))
            XCTAssertEqual(edits.map(\.range), [NSRange(location: 6, length: 1)], "\(title) takes the / out.")
            XCTAssertEqual(edits.map(\.replacement), [""])
        }
        XCTAssertTrue(openedIconPicker)
        XCTAssertEqual(coverSources, NoteCoverSource.allCases)
    }

    /// The banner is called a cover in Notion, and was in Graphite until 2026-12-31: `/cover` finds it, under its own name.
    func testASlashFindsTheBannerWhenCoverIsTyped() {
        var menuActions = actions()
        menuActions.addIcon = {}
        menuActions.addCover = { _ in }
        let entries = SlashCommandList.entries(
            menuEntries: EditorContextMenuContent.slashMenuEntries(actions: menuActions, editorActions: EditorActions()), paletteCommands: [])
        let banners: Set = ["Banner from Photos", "Banner from Files", "Banner from Vault"]
        for query in ["cover", "cov", "banner"] {
            // For its own name the shorter titles rank first, so the order is not compared.
            XCTAssertEqual(Set(SlashCommandList.ranked(entries, query: query).prefix(3).map(\.entry.title)), banners, "/\(query)")
        }
        XCTAssertTrue(SlashCommandList.ranked(entries, query: "cover").first.map { found in found.match == nil } ?? false, "No letter of the title is highlighted.")
    }

    func testWithoutThePickersInsertListsNeither() {
        let entries = EditorContextMenuContent.insertMenuEntries(actions: actions(), editorActions: EditorActions())
        XCTAssertNil(entry("Icon…", in: entries))
        XCTAssertNil(entry("Banner", in: entries))
    }
}
