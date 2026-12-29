/**
 * File: FileListPhoneNavigationTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: How a phone's file list reaches its other lists and comes back from them: what its ••• menu starts with, one
 *              level back at a time, where a search leads back to, and the bookmarks above the files.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class FileListPhoneNavigationTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    // MARK: The menu

    func testTheMenuStartsWithCalendarTagsAndPropertiesWhileTheirPluginsAreOn() {
        XCTAssertEqual(SidebarPanel.reachedFromMenu(among: SidebarPanel.allCases, listsBookmarksAboveFiles: true), [.calendar, .tags, .properties])
        XCTAssertEqual(SidebarPanel.reachedFromMenu(among: [.files, .properties], listsBookmarksAboveFiles: true), [.properties])
        XCTAssertEqual(SidebarPanel.reachedFromMenu(among: SidebarPanel.allCases, listsBookmarksAboveFiles: false),
                       [.calendar, .tags, .properties, .bookmarks], "The library has no rows to list the bookmarks above.")
        XCTAssertTrue(SidebarPanel.reachedFromMenu(among: [.files], listsBookmarksAboveFiles: true).isEmpty)
    }

    func testShowTagsAndShowPropertiesAreCommandsWithObsidiansIdentifiers() {
        XCTAssertEqual(GraphiteCommand.showTags.identifier, "tag-pane:open")
        XCTAssertEqual(GraphiteCommand.showProperties.identifier, "properties:open")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "tags-show", currently: GraphiteCommand.showTags.title), "Show Tags")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "properties-show", currently: GraphiteCommand.showProperties.title), "Show Properties")
    }

    // MARK: One level back at a time

    func testTheFilesAndASearchStartedFromThemHaveNoWayBack() {
        XCTAssertNil(FileListPhonePage(listTitle: nil, isSearching: false, filesTitle: "Files"))
        XCTAssertNil(FileListPhonePage(listTitle: nil, isSearching: true, filesTitle: "Files"))
    }

    func testAListLeadsBackToTheFilesAndASearchStartedFromItToTheList() throws {
        let tags = try XCTUnwrap(FileListPhonePage(listTitle: "Tags", isSearching: false, filesTitle: "Files"))
        XCTAssertEqual(tags.title, "Tags")
        XCTAssertEqual(tags.backTitle, "Files")
        XCTAssertEqual(tags.backStep, .showFiles)
        let search = try XCTUnwrap(FileListPhonePage(listTitle: "Tags", isSearching: true, filesTitle: "Files"))
        XCTAssertNil(search.title, "The results name themselves.")
        XCTAssertEqual(search.backTitle, "Tags")
        XCTAssertEqual(search.backStep, .endSearch)
    }

    /// The bar said "Files" over a header that said "Properties".
    func testAPropertysValuesLeadBackToThePropertiesAndTheirSearchToTheValues() throws {
        let values = try XCTUnwrap(FileListPhonePage(listTitle: "Properties", openedPropertyName: "mood", isSearching: false, filesTitle: "Files"))
        XCTAssertEqual(values.title, "mood")
        XCTAssertEqual(values.backTitle, "Properties")
        XCTAssertEqual(values.backStep, .closeProperty)
        let search = try XCTUnwrap(FileListPhonePage(listTitle: "Properties", openedPropertyName: "mood", isSearching: true, filesTitle: "Files"))
        XCTAssertEqual(search.backTitle, "mood")
        XCTAssertEqual(search.backStep, .endSearch)
    }

    /// The sidebar goes back to every property at each request, which is a new value also for the panel shown already.
    func testEveryRequestForAPanelIsANewOne() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Text."])
        XCTAssertNil(workspace.sidePanels.lastRequest, "A panel kept from an earlier launch was not asked for.")
        workspace.showSidebarPanel(.properties)
        let firstRequest = workspace.sidePanels.lastRequest
        XCTAssertEqual(firstRequest?.panel, .properties)
        workspace.showSidebarPanel(.properties)
        XCTAssertNotEqual(workspace.sidePanels.lastRequest, firstRequest)
        workspace.showFileTree()
        XCTAssertEqual(workspace.sidePanels.lastRequest?.panel, .files)
    }

    // MARK: Where a search leads back to

    func testASearchTypedOrTappedInTheListInFrontIsTheLists() {
        let list = PhoneSearchStart(query: "", focusRequest: 3, isDocumentInFront: false)
        XCTAssertFalse(PhoneSearchStart(query: "p", focusRequest: 3, isDocumentInFront: false).isAskedForElsewhere(after: list))
        XCTAssertFalse(PhoneSearchStart(query: "", focusRequest: 4, isDocumentInFront: false).isAskedForElsewhere(after: list),
                       "The list pulled down for its search field.")
    }

    func testASearchFromANoteTheQuickSwitcherOrALinkIsNoLists() {
        let note = PhoneSearchStart(query: "", focusRequest: 3, isDocumentInFront: true)
        let tagTapped = PhoneSearchStart(query: "tag:#recipe", focusRequest: 3, isDocumentInFront: true)
        XCTAssertTrue(tagTapped.isAskedForElsewhere(after: note))
        XCTAssertTrue(PhoneSearchStart(query: "tag:#recipe", focusRequest: 3, isDocumentInFront: false).isAskedForElsewhere(after: note),
                      "The list came to the front in the same update.")
        let list = PhoneSearchStart(query: "soup", focusRequest: 3, isDocumentInFront: false)
        XCTAssertTrue(PhoneSearchStart(query: "stew", focusRequest: 4, isDocumentInFront: false).isAskedForElsewhere(after: list))
        XCTAssertFalse(PhoneSearchStart(query: "tag:#recipe", focusRequest: 3, isDocumentInFront: false).isAskedForElsewhere(after: tagTapped),
                       "The list sliding in over the note is no new search.")
        XCTAssertFalse(note.isAskedForElsewhere(after: tagTapped), "Nor is a search that ends.")
    }

    func testTheFilesTakeThePlaceOfTheListUnderASearchThatGoesOn() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Text."])
        workspace.showSidebarPanel(.calendar)
        workspace.showPluginViewInSidebar("some-plugin-view")
        workspace.searchForTag("recipe")
        workspace.showFileTreeUnderSearch()
        XCTAssertEqual(workspace.sidebarSearch.query, "tag:#recipe")
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .files)
        XCTAssertNil(workspace.sidePanels.pluginView)
    }

    /// With the search still presented the bar stayed hidden, and with it the list's title and the way back.
    func testAListAskedForEndsTheSearchAndASearchThatGoesOnDoesNot() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Text."])
        func end(backCount: Int = 0) -> PhoneSearchEnd {
            PhoneSearchEnd(panelRequest: workspace.sidePanels.lastRequest, pluginView: workspace.sidePanels.pluginView?.viewType, backCount: backCount)
        }
        func search() -> PhoneSearchStart {
            PhoneSearchStart(query: workspace.sidebarSearch.query, focusRequest: workspace.searchFocusRequest, isDocumentInFront: false)
        }
        workspace.sidebarSearch.query = "soup"
        var (earlier, typed) = (end(), search())
        workspace.showSidebarPanel(.tags)
        XCTAssertTrue(end().endsSearch(after: earlier, search: search(), earlierSearch: typed))
        XCTAssertFalse(end().endsSearch(after: end(), search: search(), earlierSearch: typed), "A query deleted in the field.")
        XCTAssertTrue(end(backCount: 1).endsSearch(after: end(), search: search(), earlierSearch: typed), "Back to the tags.")

        (earlier, typed) = (end(), search())
        workspace.searchForTag("recipe")
        workspace.showFileTreeUnderSearch()
        XCTAssertFalse(end().endsSearch(after: earlier, search: search(), earlierSearch: typed))

        (earlier, typed) = (end(), search())
        workspace.showFileTree()
        workspace.searchFocusRequest += 1
        XCTAssertFalse(end().endsSearch(after: earlier, search: search(), earlierSearch: typed), "Filter Files asks for the field.")
    }

    // MARK: The bar

    func testBackKeepsItsNameWhereTheTitleHasRoomBesideIt() {
        // "Tags" beside "Files", then a property beside "Properties", on the narrowest iPhone.
        XCTAssertTrue(FileListPhonePage.hasRoomForBackName(barWidth: 320, titleWidth: 38, backNameWidth: 37))
        XCTAssertTrue(FileListPhonePage.hasRoomForBackName(barWidth: 320, titleWidth: 58, backNameWidth: 79))
        XCTAssertFalse(FileListPhonePage.hasRoomForBackName(barWidth: 320, titleWidth: 140, backNameWidth: 79), "The title comes first.")
        XCTAssertTrue(FileListPhonePage.hasRoomForBackName(barWidth: 440, titleWidth: 140, backNameWidth: 79))
    }

    func testTheBarIsAsWideOnIPhoneDuoWhateverStandsBesideTheList() {
        XCTAssertEqual(FileListPhonePage.barWidth(listWidth: 402, leadingInset: 0, trailingInset: 0), 402)
        XCTAssertEqual(FileListPhonePage.barWidth(listWidth: 318, leadingInset: 0, trailingInset: 84), 402, "Closed, the buttons in a column beside the list.")
        XCTAssertEqual(FileListPhonePage.barWidth(listWidth: 230, leadingInset: 0, trailingInset: 172), 402, "The search field left open there.")
        XCTAssertEqual(FileListPhonePage.barWidth(listWidth: 318, leadingInset: 84, trailingInset: 0), 402, "The column at the other side.")
        XCTAssertEqual(FileListPhonePage.barWidth(listWidth: 756, leadingInset: 59, trailingInset: 59), 756, "An iPhone in landscape: the bar has the insets too.")
    }

    // MARK: Bookmarks

    private func bookmarks(count: Int) -> [Bookmark] {
        (0..<count).map { number in Bookmark(fields: ["type": .string("file"), "path": .string("Note \(number).md")]) }
    }

    func testFiveBookmarksShowAndTheOthersOnceAskedFor() {
        XCTAssertEqual(PhoneBookmarkList(bookmarks: bookmarks(count: 5), showsAll: false).shown.count, 5)
        XCTAssertFalse(PhoneBookmarkList(bookmarks: bookmarks(count: 5), showsAll: false).offersShowAll)
        let long = PhoneBookmarkList(bookmarks: bookmarks(count: 12), showsAll: false)
        XCTAssertEqual(long.shown, Array(bookmarks(count: 12).prefix(5)))
        XCTAssertTrue(long.offersShowAll)
        let whole = PhoneBookmarkList(bookmarks: bookmarks(count: 12), showsAll: true)
        XCTAssertEqual(whole.shown.count, 12)
        XCTAssertFalse(whole.offersShowAll)
    }

    /// The iPhone Duo's open display showed Files after Show Bookmarks on the closed one.
    func testAskingForTheBookmarksKeepsThemThePanelChosen() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Text."])
        workspace.showSidebarPanel(.bookmarks)
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .bookmarks)
        XCTAssertNil(workspace.deviceDefaults.object(forKey: SidebarPanelSettingKey.showsBookmarksAboveFiles), "Folded or not is the person's choice.")
    }
}
