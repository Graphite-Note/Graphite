/**
 * File: InspectorKeptAcrossDocumentsTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: The inspector stays asked for while an empty tab or a file other than a note is in front, and comes back
 *              with the next note.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-14 on the Mac: with the inspector open, a new tab closed it for good, and the note it went back to had none
/// (Docs/Mac-UX-todo.md section 14).
@MainActor
final class InspectorKeptAcrossDocumentsTests: XCTestCase {
    func testHidingTheInspectorWhileNoNoteIsInFrontKeepsItAskedFor() {
        XCTAssertTrue(InspectorHiding.request(afterPresentation: false, showsNote: false, current: true))
        XCTAssertFalse(InspectorHiding.request(afterPresentation: false, showsNote: false, current: false))
    }

    func testClosingOrOpeningTheInspectorBesideANoteIsARequest() {
        XCTAssertFalse(InspectorHiding.request(afterPresentation: false, showsNote: true, current: true))
        XCTAssertTrue(InspectorHiding.request(afterPresentation: true, showsNote: true, current: false))
    }

    /// A note opened in a new tab is in front before SwiftUI reports the inspector it hid for the tab still empty: seen
    /// 2026-12-23, when a note opened in a new tab closed the inspector for good.
    func testTheReportOfAHidingThatComesWithTheNextNoteInFrontIsNoRequest() {
        let hiding = InspectorHiding()
        hiding.isReportAwaited = true
        XCTAssertTrue(hiding.takeReport())
        XCTAssertFalse(hiding.takeReport(), "The next one is the person's own.")
    }

    #if os(macOS)
    func testANoteIsInFrontAlreadyWhileItIsRead() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let workspace = bed.workspace
        XCTAssertTrue(workspace.isNoteInFront)
        workspace.activateTab(bed.tabs[0])
        XCTAssertTrue(workspace.isNoteInFront, "Loaded or not")
        workspace.openNewTab()
        XCTAssertFalse(workspace.isNoteInFront, "An empty tab")
    }

    /// The new tab is empty until the note is read; the inspector went and came back in that moment, and on the Mac it stayed
    /// hidden while the menu said "Hide Inspector" (seen 2026-12-23).
    func testANoteBeingOpenedInANewTabIsInFrontTheWholeTime() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha", "Beta"], for: self)
        let workspace = bed.workspace, path = try VaultPath("Beta.md")
        await workspace.closeTab(bed.tabs[1])
        XCTAssertNil(workspace.layout.tabID(showing: path))
        var isOpening = true, wasNoteAlwaysInFront = true
        let opening = Task { await workspace.open(path, placement: .newTab); isOpening = false }
        while isOpening {
            wasNoteAlwaysInFront = wasNoteAlwaysInFront && workspace.isNoteInFront
            await Task.yield()
        }
        await opening.value
        XCTAssertEqual(workspace.selection, path)
        XCTAssertTrue(wasNoteAlwaysInFront)
    }

    @Observable final class ShownDocument {
        var isNote = true
        var isInspectorAskedFor = true
        let note: MarkdownSession
        init(note: MarkdownSession) { self.note = note }
    }

    private struct Window: View {
        @Bindable var document: ShownDocument
        var body: some View {
            NavigationSplitView { Text("Files") } detail: {
                Text("Document").modifier(InspectorBesideNotes(isAskedFor: $document.isInspectorAskedFor, isNoteInFront: { document.isNote },
                                                                      note: { document.isNote ? document.note : nil }) { _, _ in Text("Links") })
            }
        }
    }

    /// A picture between two notes, passed quickly, as with Next Tab pressed twice.
    func testTheInspectorIsShownAgainAfterAMomentWithoutANoteAndItsCloseIsStillThePersons() async throws {
        let bed = try await TabTestBed.make(notes: ["Alpha"], for: self)
        let document = ShownDocument(note: try XCTUnwrap(bed.workspace.markdownSession))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Window(document: document))
        defer { window.contentView = nil; window.close() }
        func inspector() -> NSSplitViewItem? {
            window.contentView?.layoutSubtreeIfNeeded()
            return Self.splitViewControllers(below: window.contentView).flatMap(\.splitViewItems).first { item in item.behavior == .inspector }
        }
        try await waitUntil("the inspector is shown", timeoutSeconds: 5) { inspector()?.isCollapsed == false }

        document.isNote = false
        try await waitUntil("it is hidden without a note", timeoutSeconds: 5) { inspector()?.isCollapsed == true }
        document.isNote = true
        try await waitUntil("it is back with the note", timeoutSeconds: 5) { inspector()?.isCollapsed == false }
        XCTAssertTrue(document.isInspectorAskedFor)

        try XCTUnwrap(inspector()).isCollapsed = true
        try await waitUntil("a close by hand is a request", timeoutSeconds: 5) { !document.isInspectorAskedFor }
    }

    private static func splitViewControllers(below view: NSView?) -> [NSSplitViewController] {
        guard let view else { return [] }
        return [(view as? NSSplitView)?.delegate as? NSSplitViewController].compactMap { controller in controller }
            + view.subviews.flatMap { subview in splitViewControllers(below: subview) }
    }
    #endif
}
