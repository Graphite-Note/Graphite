/**
 * File: NoteKeyboardMacTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: On the Mac the keyboard goes to the note of a tab chosen by a key or its tab, comes back to the note when a
 *              palette closes, and waits in the text of a new note no file tree can name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NoteKeyboardMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        TabTestBed.close(windows)
        windows = []
    }

    private func show(_ bed: TabTestBed) async throws -> NSWindow {
        let window = TabTestBed.window(width: 900, showing: WorkspacePanes(workspace: bed.workspace, showsLinksInspector: .constant(false),
                                                                           create: { _ in }, showQuickSwitcher: {}))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("a note's editor shows") { !TabTestBed.shownNoteTitles(in: window).isEmpty }
        return window
    }

    private func textWithKeyboard(in window: NSWindow) -> String? { (window.firstResponder as? MarkdownMacTextView)?.string }

    func testTheNextTabsNoteTakesTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let window = try await show(bed)
        bed.workspace.activateNeighborTab(forward: true)
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
        bed.workspace.activateTab(atPosition: 1)
        try await waitUntil("Beta has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Beta") == true }
        await bed.workspace.closeTab(bed.tabs[1])
        try await waitUntil("the note left has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
    }

    func testAClickedTabTakesTheKeyboardAndAFileOpenedOtherwiseDoesNot() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        await bed.workspace.open(try VaultPath("Alpha.md"))
        XCTAssertFalse(alpha.startsEditingWhenShown, "The file tree opens files this way and keeps the arrow keys.")
        bed.workspace.chooseTab(bed.tabs[0])
        XCTAssertTrue(alpha.startsEditingWhenShown)
        bed.workspace.activateTab(bed.tabs[1])
        XCTAssertFalse(alpha.startsEditingWhenShown, "Left before it was shown: it no longer asks.")
    }

    func testANoteInReadingViewIsLeftAlone() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        alpha.viewMode = .reading
        bed.workspace.chooseTab(bed.tabs[0])
        XCTAssertFalse(alpha.startsEditingWhenShown)
    }

    func testANewNoteWithoutAFileTreeStaysUntitledWithTheCursorInItsText() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha"], for: self)
        await bed.workspace.createUntitledNote(in: nil, namedIn: .fileTreeRow)
        XCTAssertEqual(bed.workspace.selection, try VaultPath("Untitled.md"))
        XCTAssertNil(bed.workspace.fileSheet, "No sheet asks for a name.")
        XCTAssertEqual(bed.workspace.markdownSession?.startsEditingWhenShown, true)
    }

    // MARK: Palettes

    /// HUNT-876: the view behind a palette referred weakly to the window it left, which stops the app when the window
    /// itself is going away.
    func testAWindowCanGoAwayWithAPaletteOpen() {
        weak var goneWindow: NSWindow?
        autoreleasepool {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            let content = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 200)), note = NSTextView(frame: content.bounds)
            window.contentView = content
            content.addSubview(note)
            XCTAssertTrue(window.makeFirstResponder(note))
            content.addSubview(PaletteKeyboardReturnView())
            goneWindow = window
        }
        XCTAssertNil(goneWindow, "The window went with the palette still in it.")
    }

    @Observable fileprivate final class Shown { var isPaletteShown = false }

    private struct NoteTextView: NSViewRepresentable {
        let textView: NSTextView
        func makeNSView(context: Context) -> NSTextView { textView }
        func updateNSView(_ view: NSTextView, context: Context) {}
    }

    private struct NoteUnderPalette: View {
        let shown: Shown
        let textView: NSTextView
        @State private var query = ""

        var body: some View {
            NoteTextView(textView: textView)
                .overlay {
                    if shown.isPaletteShown {
                        PaletteOverlay(close: { shown.isPaletteShown = false }) {
                            QuickPalette(prompt: "Find", query: $query, items: [], emptyMessage: "None", close: { shown.isPaletteShown = false })
                        }
                    }
                }
        }
    }

    func testAClosedPaletteGivesTheKeyboardBackToTheNote() async throws {
        let shown = Shown()
        let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        let window = TabTestBed.window(width: 700, height: 400, showing: NoteUnderPalette(shown: shown, textView: textView))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the note is in the window") { textView.window === window }
        XCTAssertTrue(window.makeFirstResponder(textView))
        shown.isPaletteShown = true
        try await waitUntil("the palette's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        shown.isPaletteShown = false
        try await waitUntil("the note has the keyboard again") { window.firstResponder === textView }
    }

    private struct NoteUnderZoomedPicture: View {
        let shown: Shown
        let textView: NSTextView
        let picture: URL

        var body: some View {
            NoteTextView(textView: textView)
                .overlay {
                    if shown.isPaletteShown { ImageZoomOverlay(location: picture, title: picture.lastPathComponent) { shown.isPaletteShown = false } }
                }
        }
    }

    /// The zoom has no field: once it closed, the window's hosting view kept the keyboard and typing did nothing.
    func testAClosedZoomedPictureGivesTheKeyboardBackToTheNote() async throws {
        let shown = Shown()
        let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        let picture = try TemporaryVault.make(prefix: "ZoomKeyboard", for: self).root.appendingPathComponent("Missing.png")
        let window = TabTestBed.window(width: 700, height: 400, showing: NoteUnderZoomedPicture(shown: shown, textView: textView, picture: picture))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the note is in the window") { textView.window === window }
        XCTAssertTrue(window.makeFirstResponder(textView))
        shown.isPaletteShown = true
        try await waitUntil("the zoom has the keyboard") { window.firstResponder !== textView }
        shown.isPaletteShown = false
        try await waitUntil("the note has the keyboard again") { window.firstResponder === textView }
    }

    private struct PanesUnderPalette: View {
        let workspace: WorkspaceModel
        let shown: Shown
        let overview: TabOverviewModel
        @State private var query = ""

        var body: some View {
            NavigationStack {
                WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            }
            .modifier(TabOverviewLayer(model: overview, overview: TabOverviewOverlay(model: overview, workspace: workspace),
                                       dismissed: workspace.returnKeyboardToActiveNote))
            .overlay {
                if shown.isPaletteShown {
                    PaletteOverlay(close: { shown.isPaletteShown = false }) {
                        QuickPalette(prompt: "Find", query: $query, items: [], emptyMessage: "None", close: { shown.isPaletteShown = false })
                    }
                }
            }
        }
    }

    /// Alpha and Beta in tabs, Beta in front, in a window that can show a palette and the tab overview over them.
    private func showPanesUnderPalette() async throws -> (bed: TabTestBed, shown: Shown, overview: TabOverviewModel, window: NSWindow) {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let shown = Shown(), overview = TabOverviewModel(clock: bed.workspace.clock)
        let window = TabTestBed.window(width: 900, showing: PanesUnderPalette(workspace: bed.workspace, shown: shown, overview: overview))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("Beta shows") { TabTestBed.shownNoteTitles(in: window) == ["Beta"] }
        return (bed, shown, overview, window)
    }

    /// ⌃Tab under the quick switcher gave the keyboard to the note behind it: the words typed next went into that note.
    func testATabChosenUnderAPaletteTakesTheKeyboardOnlyOnceThePaletteHasGone() async throws {
        let (bed, shown, _, window) = try await showPanesUnderPalette()
        shown.isPaletteShown = true
        try await waitUntil("the palette's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        bed.workspace.activateNeighborTab(forward: true)
        XCTAssertTrue(alpha.startsEditingWhenShown)
        try await waitUntil("Alpha's editor has asked for the keyboard") {
            TabTestBed.layOut(window)
            return !alpha.startsEditingWhenShown
        }
        XCTAssertEqual((window.firstResponder as? NSTextView)?.isFieldEditor, true, "The palette keeps the keyboard.")
        shown.isPaletteShown = false
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
    }

    /// Escape and Done left the keyboard with nobody, and ⌘W and ⌃Tab gave it to the note under the overview.
    func testTheTabOverviewGivesTheKeyboardToTheNoteInFrontWhenItIsLeft() async throws {
        let (bed, _, overview, window) = try await showPanesUnderPalette()
        bed.workspace.presentTabOverview(overview)
        try await waitUntil("the overview covers the note") {
            TabTestBed.layOut(window)
            guard let content = window.contentView else { return false }
            return Self.showsKeyboardReturn(in: content)
        }
        let alpha = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        bed.workspace.activateTab(atPosition: 0)
        try await waitUntil("Alpha's editor has asked for the keyboard") {
            TabTestBed.layOut(window)
            return !alpha.startsEditingWhenShown
        }
        XCTAssertNil(textWithKeyboard(in: window), "What is typed is for the overview's search.")
        overview.dismiss()
        try await waitUntil("Alpha has the keyboard") { self.textWithKeyboard(in: window)?.hasPrefix("# Alpha") == true }
    }

    /// A window with an earlier note that has the keyboard, the overview's search and the note chosen later, with the tab
    /// overview and then a palette over them.
    private func windowUnderTwoCovers() -> (earlier: NSTextView, search: NSTextView, chosen: NSTextView,
                                            overview: PaletteKeyboardReturnView, palette: PaletteKeyboardReturnView, window: NSWindow) {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        windows.append(window)
        let texts = (0..<3).map { _ in NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 100)) }
        for text in texts { window.contentView?.addSubview(text) }
        let overview = PaletteKeyboardReturnView(), palette = PaletteKeyboardReturnView()
        window.makeFirstResponder(texts[0])
        window.contentView?.addSubview(overview)
        window.makeFirstResponder(texts[1])
        window.contentView?.addSubview(palette)
        window.makeFirstResponder(nil)
        return (texts[0], texts[1], texts[2], overview, palette, window)
    }

    /// ⌃Tab in a palette over Show All Tabs, then Escape, gave the keyboard to the note under the overview (HUNT-881).
    func testANoteChosenUnderAPaletteOverTheOverviewWaitsForBothToGo() async throws {
        let (_, search, chosen, overview, palette, window) = windowUnderTwoCovers()
        XCTAssertTrue(PaletteKeyboardReturnView.keepsKeyboard(from: chosen))
        palette.removeFromSuperview()
        try await waitUntil("the overview's search has the keyboard") { window.firstResponder === search }
        window.makeFirstResponder(nil)
        overview.removeFromSuperview()
        try await waitUntil("the chosen note has the keyboard") { window.firstResponder === chosen }
    }

    func testThePaletteGivesTheKeyboardBackWhenTheOverviewUnderItWentFirst() async throws {
        let (earlier, _, _, overview, palette, window) = windowUnderTwoCovers()
        overview.removeFromSuperview()
        window.makeFirstResponder(nil)
        palette.removeFromSuperview()
        try await waitUntil("the note has the keyboard") { window.firstResponder === earlier }
    }

    private static func showsKeyboardReturn(in view: NSView) -> Bool {
        view is PaletteKeyboardReturnView || view.subviews.contains { subview in showsKeyboardReturn(in: subview) }
    }
}
#endif
