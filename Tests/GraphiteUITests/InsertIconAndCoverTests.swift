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

        let cover = try XCTUnwrap(entry("Cover", in: entries))
        guard case .submenu(let sources) = cover.content else { return XCTFail("Cover lists the picture's sources") }
        XCTAssertEqual(sources.map(\.title), NoteCoverSource.allCases.map(\.title))
        for source in sources { if case .action(_, let choose) = source.content { choose() } }
        XCTAssertEqual(coverSources, NoteCoverSource.allCases)
    }

    func testWithoutThePickersInsertListsNeither() {
        let entries = EditorContextMenuContent.insertMenuEntries(actions: actions(), editorActions: EditorActions())
        XCTAssertNil(entry("Icon…", in: entries))
        XCTAssertNil(entry("Cover", in: entries))
    }
}
