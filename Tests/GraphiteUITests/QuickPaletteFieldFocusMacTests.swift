/**
 * File: QuickPaletteFieldFocusMacTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: On the Mac the quick switcher's field takes the keyboard when the switcher opens over a note being
 *              written, so the keys typed go to the switcher and not into the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 10/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class QuickPaletteFieldFocusMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
    }

    /// Whether the palette is shown over the note.
    @Observable fileprivate final class Shown {
        var isPaletteShown = false
    }

    /// An AppKit text view, as the Mac's note editor is.
    private struct NoteTextView: NSViewRepresentable {
        let textView: NSTextView
        func makeNSView(context: Context) -> NSTextView { textView }
        func updateNSView(_ view: NSTextView, context: Context) {}
    }

    private struct NoteWithPalette: View {
        let shown: Shown
        let textView: NSTextView
        @State private var query = ""

        var body: some View {
            ZStack {
                NoteTextView(textView: textView)
                if shown.isPaletteShown {
                    QuickPalette(prompt: "Find or create a note…", query: $query, items: [], emptyMessage: "No notes",
                                 close: { shown.isPaletteShown = false })
                }
            }
            .frame(width: 700, height: 400)
        }
    }

    func testTheSwitchersFieldTakesTheKeyboardFromTheNoteBeingWritten() async throws {
        let shown = Shown()
        let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        textView.string = "A periodic signal is a sum of sines."
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NoteWithPalette(shown: shown, textView: textView))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the note's text view is in the window") { textView.window === window }
        XCTAssertTrue(window.makeFirstResponder(textView))

        shown.isPaletteShown = true
        try await waitUntil("the switcher's field takes the keyboard from the note") {
            (window.firstResponder as? NSTextView).map { editor in editor !== textView && editor.isFieldEditor } ?? false
        }
    }
}
#endif
