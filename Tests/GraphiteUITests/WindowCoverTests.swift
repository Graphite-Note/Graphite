/**
 * File: WindowCoverTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Close Tab (⌘W) leaves the tab behind a sheet, a presentation, a panel or Graphite's own overlay (HUNT-815).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WindowCoverTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func windowActions(cover: WindowCover? = nil, closeOverlay: (() -> Bool)? = nil,
                               uncoverDocuments: (() -> Void)? = nil) -> WindowActions {
        WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {}, showSidebar: {},
                      showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {}, cover: cover, closeOverlay: closeOverlay,
                      uncoverDocuments: uncoverDocuments)
    }

    func testCloseTabClosesTheOverlayInFrontOfTheTabsFirst() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["One.md": "One.", "Two.md": "Two."])
        _ = try await testBed.open("One.md", in: workspace)
        _ = await workspace.open(try VaultPath("Two.md"), placement: .newTab)
        var isPaletteOpen = true, closedOverlays = 0
        let window = windowActions(closeOverlay: {
            guard isPaletteOpen else { return false }
            isPaletteOpen = false
            closedOverlays += 1
            return true
        })
        let closeTab = try XCTUnwrap(workspace.tabMenuActions(window: window).closeTab)

        closeTab()
        XCTAssertFalse(isPaletteOpen)
        closeTab()
        try await waitUntil("the tab in front closes") { workspace.layout.allTabs.count == 1 }

        XCTAssertEqual(closedOverlays, 1)
        XCTAssertEqual(workspace.selection, try VaultPath("One.md"), "Only the second ⌘W closed a tab.")
    }

    /// The find bar took the keyboard behind an open palette or a zoomed picture (HUNT-882).
    func testFindInNoteClosesWhatLiesOverTheNoteFirst() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["One.md": "One."])
        _ = try await testBed.open("One.md", in: workspace)
        let session = try XCTUnwrap(workspace.markdownSession)
        var uncoveredCount = 0
        let window = windowActions(uncoverDocuments: {
            XCTAssertNil(session.findRequest, "The note is uncovered before its find bar is asked for.")
            uncoveredCount += 1
        })

        workspace.findInNote(.find, window: window)
        XCTAssertEqual(uncoveredCount, 1)
        XCTAssertEqual(session.findRequest, .find)

        session.startsEditingWhenShown = false
        workspace.returnKeyboardToActiveNote()
        XCTAssertFalse(session.startsEditingWhenShown, "The note takes no keyboard from the find bar.")
    }

    #if os(macOS)
    func testNoItemActsOnTheTabsWhileASheetCoversThem() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["One.md": "One.", "Two.md": "Two."])
        _ = try await testBed.open("One.md", in: workspace)
        _ = await workspace.open(try VaultPath("Two.md"), placement: .newTab)
        let macWindow = CoveredWindow()
        let cover = WindowCover()
        macWindow.contentView?.addSubview(WindowCoverView(cover: cover))
        let window = windowActions(cover: cover)
        let closeTabChosenBeforeTheSheet = try XCTUnwrap(workspace.tabMenuActions(window: window).closeTab)

        macWindow.sheetOnIt = CoveredWindow()
        NotificationCenter.default.post(name: NSWindow.willBeginSheetNotification, object: macWindow)

        let actions = workspace.tabMenuActions(window: window)
        XCTAssertNil(actions.closeTab)
        XCTAssertNil(actions.closeOtherTabs)
        XCTAssertNil(actions.togglePin)
        XCTAssertNil(actions.moveToOtherSide)
        XCTAssertFalse(workspace.offersOtherPlaces(window: window), "⌃Tab and ⌘1 showed another tab behind the sheet.")
        XCTAssertFalse(cover.leavesTabsToClose())
        window.actOnTabs { XCTFail("The sheet covers the tabs.") }
        closeTabChosenBeforeTheSheet()

        macWindow.sheetOnIt = nil
        NotificationCenter.default.post(name: NSWindow.didEndSheetNotification, object: macWindow)
        XCTAssertNotNil(workspace.tabMenuActions(window: window).closeTab)
        XCTAssertTrue(workspace.offersOtherPlaces(window: window))
        XCTAssertEqual(workspace.layout.allTabs.count, 2)
    }

    /// The panel opened over the window that had the keyboard when the PDF was ready, another vault's perhaps.
    func testThePrintPanelOpensOverTheWindowThatPrints() {
        let printingWindow = CoveredWindow(), windowInFront = CoveredWindow(), cover = WindowCover()
        XCTAssertIdentical(NotePDFPrinting.panelWindow(askedFrom: cover.window, keyWindow: nil, mainWindow: windowInFront), windowInFront)
        printingWindow.contentView?.addSubview(WindowCoverView(cover: cover))
        XCTAssertIdentical(NotePDFPrinting.panelWindow(askedFrom: cover.window, keyWindow: windowInFront, mainWindow: windowInFront), printingWindow)
    }

    func testCloseTabIsForTheTabsOnlyWhileTheirWindowHasTheKeyboard() {
        let window = CoveredWindow(), sheet = CoveredWindow(), popover = CoveredWindow(), presentation = CoveredWindow()
        let colors = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: true)
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: window, window: window), .tab)
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: nil, window: window), .tab)
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: colors, window: window), .panel)
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: presentation, window: window), .nothing)

        sheet.windowUnderIt = window
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: sheet, window: window), .nothing)
        window.sheetOnIt = sheet
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: window, window: window), .nothing)
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: colors, window: window), .nothing)
        window.sheetOnIt = nil

        popover.windowBesideIt = window
        let field = NSTextView(frame: CGRect(x: 0, y: 0, width: 80, height: 20))
        popover.contentView?.addSubview(field)
        popover.makeFirstResponder(field)
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: popover, window: window), .tab)
        field.string = "typed"
        XCTAssertEqual(WindowCover.closeTarget(keyWindow: popover, window: window), .nothing, "Words being typed in a popover stay.")
    }
    #endif
}

#if os(macOS)
/// A window never shown that says which sheet, sheet's window or popover's window it has.
private final class CoveredWindow: NSWindow {
    var sheetOnIt: NSWindow?
    var windowUnderIt: NSWindow?
    var windowBesideIt: NSWindow?

    convenience init() {
        self.init(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
    }

    override var attachedSheet: NSWindow? { sheetOnIt }
    override var sheetParent: NSWindow? { windowUnderIt }
    override var parent: NSWindow? {
        get { windowBesideIt }
        set { windowBesideIt = newValue }
    }
}
#endif
