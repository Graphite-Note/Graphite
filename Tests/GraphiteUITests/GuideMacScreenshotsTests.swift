/**
 * File: GuideMacScreenshotsTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Takes the Graphite Guide's pictures of the Mac app, light and dark, from the guide vault itself, in
 *              Graphite's window as the release pass shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 19/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import GraphiteCore
#if canImport(GraphiteFixtures)
import GraphiteFixtures
#endif
@testable import GraphiteUI

/// Docs/Guide-vault-todo.md, sections 2 and 9: the guide's pictures of the Mac, taken from `Guide/Graphite Guide` in the
/// release pass's window (`ReleaseVaultPass`) with Graphite's own Base Color Scheme set to Light or Dark, so they show
/// Graphite as it is now and can be taken again after it changes. A dark picture of the reading view must come from the
/// screen instead (HUNT-363): only Live Preview and bases are taken dark here. Runs only with
/// `GRAPHITE_GUIDE_SCREENSHOTS` naming a folder, where each picture is written as a JPEG; it checks nothing else.
@MainActor
final class GuideMacScreenshotsTests: XCTestCase {
    static let folderVariable = "GRAPHITE_GUIDE_SCREENSHOTS"

    private struct Shot {
        let name: String
        let file: String
        let view: NoteViewMode?
        let appearance: AppearanceMode
    }

    private let shots = [
        Shot(name: "Mac - A drawing in a note, dark", file: "6 Everyday examples/Everyday Electronics/Week 2 - Capacitors.md", view: .livePreview, appearance: .dark),
        Shot(name: "Mac - Recipes gallery, dark", file: "6 Everyday examples/Recipes/Recipes.base", view: nil, appearance: .dark),
        Shot(name: "Mac - Diagrams", file: "4 Making notes look good/Diagrams.md", view: .reading, appearance: .light),
        Shot(name: "Mac - A slide in a lecture note", file: "6 Everyday examples/Everyday Electronics/Week 1 - Voltage and current.md", view: .livePreview, appearance: .light),
        Shot(name: "Mac - Course map canvas", file: "5 Connecting notes/Course map.canvas", view: nil, appearance: .light),
    ]

    func testTakeTheGuidesMacPictures() async throws {
        // Returns rather than skipping: the suites' skip count may not rise (FR-93), and this is not a missing capability.
        guard let folder = ProcessInfo.processInfo.environment[Self.folderVariable] else { return }
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let pass = try await ReleaseVaultPass.open(for: self, vault: FixtureFolders.guideVault)
        // A second of a quiet main thread after each change: pictures load and diagrams draw off it, then arrive on it.
        let quietWatch = MainThreadQuietWatch(window: pass.window, quietStepsToStop: 200)
        for shot in shots {
            pass.workspace.preferences.appearanceMode = shot.appearance
            _ = await pass.workspace.open(try VaultPath(shot.file), placement: .currentTab)
            _ = try await quietWatch.measure({}, until: { pass.workspace.activeDocument.loadedPath?.rawValue == shot.file })
            if let view = shot.view {
                let session = try XCTUnwrap(pass.workspace.markdownSession, shot.file)
                _ = try await quietWatch.measure({ session.viewMode = view })
            }
            let png = try XCTUnwrap(ReleaseVaultWindow.screenshot(of: pass.window))
            let image = try XCTUnwrap(NSBitmapImageRep(data: png))
            let jpeg = try XCTUnwrap(image.representation(using: .jpeg, properties: [NSBitmapImageRep.PropertyKey.compressionFactor: 0.62]))
            try jpeg.write(to: output.appendingPathComponent("\(shot.name).jpg"))
        }
    }
}
#endif
