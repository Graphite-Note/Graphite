/**
 * File: LibraryScrollPlacesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Which folders of the library come back as they were scrolled: the folders around the one shown on the way
 *              up, and none that is opened from the folder around it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LibraryScrollPlacesTests: XCTestCase {
    private let places = LibraryScrollPlaces()

    /// A grid writes its place as it leaves the window, once the library has moved on.
    private func show(_ shownFolder: VaultPath, after folder: VaultPath, leftAt place: LibraryScrollPlace?, fromItsTop: Bool = false) {
        places.prepare(toShow: shownFolder, after: folder, fromItsTop: fromItsTop)
        places.remember(place, in: folder)
    }

    private func place(at rawPath: String) throws -> LibraryScrollPlace {
        LibraryScrollPlace(topTile: try VaultPath(rawPath), distanceBelowTileTop: 12)
    }

    func testFoldersOnTheWayUpAreAsTheyWereLeft() throws {
        let course = try VaultPath("Course"), week = try VaultPath("Course/Week 3")
        let rootPlace = try place(at: "Archive"), coursePlace = try place(at: "Course/Week 1")
        show(course, after: .root, leftAt: rootPlace)
        XCTAssertNil(places.place(in: course))
        show(week, after: course, leftAt: coursePlace)
        show(course, after: week, leftAt: try place(at: "Course/Week 3/Notes.md"))
        XCTAssertEqual(places.place(in: course), coursePlace)
        XCTAssertEqual(places.place(in: .root), rootPlace)
        show(.root, after: course, leftAt: coursePlace)
        XCTAssertEqual(places.place(in: .root), rootPlace)
    }

    func testAFolderOpenedAgainStartsAtItsTop() throws {
        let course = try VaultPath("Course")
        show(course, after: .root, leftAt: nil)
        show(.root, after: course, leftAt: try place(at: "Course/Week 1"))
        show(course, after: .root, leftAt: nil)
        XCTAssertNil(places.place(in: course))
    }

    func testHomeGoesToTheTopOfTheVault() throws {
        let course = try VaultPath("Course")
        show(course, after: .root, leftAt: try place(at: "Archive"))
        show(.root, after: course, leftAt: nil, fromItsTop: true)
        XCTAssertNil(places.place(in: .root))
    }
}
