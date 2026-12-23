/**
 * File: BasesOfEmbeddedNotesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The note a base's `this` is when the base is written in a note embedded in another one: that note, in the
 *              reading view, in Live Preview and on paper, also when two embedded notes write the same base.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BasesOfEmbeddedNotesTests: XCTestCase {
    /// The notes whose `course` is the note the base is written in.
    private static let notesOfThisCourse = "filters: 'note.course == this.file.basename'\nviews:\n  - type: list\n    name: Notes\n    order: [file.name]\n"
    private var vault: TemporaryVault!
    private var index: VaultIndex!
    private var home: VaultPath!
    private var kitchen: VaultPath!
    private var garden: VaultPath!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "EmbeddedNoteBasesVault", for: self)
        index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        (home, kitchen, garden) = (try VaultPath("Home.md"), try VaultPath("Kitchen.md"), try VaultPath("Garden.md"))
        let block = "```base\n" + Self.notesOfThisCourse + "```\n"
        try vault.writeFile("Kitchen.md", text: block)
        try vault.writeFile("Garden.md", text: block)
        try vault.writeFile("Home.md", text: "![[Kitchen]]\n\n![[Garden]]\n")
        try vault.writeFile("Bread.md", text: "---\ncourse: Kitchen\n---\n")
        try vault.writeFile("Beans.md", text: "---\ncourse: Garden\n---\n")
        try vault.writeFile("Post.md", text: "---\ncourse: Home\n---\n")
        _ = try await index.reconcile(root: vault.root)
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.cacheDirectory) // Best-effort removal of a temporary folder.
    }

    private func context(modelCache: EmbeddedBaseModelCache? = nil) -> BaseEmbedContext {
        BaseEmbedContext(store: VaultStore(root: vault.root), index: index, embeddingNote: home, contentVersion: 0, isIndexComplete: true,
                         open: { _ in }, modelCache: modelCache)
    }

    private func embedded(_ note: VaultPath) -> RenderedBlock {
        .transclusion(id: 0, path: note, heading: nil, body: [.base(id: 1, yaml: Self.notesOfThisCourse)])
    }

    /// Two embedded notes with the same base printed the first note's rows twice.
    func testTheSameBaseInTwoEmbeddedNotesPrintsTheRowsOfEach() async throws {
        let readingVault = try XCTUnwrap(ReadingVault(vault.root, index, store: VaultStore(root: vault.root)))
        let both = RenderedBlock.callout(id: 2, type: "note", title: "Courses", folding: .notFoldable,
                                         body: [embedded(kitchen), embedded(garden), .base(id: 3, yaml: Self.notesOfThisCourse)])
        let printed = await NotePDFBases.nested(in: both, note: home, vault: readingVault, layoutWidth: 500)
        func names(in note: VaultPath?) -> [String]? {
            printed[PrintedBaseKey(source: .inline(Self.notesOfThisCourse), viewName: nil, embeddedNote: note)]?.result.rows.map(\.path.stem)
        }
        XCTAssertEqual(names(in: kitchen), ["Bread"])
        XCTAssertEqual(names(in: garden), ["Beans"], "The garden's base printed the kitchen's notes.")
        XCTAssertEqual(names(in: nil), ["Post"], "The callout's own base is about the printed note.")
    }

    func testLivePreviewsEmbeddedNoteGivesItsBasesThatNote() {
        let environment = LivePreviewEnvironment(root: vault.root, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                 resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil,
                                                 baseContext: context(), notePath: home,
                                                 linksOfNote: { _ in .init(resolve: { _, _ in nil }, follow: { _, _ in }) })
        XCTAssertEqual(environment.environment(ofNoteEmbeddedAt: garden).baseContext?.embeddingNote, garden)
        XCTAssertEqual(environment.baseContext?.embeddingNote, home, "The note's own bases stay about it.")
    }

    #if os(macOS)
    /// The reading view ran the base of an embedded note with the note around it as `this`: the rows of another note, or none.
    func testTheReadingViewRunsAnEmbeddedNotesBaseAboutThatNote() async throws {
        let modelCache = EmbeddedBaseModelCache()
        let blocks = ReadingBlocksView(blocks: [embedded(kitchen)], root: vault.root, textSize: 15, navigate: { _, _ in }, scrollToHeading: { _ in },
                                       openPDF: { _, _ in }, updateProperties: nil)
            .environment(\.baseEmbedContext, context(modelCache: modelCache))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: blocks.frame(width: 500))
        window.showInvisibly()
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        try await waitUntil("the embedded base has its model") { modelCache.modelCount == 1 }
        let identity = EmbeddedBaseView.EmbedIdentity(source: .inline(Self.notesOfThisCourse), embeddingNote: kitchen, viewName: nil)
        let model = modelCache.model(for: identity) {
            XCTFail("The base ran with another note as `this`.")
            return BaseDocumentModel(source: .inline(Self.notesOfThisCourse), contextPath: kitchen, store: VaultStore(root: vault.root), index: index)
        }
        try await waitUntil("the embedded base has its rows") { model.result != nil }
        XCTAssertEqual(model.result?.rows.map(\.path.stem), ["Bread"])
    }
    #endif
}
