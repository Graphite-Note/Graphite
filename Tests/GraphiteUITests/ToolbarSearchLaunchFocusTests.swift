/**
 * File: ToolbarSearchLaunchFocusTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The Mac's toolbar search field gives up the keyboard AppKit hands it as a window opens, and any other
 *              first responder keeps it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 12/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-12 in a Debug copy of the Mac app: the window opened with the toolbar's search field holding the keyboard,
/// and the search operators' suggestions open over the window (Docs/Mac-UX-todo.md section 13).
@MainActor
final class ToolbarSearchLaunchFocusTests: XCTestCase {
    func testASearchFieldGivesUpTheKeyboardAndATextFieldKeepsIt() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        let searchField = NSSearchField(frame: NSRect(x: 20, y: 140, width: 200, height: 22))
        let textField = NSTextField(frame: NSRect(x: 20, y: 100, width: 200, height: 22))
        window.contentView?.addSubview(searchField)
        window.contentView?.addSubview(textField)
        window.showInvisibly()
        defer { window.orderOut(nil) }

        XCTAssertTrue(window.makeFirstResponder(textField))
        XCTAssertFalse(ToolbarSearchLaunchFocus.releaseSearchField(in: window), "A plain field keeps the keyboard.")
        XCTAssertTrue((window.firstResponder as? NSText)?.delegate === textField)

        XCTAssertTrue(window.makeFirstResponder(searchField))
        XCTAssertTrue((window.firstResponder as? NSText)?.delegate === searchField, "The search field edits.")
        XCTAssertTrue(ToolbarSearchLaunchFocus.releaseSearchField(in: window), "The search field gives the keyboard up.")
        XCTAssertFalse(window.firstResponder is NSText, "Nothing edits: \(String(describing: window.firstResponder))")
    }
}
#endif
