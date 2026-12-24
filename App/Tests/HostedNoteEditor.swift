/**
 * File: HostedNoteEditor.swift
 * ----------------------------
 * Layer: Tests
 * Description: Opens a note in Live Preview in the hosted workspace and hands tests its text view, its session and its window.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// A note shown in the window of the hosted app, as a person sees it. `close()` takes the window down; the vault is removed
/// after the test.
@MainActor
final class HostedNoteEditor {
    let editor: MarkdownTextView
    let session: MarkdownSession
    let workspace: WorkspaceModel
    let window: UIWindow

    private init(editor: MarkdownTextView, session: MarkdownSession, workspace: WorkspaceModel, window: UIWindow) {
        self.editor = editor
        self.session = session
        self.workspace = workspace
        self.window = window
    }

    var coordinator: NativeMarkdownEditor.Coordinator? { editor.delegate as? NativeMarkdownEditor.Coordinator }

    /// Opens `text` as `Note.md` of a new vault that also holds `otherNotes` and `pictures`, in `viewMode`.
    static func open(_ text: String, otherNotes: [String: String] = [:], pictures: [String: Data] = [:], viewMode: NoteViewMode = .livePreview,
                     for testCase: XCTestCase) async throws -> HostedNoteEditor {
        let vault = try TemporaryVault.make(prefix: "HostedNote", files: ["Note.md": text].merging(otherNotes) { note, _ in note }, for: testCase)
        for (name, picture) in pictures { try picture.write(to: vault.root.appendingPathComponent(name)) }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault.root)
        workspace.store = VaultStore(root: vault.root)
        let index = try VaultIndex(databaseURL: vault.root.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: vault.root)
        let path = try VaultPath("Note.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = viewMode
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        var found: MarkdownTextView?
        try await waitUntil("the note's editor") {
            found = descendants(of: controller.view).first { editor in editor.window != nil && editor.text == session.text && editor.bounds.width > 0 }
            return found != nil
        }
        let editor = try XCTUnwrap(found)
        editor.layoutIfNeeded()
        let hosted = HostedNoteEditor(editor: editor, session: session, workspace: workspace, window: window)
        testCase.addTeardownBlock { @MainActor in hosted.close() }
        return hosted
    }

    func close() {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
    }

    /// Where the characters of `range` are drawn, in the text view's coordinates.
    func rect(of range: NSRange) throws -> CGRect {
        let start = try XCTUnwrap(editor.position(from: editor.beginningOfDocument, offset: range.location))
        let end = try XCTUnwrap(editor.position(from: start, offset: range.length))
        return editor.firstRect(for: try XCTUnwrap(editor.textRange(from: start, to: end)))
    }

    /// A point of the text view, in the window's coordinates.
    func windowPoint(_ point: CGPoint) -> CGPoint { editor.convert(point, to: window) }

    private static func descendants(of parent: UIView) -> [MarkdownTextView] {
        parent.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + descendants(of: child) }
    }
}
#endif
