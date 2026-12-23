/**
 * File: ListMarkerAndHeadingLevelHostedTests.swift
 * ------------------------------------------------
 * Layer: Tests
 * Description: In the hosted workspace's own text view: a list typed key by key keeps one marker per item, Undo gives a typed marker
 *              back, and Live Preview's headings carry their level for VoiceOver.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class ListMarkerAndHeadingLevelHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        closeWindow()
    }

    private func closeWindow() {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    // MARK: Typed list markers

    /// The keys typed on an iPhone when `- - 200 g flour` was saved, typed key by key with a
    /// pause after each line: one marker per item, as each typed `- ` confirms the one Return put there.
    func testTheRecipeTypedKeyByKeyKeepsOneMarkerPerItem() async throws {
        let (editor, session) = try await openNote("", viewMode: .livePreview)
        try await startEditing(editor, at: 0)
        for line in ["Ingredients\n", "- 6 apples\n", "- 200 g flour\n", "- 100 g butter\n", "Bake 45 minutes at 180 degrees."] {
            typeAsKeyboard(line, in: editor)
            try await waitUntil { session.text == editor.text }
        }
        XCTAssertEqual(session.text, "Ingredients\n- 6 apples\n- 200 g flour\n- 100 g butter\n- Bake 45 minutes at 180 degrees.")
        attachScreenshot(named: "The recipe typed key by key")
    }

    func testEveryKindOfTypedMarkerConfirmsTheContinuedOne() async throws {
        for (lines, expected) in [(["1. one", "\n1. two"], "1. one\n2. two"), (["- [ ] milk", "\n- [ ] eggs"], "- [ ] milk\n- [ ] eggs"),
                                  (["- milk", "\n* eggs"], "- milk\n- eggs")] {
            let (editor, session) = try await openNote("", viewMode: .livePreview)
            try await startEditing(editor, at: 0)
            for line in lines {
                typeAsKeyboard(line, in: editor)
                try await waitUntil { session.text == editor.text }
            }
            XCTAssertEqual(session.text, expected, lines.joined().debugDescription)
        }
    }

    /// Undo after the typed marker was confirmed gives the typed marker back, and a space typed
    /// then stays: the person meant the second marker.
    func testUndoGivesTheTypedMarkerBack() async throws {
        let (editor, session) = try await openNote("- a", viewMode: .livePreview)
        try await startEditing(editor, at: 3)
        for key in ["\n", "-", " "] {
            typeAsKeyboard(key, in: editor)
            try await waitUntil { session.text == editor.text }
        }
        XCTAssertEqual(session.text, "- a\n- ")
        editor.undoManager?.undo()
        try await waitUntil("the undo") { session.text != "- a\n- " }
        XCTAssertEqual(session.text, "- a\n- -", "One Undo gives back the typed marker.")
        XCTAssertEqual(NSMaxRange(editor.selectedRange), 7, "The cursor is after the typed marker.")
        editor.selectedRange = NSRange(location: 7, length: 0)
        typeAsKeyboard(" b", in: editor)
        try await waitUntil { session.text == "- a\n- - b" }
    }

    // MARK: Maths keys

    /// `x` typed right after the Aa panel's α made `\\alphax`; the closing dollar needs no space before it.
    func testALetterTypedAfterAMathsKeyIsKeptApartFromItsCommand() async throws {
        let (editor, session) = try await openNote("$$", viewMode: .source)
        try await startEditing(editor, at: 1)
        let alpha = try XCTUnwrap(MathSymbol.greekLetters.first { symbol in symbol.name == "Alpha" })
        editor.runCommand?(.insertMath(alpha))
        typeAsKeyboard("x", in: editor)
        editor.runCommand?(.insertMath(alpha))
        typeAsKeyboard("+", in: editor)
        try await waitUntil { session.text == editor.text }
        XCTAssertEqual(session.text, "$\\alpha x\\alpha+$")
    }

    // MARK: Headings for VoiceOver

    /// Each heading's text in Live Preview carries its level, which VoiceOver's Headings rotor
    /// moves by; body text carries none.
    func testLivePreviewHeadingsCarryTheirLevelForVoiceOver() async throws {
        let note = "# Recipes\n\nSome text.\n\n### Apple pie\n\nMore text.\n"
        let (editor, _) = try await openNote(note, viewMode: .livePreview)
        let source = note as NSString
        func headingLevel(of text: String) -> Int? {
            editor.textStorage.attribute(.accessibilityTextHeadingLevel, at: source.range(of: text).location, effectiveRange: nil) as? Int
        }
        try await waitUntil("the headings styled") { headingLevel(of: "Recipes") != nil }
        XCTAssertEqual(headingLevel(of: "Recipes"), 1)
        XCTAssertEqual(headingLevel(of: "Apple pie"), 3)
        XCTAssertNil(headingLevel(of: "Some text"))
        XCTAssertNil(headingLevel(of: "More text"))
        // A heading typed into the note gets its level as it is styled.
        try await startEditing(editor, at: source.range(of: "Some").location)
        typeAsKeyboard("## ", in: editor)
        try await waitUntil("the new heading") {
            editor.textStorage.attribute(.accessibilityTextHeadingLevel, at: (editor.text as NSString).range(of: "Some text").location, effectiveRange: nil) as? Int == 2
        }
    }

    // MARK: Helpers

    private func openNote(_ text: String, viewMode: NoteViewMode) async throws -> (MarkdownTextView, MarkdownSession) {
        closeWindow()
        let directory = try TemporaryVault.make(prefix: "ListMarker", files: ["Recipe.md": text], for: self).root
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: directory)
        let path = try VaultPath("Recipe.md")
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
        self.window = window
        try await waitUntil { self.editors(in: controller).contains { editor in editor.text == session.text && editor.bounds.width > 0 } }
        let editor = try XCTUnwrap(editors(in: controller).first { editor in editor.text == session.text })
        editor.layoutIfNeeded()
        return (editor, session)
    }

    private func editors(in controller: UIViewController) -> [MarkdownTextView] {
        descendants(of: controller.view, matching: MarkdownTextView.self).filter { editor in editor.window != nil }
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in
            ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type)
        }
    }

    private func startEditing(_ editor: MarkdownTextView, at location: Int) async throws {
        editor.beginEditing()
        try await waitUntil { editor.isFirstResponder }
        editor.selectedRange = NSRange(location: location, length: 0)
        editor.delegate?.textViewDidChangeSelection?(editor)
    }

    /// Types as the keyboard does: the editor is asked about each character first.
    private func typeAsKeyboard(_ text: String, in editor: MarkdownTextView) {
        for character in text {
            let typedText = String(character)
            if editor.delegate?.textView?(editor, shouldChangeTextIn: editor.selectedRange, replacementText: typedText) != false {
                editor.insertText(typedText)
            }
        }
    }

    private func attachScreenshot(named name: String) {
        guard let window else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
