/**
 * File: LibraryArrivalTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Which side a library folder arrives from, where a document grows from, and which changes of a folder's tiles
 *              are animated.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LibraryArrivalTests: XCTestCase {
    func testAFolderArrivesFromTheWayItWasReached() throws {
        let courses = try VaultPath("Courses"), lecture = try VaultPath("Courses/Lectures"), other = try VaultPath("Courses 2")
        XCTAssertEqual(LibraryFolderDirection.from(.root, to: courses), .inward)
        XCTAssertEqual(LibraryFolderDirection.from(courses, to: lecture), .inward)
        XCTAssertEqual(LibraryFolderDirection.from(lecture, to: .root), .outward)
        XCTAssertEqual(LibraryFolderDirection.from(courses, to: other), .neither)
        XCTAssertEqual(LibraryFolderDirection.from(courses, to: courses), .neither)
    }

    func testADocumentGrowsFromItsTile() {
        let frame = CGRect(x: 100, y: 0, width: 800, height: 1_000)
        let start = LibraryArrivalStart.start(of: .document, from: CGRect(x: 100, y: 0, width: 200, height: 200), into: frame)
        XCTAssertEqual(start.scale, 0.25)
        XCTAssertEqual(start.anchor.x, 0.125, accuracy: 0.001)
        XCTAssertEqual(start.anchor.y, 0.1, accuracy: 0.001)
        XCTAssertEqual(LibraryArrivalStart.start(of: .document, from: nil, into: frame), LibraryArrivalStart(scale: 0.94))
        XCTAssertGreaterThan(LibraryArrivalStart.start(of: .home, from: nil, into: frame).scale, 1)
    }

    func testAFolderOfThousandsDoesNotAnimate() {
        XCTAssertTrue(LibraryGridMotion.animates(from: 40, to: 39))
        XCTAssertFalse(LibraryGridMotion.animates(from: 24_000, to: 23_999))
    }
}

/// A bookmark's row is known by what it points to, so removing one takes its own row away.
final class IdentifiedBookmarkTests: XCTestCase {
    func testRowsKeepTheirIdentityAsAnotherGoes() throws {
        let first = Bookmark.file(try VaultPath("First.md")), second = Bookmark.file(try VaultPath("Second.md"))
        let rows = IdentifiedBookmark.rows(of: [first, second, second])
        XCTAssertEqual(Set(rows.map(\.id)).count, 3)
        XCTAssertEqual(IdentifiedBookmark.rows(of: [second]).map(\.id), [rows[1].id])
    }
}

/// The swipe back goes one page down, and a search, presented over its list, does not slide.
final class FileListPageDepthTests: XCTestCase {
    func testEachPageSlidesBackToTheOneItCameFrom() throws {
        let tags = try XCTUnwrap(FileListPhonePage(listTitle: "Tags", isSearching: false, filesTitle: "Files"))
        let values = try XCTUnwrap(FileListPhonePage(listTitle: "Properties", openedPropertyName: "meal", isSearching: false, filesTitle: "Files"))
        let search = try XCTUnwrap(FileListPhonePage(listTitle: "Tags", isSearching: true, filesTitle: "Files"))
        XCTAssertEqual(tags.depthSwipedBackTo, 0)
        XCTAssertEqual(values.depthSwipedBackTo, tags.depth)
        XCTAssertNil(search.depthSwipedBackTo)
    }
}

/// A note renamed is the same note to its side panels, which keep what they read of it.
final class PanelNoteTests: XCTestCase {
    func testARenameIsNotAnotherNote() throws {
        final class Session {}
        let held = Session(), other = Session()
        let before = PanelNote(session: ObjectIdentifier(held), path: try VaultPath("Untitled.md"))
        XCTAssertTrue(PanelNote(session: ObjectIdentifier(held), path: try VaultPath("Plan.md")).isRenamed(from: before))
        XCTAssertFalse(PanelNote(session: ObjectIdentifier(other), path: try VaultPath("Plan.md")).isRenamed(from: before))
        XCTAssertFalse(before.isRenamed(from: before))
    }
}
