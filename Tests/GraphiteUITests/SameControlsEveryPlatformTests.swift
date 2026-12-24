/**
 * File: SameControlsEveryPlatformTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Controls that do the same thing are named alike on the Mac, the iPad and the iPhone: the New menu's list,
 *              the inspector's tab names, the calendar panel's name.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
import XCTest
@testable import GraphiteUI

final class SameControlsEveryPlatformTests: XCTestCase {
    func testTheMacsNewMenuListsTheNewPickersItemsAsCommands() {
        XCTAssertEqual(CreatableItem.document(.note).menuTitle, "New Note")
        XCTAssertEqual(CreatableItem.folder.menuTitle, "New Folder")
        XCTAssertEqual(CreatableItem.pictureFromPhotos.menuTitle, "Image from Photos…")
        XCTAssertEqual(CreatableItem.importFromAnotherApp.menuTitle, "Import from Another App…")
        let offered = CreatableItem.offered(firstKind: .note, isEnabled: { _ in true }, canScanDocuments: false, canTakePhoto: false)
        let items = offered.large + offered.others
        XCTAssertTrue(items.contains(.document(.canvas)), "A canvas is made and arranged on every platform.")
        XCTAssertTrue(items.contains(.pictureFromPhotos))
        XCTAssertFalse(items.contains(.scanDocuments) || items.contains(.takePhoto), "Only where there is a camera.")
        #if os(macOS)
        XCTAssertFalse(items.contains(.document(.notebook)), "The Mac has no pen to write in a notebook.")
        #endif
    }

    func testTheInspectorsTabsHaveTheirShortNamesOnEveryPlatform() {
        XCTAssertEqual(NoteLinksInspector.InspectorPanel.outgoingLinks.tabTitle, "Links")
        XCTAssertEqual(NoteLinksInspector.InspectorPanel.tags.tabTitle, "Tags")
        XCTAssertEqual(CorePlugin.tags.systemImage, SidebarPanel.tags.systemImage, "The inspector's Tags and the sidebar's share a symbol.")
    }

    func testTheCalendarPanelIsCalledCalendarOnEveryPlatform() {
        XCTAssertEqual(FileListPhoneTab(choice: 0, panel: .calendar).title, SidebarPanel.calendar.title)
        XCTAssertEqual(SidebarPanel.calendar.title, "Calendar")
    }
}
