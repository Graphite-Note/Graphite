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
}
#endif
