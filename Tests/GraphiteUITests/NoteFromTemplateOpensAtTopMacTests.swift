/**
 * File: NoteFromTemplateOpensAtTopMacTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A note made from a template on the Mac opens at its top, its Properties and title under the window's
 *              bar: the note is made at each text size from 16 to 30, in a short window, in the window's root view.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The Mac's side of issue #401: the iPhone's editor scrolled a new note made from a template to its cursor while the
/// Properties were still estimated. The Mac's editor keeps the line at the top through the insertion and then shows the
/// cursor (`NativeMarkdownEditorMac`, `apply(_:to:)`); in a window as short as this one the cursor, after the Properties,
/// is still on screen, so the note stays at its top. Each text size is the first at that size since the process
/// started, the case that scrolled the iPhone. `GRAPHITE_TEMPLATE_PICTURES` names a folder for a picture of each opening.
@MainActor
final class NoteFromTemplateOpensAtTopMacTests: XCTestCase {
    static let textSizes = Array(16...30)
    static let windowSize = NSSize(width: 1_200, height: 520)

    static let files: [String: String] = [
        ".obsidian/templates.json": #"{"folder": "Templates"}"#,
        "Templates/Recipe.md": "---\ncourse: \nminutes: \nservings: \ncover: \ntags:\n  - recipe\n---\n# {{title}}\n\n## Ingredients\n\n- [ ] \n\n## Steps\n\n1.\n",
        "Weekly menu.md": "# Weekly menu\n\n- Monday: lentil soup\n- Tuesday: pasta with tomatoes\n",
    ]

    func testANoteMadeFromATemplateOpensAtItsTopAtEveryTextSize() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "TemplateTop", files: Self.files, for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil("the vault's index is built", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.open(try VaultPath("Weekly menu.md"), placement: .currentTab)
        MacViewDrawing.drawLargeViewsWithoutTheMetalRenderer()
        let controller = NSHostingController(rootView: GraphiteRootView(workspace: workspace))
        controller.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(Self.windowSize)
        window.showInvisibly()
        addTeardownBlock { @MainActor in
            window.contentViewController = nil
            window.close()
        }
        try await waitUntil("the editor is shown") { Self.editor(in: window)?.string.contains("Monday") == true }
        try await settle(window)
        // The top of a note as this window shows it, taken from the note open before.
        let top = try XCTUnwrap(Self.editor(in: window)?.enclosingScrollView).contentView.bounds.minY

        let template = try VaultPath("Templates/Recipe.md")
        var scrolledOpenings: [String] = []
        for size in Self.textSizes {
            let previousPath = workspace.markdownSession?.path
            workspace.appearance.setBaseFontSize(size)
            await workspace.createNote(fromTemplate: template)
            try await waitUntil("the note made from the template at \(size) is shown") {
                workspace.markdownSession?.path != previousPath
                    && Self.editor(in: window)?.string.contains("## Ingredients") == true
            }
            try await settle(window)
            let textView = try XCTUnwrap(Self.editor(in: window))
            let resting = try XCTUnwrap(textView.enclosingScrollView).contentView.bounds.minY
            try savePicture(of: window, named: "template-top-mac-\(size)")
            if abs(resting - top) > 1 {
                scrolledOpenings.append("text size \(size): scrolled \(resting - top) points past the top")
            }
        }
        XCTAssertEqual(scrolledOpenings, [])
    }

    private static func descendants(of view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }

    private static func editor(in window: NSWindow) -> MarkdownMacTextView? {
        window.contentView.flatMap { content in descendants(of: content).lazy.compactMap { view in view as? MarkdownMacTextView }.first }
    }

    /// Waits until the main thread has been quiet for half a second, the window laid out and drawn.
    private func settle(_ window: NSWindow) async throws {
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 100).measure {}
    }

    private func savePicture(of window: NSWindow, named name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["GRAPHITE_TEMPLATE_PICTURES"], let content = window.contentView else { return }
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }
}
#endif
