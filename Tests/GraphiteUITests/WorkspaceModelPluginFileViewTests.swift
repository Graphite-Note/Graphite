import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A file a community plugin shows in a view of its own opens in that view, once, in a tab.
@MainActor
final class WorkspaceModelPluginFileViewTests: XCTestCase {
    private let testBed = CommunityPluginHostTestBed()

    override func tearDown() async throws {
        await testBed.tearDown()
    }

    private static let sketchPluginSource = """
    'use strict';
    const { Plugin, TextFileView } = require('obsidian');
    class SketchView extends TextFileView {
        getViewType() { return 'sketch'; }
        getDisplayText() { return this.file ? this.file.basename : 'Sketch'; }
        setViewData(data) { this.data = data; this.contentEl.setText('Sketch: ' + data.trim()); }
        getViewData() { return this.data; }
        clear() {}
    }
    module.exports = class SketchPlugin extends Plugin {
        onload() {
            this.registerView('sketch', (leaf) => new SketchView(leaf));
            this.registerExtensions(['sketch'], 'sketch');
        }
    };
    """

    func testAFileWithAPluginsExtensionOpensInThePluginsViewAndOpeningItAgainActivatesThatTab() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("sketch-plugin", Self.sketchPluginSource)],
                                                                      files: ["Note.md": "Note.\n", "Drawing.sketch": "lines\n"])
        let host = workspace.communityPlugins
        try await waitUntil("the plugin's extension is known") { host.pluginFileExtensions["sketch"] != nil }
        let sketchPath = try VaultPath("Drawing.sketch")
        XCTAssertTrue(host.mayShowInPluginView(sketchPath))
        XCTAssertFalse(host.mayShowInPluginView(try VaultPath("Note.md")), "Notes stay Graphite's unless a plugin takes them over.")

        let firstTabID = await workspace.open(sketchPath)

        let tabID = try XCTUnwrap(firstTabID)
        let viewIdentifier = try XCTUnwrap(workspace.tabDocuments[tabID]?.pluginViewIdentifier, "The file opens in the plugin's view.")
        XCTAssertEqual(host.pluginView(withIdentifier: viewIdentifier)?.filePath, "Drawing.sketch")
        XCTAssertNil(workspace.tabDocuments[tabID]?.markdownSession)
        let tabCount = workspace.layout.allTabs.count

        _ = await workspace.open(try VaultPath("Note.md"), placement: .newTab)
        let reopenedTabID = await workspace.open(sketchPath)

        XCTAssertEqual(reopenedTabID, tabID, "The file is open in one tab.")
        XCTAssertEqual(workspace.layout.allTabs.count, tabCount + 1)
        XCTAssertEqual(workspace.layout.activeTab.id, tabID)
    }

    /// Share…, a drag and Make a Copy took such a file as it was before the last edits (HUNT-1379).
    func testAPluginsFileViewIsSavedBeforeItsFileIsSharedOrCopied() async throws {
        let vault = try testBed.makeVault(plugins: [("sketch-plugin", Self.sketchPluginSource)], files: ["Note.md": "Note.\n", "Drawings/Drawing.sketch": "lines\n"])
        let workspace = try await testBed.openWorkspace(at: vault, expectedPluginCount: 1)
        let host = workspace.communityPlugins
        await host.setTurnedOnForVault(true)
        try await waitUntil("the plugin's extension is known", timeoutSeconds: 30) { host.pluginFileExtensions["sketch"] != nil }
        _ = await workspace.open(try VaultPath("Drawings/Drawing.sketch"))
        // Changed in the view with no save asked for, as in the seconds before its autosave.
        _ = try await testBed.evaluate("""
            app.workspace.getLeavesOfType('sketch').forEach((leaf) => { leaf.view.getViewData = () => 'lines and circles\\n'; });
            """, in: host)
        let drawing = vault.appendingPathComponent("Drawings/Drawing.sketch")

        try await workspace.saveEditsInEveryWindow(of: [VaultPath("Note.md")])
        XCTAssertEqual(try String(contentsOf: drawing, encoding: .utf8), "lines\n", "Another file leaves the view alone.")
        try await workspace.saveEditsInEveryWindow(of: [VaultPath("Drawings")])
        XCTAssertEqual(try String(contentsOf: drawing, encoding: .utf8), "lines and circles\n")
    }

    /// Text changed last in a plugin's view was lost when its window closed before the view's own autosave (HUNT-469).
    func testAPluginsFileViewIsSavedAsItsWindowCloses() async throws {
        let vault = try testBed.makeVault(plugins: [("sketch-plugin", Self.sketchPluginSource)], files: ["Note.md": "Note.\n", "Drawing.sketch": "lines\n"])
        let workspace = try await testBed.openWorkspace(at: vault, expectedPluginCount: 1)
        let host = workspace.communityPlugins
        await host.setTurnedOnForVault(true)
        try await waitUntil("the plugin's extension is known", timeoutSeconds: 30) { host.pluginFileExtensions["sketch"] != nil }
        _ = await workspace.open(try VaultPath("Drawing.sketch"))
        // Changed in the view with no save asked for, as in the seconds before its autosave.
        _ = try await testBed.evaluate("""
            app.workspace.getLeavesOfType('sketch').forEach((leaf) => { leaf.view.getViewData = () => 'lines and circles\\n'; });
            """, in: host)
        let drawing = vault.appendingPathComponent("Drawing.sketch")
        XCTAssertEqual(try String(contentsOf: drawing, encoding: .utf8), "lines\n")

        _ = await workspace.saveBeforeWindowCloses()

        XCTAssertEqual(try String(contentsOf: drawing, encoding: .utf8), "lines and circles\n")
    }
}
