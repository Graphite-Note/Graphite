/**
 * File: PropertySuggestionListTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The list under a property's field: every match kept, its height above the keyboard with half a row showing,
 *              the room it keeps while fewer match, and a link written only for the row chosen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

/// Asked for 2026-12-28: "it's kind of annoying how you cannot scroll after that bunch, and they just look so narrow".
@MainActor
final class PropertySuggestionListTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func suggestions(_ count: Int) -> [PropertySuggestions.Suggestion] {
        (0..<count).map { number in PropertySuggestions.Suggestion(text: "value \(number)", fileCount: 1, systemImage: "text.alignleft") }
    }

    func testEveryMatchIsListedAndTheArrowsReachTheLast() async {
        let state = PropertySuggestionState(highlightsFirstSuggestion: true)
        await state.update(query: "val", isFocused: true) { suggestions(300) }
        XCTAssertEqual(state.suggestions.count, 300)
        XCTAssertEqual(state.highlightedIndex, 0)
        state.moveHighlight(by: -1)
        XCTAssertEqual(state.highlighted?.text, "value 299")
        state.moveHighlight(by: 1)
        XCTAssertEqual(state.highlighted?.text, "value 0")
    }

    func testReturnInAnEmptyFieldTakesNoRow() async {
        let state = PropertySuggestionState(highlightsFirstSuggestion: true)
        for query in ["", "[["] {
            await state.update(query: query, isFocused: true) { suggestions(3) }
            XCTAssertTrue(state.isShowing)
            XCTAssertNil(state.highlighted, "Nothing was typed after \"\(query)\".")
        }
        await state.update(query: "[[v", isFocused: true) { suggestions(3) }
        XCTAssertEqual(state.highlightedIndex, 0)
    }

    func testTheRoomStaysWhileFewerMatchAndGoesWithTheList() async {
        let state = PropertySuggestionState(highlightsFirstSuggestion: false)
        await state.update(query: "", isFocused: true) { suggestions(12) }
        await state.update(query: "v", isFocused: true) { suggestions(2) }
        XCTAssertEqual(state.suggestions.count, 2)
        XCTAssertEqual(state.reservedRowCount, 12, "The note under the list does not move at each key.")
        await state.update(query: "vx", isFocused: true) { [] }
        XCTAssertEqual(state.reservedRowCount, 0, "No match, no empty room.")
        await state.update(query: "v", isFocused: true) { suggestions(2) }
        state.clear()
        XCTAssertEqual(state.reservedRowCount, 0)
    }

    func testHalfARowShowsWhereMoreFollowAndAllRowsWhereTheyFit() {
        func rows(_ count: Int, room: CGFloat?) -> CGFloat { (PropertySuggestionListHeight.height(rowCount: count, rowHeight: 50, room: room) - 8) / 50 }
        XCTAssertEqual(PropertySuggestionListHeight.height(rowCount: 0, rowHeight: 50, room: 300), 0)
        XCTAssertEqual(rows(3, room: 300), 3)
        XCTAssertEqual(rows(40, room: 300), 5.5, "292 points are five rows and a half.")
        XCTAssertEqual(rows(40, room: 280), 4.5)
        XCTAssertEqual(rows(40, room: nil), 6.5, "A tall screen still shows the note under the list.")
        XCTAssertEqual(rows(40, room: 60), 1, "The little room of an iPhone on its side.")
        for room in stride(from: CGFloat(60), through: 400, by: 7) {
            XCTAssertLessThanOrEqual(PropertySuggestionListHeight.height(rowCount: 40, rowHeight: 50, room: room), room)
        }
    }

    /// Whether a name is enough was asked of the index for each row, which held the list at 40.
    func testAFilesLinkIsAskedForOnlyWhenItsRowIsChosen() async throws {
        var askedPaths: [VaultPath] = []
        let paths = try (0..<500).map { number in try VaultPath("Photos/IMG_\(4000 + number).png") }
        var vault = PropertySuggestions(vaultTags: { _, _ in [] }, vaultValues: { _, _, _ in [] }, vaultNames: { [] })
        vault.vaultNotes = { _, limit in
            paths.prefix(limit).map { path in PropertySuggestions.Suggestion(text: path.name, fileCount: 0, systemImage: "photo", path: path) }
        }
        vault.linkToFile = { path in askedPaths.append(path); return "[[\(path.name)]]" }
        let lookup = PropertySuggestionLookup(suggestions: vault)
        let found = await lookup.notes("IMG")
        XCTAssertEqual(found.count, 500)
        XCTAssertEqual(askedPaths, [])
        XCTAssertEqual(found.last?.folderText, "Photos")
        let chosen = await lookup.linked(found[321])
        XCTAssertEqual(chosen.link, "[[IMG_4321.png]]")
        XCTAssertEqual(askedPaths, [paths[321]])
    }

    func testEveryPictureOfTheNameTypedIsFoundWithItsFolder() async throws {
        var files = ["Trip.md": "Text."]
        for number in 0..<60 { files["Attachments/IMG_\(4800 + number).png"] = "" }
        let (workspace, _) = try await testBed.openedWorkspace(files: files)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        let found = await workspace.propertySuggestionLookup(linkingFrom: try VaultPath("Trip.md")).notes("IMG")
        XCTAssertEqual(found.count, 60, "Forty were listed, of which eight were shown.")
        XCTAssertEqual(Set(found.map(\.folderText)), ["Attachments"])
        XCTAssertTrue(found.allSatisfy { picture in picture.pictureLocation != nil })
    }
}
