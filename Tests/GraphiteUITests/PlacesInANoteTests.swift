/**
 * File: PlacesInANoteTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A link, a bookmark, a block and a search result under one of several headings of the same name go to that heading, not to the first one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PlacesInANoteTests: XCTestCase {
    private static let course = """
    ---
    # Exercises
    topic: signals
    ---
    # Chapter 1
    ## Exercises
    one
    # Chapter 2
    ## Exercises
    two ^second

    ## Sampling theorem
    three
    """

    private func openedWorkspace() async throws -> (workspace: WorkspaceModel, course: VaultPath) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "PlacesInANote", files: ["Course.md": Self.course, "Home.md": "[[Course#Chapter 2#Exercises]]"], for: self).root
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        return (workspace, try VaultPath("Course.md"))
    }

    private func headingLine(of request: HeadingScrollRequest?) throws -> Int? {
        let request = try XCTUnwrap(request)
        return HeadingLocator.lineLocation(ofHeadingWithAnchor: request.anchor, occurrence: request.occurrence, in: Self.course as NSString)
    }

    private var secondExercises: Int { (Self.course as NSString).range(of: "## Exercises\ntwo").location }

    func testALinkAndABookmarkWithTheChapterGoToTheHeadingInThatChapter() async throws {
        let (workspace, course) = try await openedWorkspace()

        await workspace.follow("Course#Chapter 2#Exercises", from: try VaultPath("Home.md"))
        XCTAssertEqual(workspace.selection, course)
        XCTAssertEqual(try headingLine(of: workspace.headingScrollRequest), secondExercises)

        workspace.headingScrollRequest = nil
        await workspace.open(Bookmark.file(course, subpath: "#Chapter 2#Exercises"))
        XCTAssertEqual(try headingLine(of: workspace.headingScrollRequest), secondExercises)
    }

    /// Obsidian writes Markdown links with their spaces as `%20`, in the heading as well: clicked in the editor or in the list
    /// of outgoing links they go to the heading, as in reading view.
    func testAMarkdownLinkWithAnEncodedHeadingGoesToThatHeading() async throws {
        let (workspace, course) = try await openedWorkspace()
        let samplingTheorem = (Self.course as NSString).range(of: "## Sampling theorem").location

        guard case .note(let target, let isWiki) = LinkLocator.link(in: "[theorem](Course.md#Sampling%20theorem)", at: 3, includesEnd: false) else { return XCTFail("The link is found.") }
        await workspace.follow(target, from: try VaultPath("Home.md"), isWiki: isWiki)
        XCTAssertEqual(workspace.selection, course)
        XCTAssertEqual(try headingLine(of: workspace.headingScrollRequest), samplingTheorem)

        let listed = NoteLinksInspector.OutgoingLink(target: "Course.md#Sampling%20theorem", isWiki: false)
        XCTAssertEqual(listed.followedTarget, target)
        XCTAssertEqual(NoteLinksInspector.OutgoingLink(target: "Course#100%25", isWiki: true).followedTarget, "Course#100%25", "A wikilink is not encoded.")
    }

    func testABlockAndASearchResultGoToTheHeadingAboveThem() async throws {
        let (workspace, course) = try await openedWorkspace()
        let source = Self.course as NSString

        await workspace.follow("Course#^second", from: try VaultPath("Home.md"))
        XCTAssertEqual(try headingLine(of: workspace.headingScrollRequest), secondExercises)

        let foundText = source.range(of: "two")
        await workspace.open(course, at: SearchMatch(excerpt: "two", highlightedRanges: [], location: foundText.location, length: foundText.length))
        XCTAssertEqual(try headingLine(of: workspace.headingScrollRequest), secondExercises)
        XCTAssertEqual(workspace.headingScrollRequest?.textRange, foundText)
    }

    /// Reading view goes to the heading itself when the words found are in the middle of it.
    func testASearchResultInsideAHeadingGoesToThatHeading() async throws {
        let (workspace, course) = try await openedWorkspace()
        let source = Self.course as NSString
        let foundText = source.range(of: "theorem")

        await workspace.open(course, at: SearchMatch(excerpt: "Sampling theorem", highlightedRanges: [], location: foundText.location, length: foundText.length))

        XCTAssertEqual(try headingLine(of: workspace.headingScrollRequest), source.range(of: "## Sampling theorem").location)
    }

    func testAPlaceInTheFrontmatterOrAboveTheFirstHeadingGoesToTheTop() {
        let topOfNote = HeadingLocator.scrollRequest(showing: NSRange(location: 8, length: 3), in: Self.course as NSString)
        XCTAssertEqual(topOfNote.anchor, "")
        XCTAssertEqual(HeadingLocator.scrollRequest(showing: NSRange(location: 1, length: 1), in: "text\n# Heading\n").anchor, "")
        XCTAssertEqual(HeadingLocator.scrollRequest(showing: NSRange(location: 0, length: 0), in: "").anchor, "")
    }
}
