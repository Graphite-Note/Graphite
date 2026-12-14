/**
 * File: MacFileActionNamesTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: One name for each file action in every Mac menu: Duplicate and Move to Trash, and the note's File menu taking the device's wording.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class MacFileActionNamesTests: XCTestCase {
    #if os(macOS)
    func testOneNamePerFileActionInTheMacsMenus() {
        XCTAssertEqual(VaultEntryAction.makeCopy.title(otherSideTitle: ""), "Duplicate", "As the File menu says it")
        XCTAssertEqual(VaultEntryAction.copyTitle, "Duplicate")
        XCTAssertEqual(VaultEntryAction.deletionTitle(method: .systemTrash), "Move to Trash")
        XCTAssertEqual(VaultEntryAction.deletionTitle(method: .vaultTrash), "Move to Trash")
        XCTAssertEqual(VaultEntryAction.deletionTitle(method: .permanent), "Delete Immediately…")
        XCTAssertEqual(GraphiteCommand.duplicateFile.macMenuTitles, ["Duplicate"])
    }
    #endif

    func testTheNoteFileMenuTakesTheDevicesDeletionWording() throws {
        let path = try VaultPath("Note.md")
        let menu = NoteFileMenu(path: path, openingLink: "", vaultRoot: nil, showFileRecovery: nil, move: {}, deleteTitle: "Move to Trash", delete: {})
        XCTAssertEqual(menu.deleteTitle, "Move to Trash")
        XCTAssertEqual(NoteFileMenu(path: path, openingLink: "", vaultRoot: nil, showFileRecovery: nil, move: {}, delete: {}).deleteTitle,
                       VaultEntryAction.delete.title(otherSideTitle: ""))
    }
}
