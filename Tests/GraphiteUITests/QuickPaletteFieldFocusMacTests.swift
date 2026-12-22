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
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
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

    /// The arrows moved the switcher's selection instead of choosing among the input method's candidates, and Escape closed
    /// the switcher instead of the candidates (HUNT-894).
    func testEscapeIsTheInputMethodsWhileItComposesInTheSwitcher() async throws {
        let shown = Shown()
        shown.isPaletteShown = true
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NoteWithPalette(shown: shown, textView: NSTextView()))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the switcher's field has the keyboard") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        let fieldEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
        fieldEditor.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))

        try pressEscape(in: window)
        XCTAssertTrue(shown.isPaletteShown, "The key is the input method's.")
        fieldEditor.unmarkText()
        try pressEscape(in: window)
        XCTAssertFalse(shown.isPaletteShown)
    }

    /// Taken from the application's queue, as a key pressed is, so that it is the application's current event.
    private func pressEscape(in window: NSWindow) throws {
        let escape = "\u{1B}"
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, characters: escape,
                                                   charactersIgnoringModifiers: escape, isARepeat: false, keyCode: 53))
        NSApplication.shared.postEvent(event, atStart: true)
        window.sendEvent(try XCTUnwrap(NSApplication.shared.nextEvent(matching: .keyDown, until: .distantPast, inMode: .default, dequeue: true)))
    }
}
#endif
