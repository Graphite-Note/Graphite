/**
 * File: PropertyFrontmatterEditHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Property changes made outside the note's text (the Properties panel, a cover, Add Property) reach the
 *              editor on screen while it does not have the keyboard: `---` stays three hyphens, the change is one undo
 *              step, and the editor stays where it is scrolled.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class PropertyFrontmatterEditHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testAPanelEditKeepsEveryTripleHyphenAndIsOneUndoStep() async throws {
        let original = "---\ntitle: Trip\n---\nDay one.\n\n---\n\nDay two -- by train.\n"
        let (session, editor) = try await openEditor(on: original)
        editor.resignFirstResponder()
        XCTAssertFalse(editor.isFirstResponder, "the panel's field has the keyboard, not the note")
        let scrollPlace = editor.contentOffset

        session.replaceProperties([NoteProperty(key: "title", value: .text("Lisbon")), NoteProperty(key: "tags", value: .list(["travel"]))])
        let expected = "---\ntitle: Lisbon\ntags:\n  - travel\n---\nDay one.\n\n---\n\nDay two -- by train.\n"
        try await waitUntil("the editor shows the new properties") { editor.text == expected }
        XCTAssertFalse(editor.text.contains("—"), "no hyphens were turned into dashes")
        XCTAssertEqual(session.text, expected)
        XCTAssertEqual(editor.contentOffset, scrollPlace)

        XCTAssertTrue(editor.undoManager?.canUndo == true)
        editor.undoManager?.undo()
        try await waitUntil("undo brings the old properties back") { session.text == original }
        XCTAssertFalse(editor.undoManager?.canUndo == true, "the change was one undo step")
    }

    func testAddDetailsMakesAnEmptyFrontmatterWithItsHyphensIntact() async throws {
        let (session, editor) = try await openEditor(on: "Body.\n")
        editor.resignFirstResponder()
        session.beginAddingPropertyInPanel()
        try await waitUntil("the editor shows the new frontmatter") { editor.text == "---\n---\nBody.\n" }
        XCTAssertEqual(session.text, "---\n---\nBody.\n")
        try session.setCover(try VaultPath("Attachments/Beach.png"))
        try await waitUntil("the cover is written") { editor.text == "---\nbanner: \"[[Attachments/Beach.png]]\"\n---\nBody.\n" }
        XCTAssertFalse(editor.text.contains("—"))
    }

    // MARK: Helpers

    private func openEditor(on noteText: String) async throws -> (MarkdownSession, MarkdownTextView) {
        let directory = try TemporaryVault.make(prefix: "PropertyFrontmatterEdit", files: ["Trip.md": noteText], for: self).root
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        try await waitUntil("the note's editor is on screen") { self.editors(in: controller.view).contains { editor in editor.text == noteText } }
        let editor = try XCTUnwrap(editors(in: controller.view).first { editor in editor.text == noteText })
        return (session, editor)
    }

    private func editors(in view: UIView) -> [MarkdownTextView] {
        view.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + editors(in: child) }.filter { editor in editor.window != nil }
    }
}
#endif
