/**
 * File: BaseEmbedPickingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Embedding a base from the editor: the views suggested after `![[Courses.base#`, what choosing one writes,
 *              the list Insert › Base… shows, and the embed it writes in the vault's link style.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class BaseEmbedPickingTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private static let coursesBase = """
    views:
      - type: table
        name: All courses
      - type: cards
        name: This term
      - type: list
        name: This term
    """

    /// The suggestions and the note's text after choosing the first, with the cursor where `|` is in `marked`.
    private func suggestions(typing marked: String) async throws -> (titles: [String], subtitles: [String?], textAfterFirst: String?) {
        let cursor = (marked as NSString).range(of: "|").location
        let text = (marked as NSString).replacingCharacters(in: NSRange(location: cursor, length: 1), with: "")
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Courses.base": Self.coursesBase, "Plans/Weekly.base": "views:\n  - type: table\n    name: Week\n",
                                                                       "Editing.md": text])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        try await testBed.open("Editing.md", in: workspace)
        let session = try XCTUnwrap(workspace.markdownSession)
        let context = try XCTUnwrap(LinkCompletion.context(in: text as NSString, cursor: cursor))
        let items = await CompletionProvider(workspace: workspace, session: session).items(for: context)
        var textAfterFirst: String?
        if let first = items.first {
            let edits = try await first.makeEdits(context)
            textAfterFirst = edits.reduce(text) { written, edit in (written as NSString).replacingCharacters(in: edit.range, with: edit.replacement) }
        }
        return (items.map(\.title), items.map(\.subtitle), textAfterFirst)
    }

    func testAHashAfterABaseSuggestsItsViewsEachOnce() async throws {
        let found = try await suggestions(typing: "![[Courses.base#|")
        XCTAssertEqual(found.titles, ["All courses", "This term"], "The base's views in the file's order; a name used twice is listed once.")
        XCTAssertEqual(found.subtitles, ["Courses.base", "Courses.base"])
        XCTAssertEqual(found.textAfterFirst, "![[Courses.base#All courses]]")
    }

    func testTypingAfterTheHashNarrowsTheViews() async throws {
        let found = try await suggestions(typing: "![[Courses.base#te|")
        XCTAssertEqual(found.titles, ["This term"])
        XCTAssertEqual(found.textAfterFirst, "![[Courses.base#This term]]")
    }

    func testABaseInAFolderSuggestsItsViewsToo() async throws {
        let found = try await suggestions(typing: "![[Plans/Weekly.base#|")
        XCTAssertEqual(found.titles, ["Week"])
        XCTAssertEqual(found.textAfterFirst, "![[Plans/Weekly.base#Week]]")
    }

    func testANoteStillSuggestsItsHeadingsAfterTheHash() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Courses.md": "# Plan\n## Week 1\n", "Editing.md": "[[Courses#"])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        try await testBed.open("Editing.md", in: workspace)
        let session = try XCTUnwrap(workspace.markdownSession)
        let context = try XCTUnwrap(LinkCompletion.context(in: "[[Courses#" as NSString, cursor: 10))
        let items = await CompletionProvider(workspace: workspace, session: session).items(for: context)
        XCTAssertEqual(items.map(\.title), ["Plan", "Week 1"])
    }

    func testViewNamesAreReadFromTheFileInOrderAndAnUnreadableFileHasNone() {
        XCTAssertEqual(CompletionProvider.viewNames(inBaseText: Self.coursesBase), ["All courses", "This term"])
        XCTAssertTrue(CompletionProvider.namesABase("Plans/Weekly.BASE"))
        XCTAssertFalse(CompletionProvider.namesABase("Plans/Weekly"))
    }

    func testThePickerListsEachBaseWithEachOfItsViewsInNameOrder() throws {
        let texts: [String: String] = ["Courses.base": Self.coursesBase, "Plans/Weekly.base": "views:\n  - type: table\n    name: Week\n"]
        let paths = [try VaultPath("Plans/Weekly.base"), try VaultPath("Courses.base"), try VaultPath("Broken.base")]
        let choices = BaseEmbedChoices.choices(basePaths: paths) { path in texts[path.rawValue] }
        XCTAssertEqual(choices.map(\.title), ["Broken", "Courses › All courses", "Courses › This term", "Weekly › Week"])
        XCTAssertEqual(choices.map(\.viewName), [nil, "All courses", "This term", "Week"], "A base that cannot be read is listed by its name alone.")
    }

    func testAChosenViewIsEmbeddedByTheNameTheVaultsLinksUse() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Courses.base": Self.coursesBase, "Plans/Weekly.base": "views:\n  - type: table\n    name: Week\n",
                                                                       "Editing.md": ""])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        let choices = await workspace.baseEmbedChoices()
        XCTAssertEqual(choices.map(\.title), ["Courses › All courses", "Courses › This term", "Weekly › Week"])
        let embed = await workspace.baseEmbedText(for: choices[1], in: try VaultPath("Editing.md"))
        XCTAssertEqual(embed, "![[Courses.base#This term]]")
        let weekly = await workspace.baseEmbedText(for: choices[2], in: try VaultPath("Editing.md"))
        XCTAssertEqual(weekly, "![[Weekly.base#Week]]", "A name used once needs no folder, as every link of the vault.")
    }
}
