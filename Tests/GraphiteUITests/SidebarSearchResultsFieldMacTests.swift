/**
 * File: SidebarSearchResultsFieldMacTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: The search field over the Mac sidebar's results keeps the keyboard when its text is deleted.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class SidebarSearchResultsFieldMacTests: XCTestCase {
    @Observable
    final class Search {
        var query = "one"
    }

    private struct Sidebar: View {
        @Bindable var search: Search
        var body: some View {
            SidebarSearchResultsField(query: $search.query, isShown: SidebarSearchResultsFieldPlace.isShown(isMac: true, hasVault: true, query: search.query))
                .frame(width: 300, height: 60)
        }
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.map(textField(in:)).first { found in found != nil } ?? nil
    }

    /// The view reads whether its field has the keyboard in later turns of the run loop.
    private func letTheViewUpdate(_ host: NSView) {
        for _ in 0..<10 {
            RunLoop.main.run(mode: .default, before: .distantPast)
            host.layoutSubtreeIfNeeded()
        }
    }

    /// The field went with its last letter, and what was typed next went nowhere.
    func testTheFieldStaysWhileItIsEmptiedToTypeAnotherSearchAndGoesOnEscape() async throws {
        let search = Search()
        let host = NSHostingView(rootView: Sidebar(search: search))
        let window = PinnedBackingScaleWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.titled], backingScale: 2)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.showInvisibly()
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        func fieldEditor() -> NSTextView? { window.firstResponder as? NSTextView }
        try await waitUntil("the field takes the keyboard", timeoutSeconds: 5) {
            host.layoutSubtreeIfNeeded()
            if let field = Self.textField(in: host), fieldEditor() == nil { window.makeFirstResponder(field) }
            return fieldEditor() != nil
        }
        letTheViewUpdate(host)
        fieldEditor()?.insertText("ab", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitUntil("the letters are searched for", timeoutSeconds: 5) { search.query == "ab" }
        fieldEditor()?.selectAll(nil)
        fieldEditor()?.deleteBackward(nil)
        try await waitUntil("the search is empty", timeoutSeconds: 5) { search.query.isEmpty }
        letTheViewUpdate(host)
        XCTAssertNotNil(Self.textField(in: host))
        fieldEditor()?.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitUntil("the next letter is searched for", timeoutSeconds: 5) { search.query == "x" }

        fieldEditor()?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await waitUntil("Escape clears the search and closes the field", timeoutSeconds: 5) {
            host.layoutSubtreeIfNeeded()
            return search.query.isEmpty && Self.textField(in: host) == nil
        }
    }
}
#endif
