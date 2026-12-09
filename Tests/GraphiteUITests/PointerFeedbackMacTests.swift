/**
 * File: PointerFeedbackMacTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What the Mac's pointer is told over Graphite's own controls: the tooltip of an icon-only control names it
 *              with the vault's shortcut for its command, a drag's cursor is AppKit's, and the hover highlights draw.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PointerFeedbackMacTests: XCTestCase {
    /// "Back (⌘[)", with the vault's own shortcut, so a rebinding shows in the tooltip; the name alone without one.
    func testTheTooltipNamesTheControlWithTheVaultsShortcut() throws {
        let shortcuts = VaultKeyboardShortcuts(platform: .macOS)
        XCTAssertEqual(CommandHelp.text(title: "Back", shortcut: shortcuts.shownShortcut(for: .goBack)), "Back (⌘[)")
        XCTAssertEqual(CommandHelp.text(title: "New Tab", shortcut: shortcuts.shownShortcut(for: .newTab)), "New Tab (⌘T)")
        XCTAssertEqual(CommandHelp.text(title: "Record Lecture", shortcut: nil), "Record Lecture")

        let rebound = try HotkeyFile(configurationData: Data(#"{"app:go-back":[{"modifiers":["Mod","Alt"],"key":"ArrowLeft"}]}"#.utf8))
        shortcuts.show(.read(rebound))
        XCTAssertEqual(CommandHelp.text(title: "Back", shortcut: shortcuts.shownShortcut(for: .goBack)), "Back (⌥⌘←)")
    }

    /// Each drag's cursor is AppKit's own: resizing a split side by side or one above the other, a corner, and a grip.
    func testEachDragShowsAppKitsCursor() {
        XCTAssertEqual(DragCursor.leftRightResize.cursor, NSCursor.columnResize)
        XCTAssertEqual(DragCursor.upDownResize.cursor, NSCursor.rowResize)
        XCTAssertEqual(DragCursor.openHand.cursor, NSCursor.openHand)
        XCTAssertEqual(DragCursor.closedHand.cursor, NSCursor.closedHand)
        XCTAssertEqual(DragCursor.bottomTrailingResize.cursor, NSCursor.frameResize(position: .bottomRight, directions: .all))
    }

    /// The hover's fill is lighter than the selection's, so the row in use stays the marked one.
    func testTheHoverFillIsLighterThanTheSelection() throws {
        func alpha(_ color: Color) throws -> CGFloat {
            try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB)).alphaComponent
        }
        XCTAssertGreaterThan(try alpha(GraphiteChrome.hoverFill), 0)
        XCTAssertLessThan(try alpha(GraphiteChrome.hoverFill), try alpha(GraphiteChrome.selectedFill))
    }

    /// A bar button with the hover highlight is the Mac's control size, and a list row with it lays out at the list's width.
    func testHoverHighlightedViewsLayOut() {
        let button = NSHostingView(rootView: Button("New Tab", systemImage: "plus") {}
            .labelStyle(.iconOnly)
            .buttonStyle(QuietIconButtonStyle())
            .help("New Tab", command: .newTab))
        button.layoutSubtreeIfNeeded()
        XCTAssertEqual(button.fittingSize.width, GraphiteChrome.minimumTarget, accuracy: 1, "The highlight takes no room of its own.")

        let list = NSHostingView(rootView: List { Text("signals").rowHoverHighlight() }.frame(width: 240, height: 120))
        list.frame = CGRect(x: 0, y: 0, width: 240, height: 120)
        list.layoutSubtreeIfNeeded()
        XCTAssertEqual(list.fittingSize.width, 240, accuracy: 1)
    }
}
#endif
