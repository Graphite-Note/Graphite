/**
 * File: MacWindowChromeTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac's chrome above the page: the row of tabs from a side's second tab, no window tabs of the system's.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

#if os(macOS)
import AppKit
#endif
import XCTest
@testable import GraphiteUI

final class MacWindowChromeTests: XCTestCase {
    func testTheMacShowsARowOfTabsFromASidesSecondTab() {
        func isShown(_ device: SettingsDevice, tabs: Int, split: Bool = false, stacked: Bool = false, library: Bool = false, controls: Bool = false) -> Bool {
            TabBarVisibility.isShown(on: device, tabCount: tabs, isSplit: split, isStacked: stacked, showsLibraryHome: library, holdsDocumentControls: controls)
        }
        XCTAssertFalse(isShown(.mac, tabs: 1), "One tab: the toolbar names its document.")
        XCTAssertTrue(isShown(.mac, tabs: 2))
        XCTAssertTrue(isShown(.mac, tabs: 1, split: true), "Each side of a split keeps its row, with Close This Side.")
        XCTAssertTrue(isShown(.mac, tabs: 1, stacked: true))
        XCTAssertTrue(isShown(.mac, tabs: 1, library: true), "Library mode's home button is in the row.")
        XCTAssertTrue(isShown(.mac, tabs: 1, controls: true), "Write, Undo and Redo would take a row of their own.")
        XCTAssertTrue(isShown(.pad, tabs: 1))
        XCTAssertTrue(isShown(.phone, tabs: 1))
    }

    #if os(macOS)
    @MainActor
    func testGraphitesWindowsHaveNoWindowTabsOfTheSystems() {
        let allowedBefore = NSWindow.allowsAutomaticWindowTabbing
        defer { NSWindow.allowsAutomaticWindowTabbing = allowedBefore }
        NSWindow.allowsAutomaticWindowTabbing = true
        GraphiteApplicationDelegate().applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        XCTAssertFalse(NSWindow.allowsAutomaticWindowTabbing)
    }
    #endif
}
