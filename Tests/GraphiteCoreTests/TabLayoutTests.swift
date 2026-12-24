/**
 * File: TabLayoutTests.swift
 * --------------------------
 * Layer: Tests
 * Description: The tab layout: opening, closing, moving, stacking and saving tabs, and splitting side by side or
 *              one above the other.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.13
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class TabLayoutTests: XCTestCase {
    private func path(_ rawPath: String) throws -> VaultPath { try VaultPath(rawPath) }

    /// Opens `rawPath` in the tab the layout picks for opening "here".
    private func openHere(_ rawPath: String, in layout: inout TabLayout) throws -> UUID {
        let tabID = layout.tabForOpeningHere()
        layout.show(try path(rawPath), inTab: tabID, recordsHistory: true)
        return tabID
    }

    func testANewLayoutHasOneEmptyTab() {
        let layout = TabLayout()
        XCTAssertEqual(layout.groups.count, 1)
        XCTAssertFalse(layout.isSplit)
        XCTAssertNil(layout.activeTab.path)
    }

    func testOpeningHereReplacesTheActiveTabUnlessItIsPinned() throws {
        var layout = TabLayout()
        let firstTab = try openHere("A.md", in: &layout)
        XCTAssertEqual(try openHere("B.md", in: &layout), firstTab, "An unpinned tab changes file.")
        XCTAssertEqual(layout.activeTab.history.entries.map(\.name), ["A.md", "B.md"])
        layout.setPinned(true, tabID: firstTab)
        let secondTab = try openHere("C.md", in: &layout)
        XCTAssertNotEqual(secondTab, firstTab, "A pinned tab keeps its file; a new tab opens beside it.")
        XCTAssertEqual(layout.focusedGroup.tabs.map { tab in tab.path?.name }, ["B.md", "C.md"])
        XCTAssertEqual(layout.tabID(showing: try path("B.md")), firstTab)
    }

    /// A file is loaded into a new tab before the tab is shown: an empty tab in front showed "No file is open" meanwhile.
    func testATabAddedBehindTheFrontLeavesTheActiveTabWhereItIs() throws {
        var layout = TabLayout()
        let shownTab = try openHere("A.md", in: &layout)
        let filledTab = layout.addTab(becomesActive: false)
        XCTAssertEqual(layout.activeTab.id, shownTab)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [shownTab, filledTab], "It stands beside the one in front.")
        layout.setPinned(true, tabID: shownTab)
        let tabForPinned = layout.tabForOpeningHere(becomesActive: false)
        XCTAssertNotEqual(tabForPinned, shownTab)
        XCTAssertEqual(layout.activeTab.id, shownTab)
    }

    func testOpeningToTheRightCreatesTheSplitAndReusesItsEmptyTab() throws {
        var layout = TabLayout()
        let noteTab = try openHere("Notes.md", in: &layout)
        let rightTab = layout.tabForOpeningInOtherGroup()
        XCTAssertTrue(layout.isSplit)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [rightTab])
        layout.show(try path("Slides.pdf"), inTab: rightTab, recordsHistory: true)
        layout.focus(tabID: noteTab)
        let secondRightTab = layout.tabForOpeningInOtherGroup()
        XCTAssertNotEqual(secondRightTab, rightTab, "A tab with a file is not replaced; a new tab opens there.")
        XCTAssertEqual(layout.groups.count, TabLayout.maximumGroupCount, "There are at most two groups.")
        XCTAssertEqual(layout.focusedGroup.tabs.count, 2)
    }

    func testShowingATabOnTheOtherSideKeepsFocus() throws {
        var layout = TabLayout()
        let noteTab = try openHere("Notes.md", in: &layout)
        let pdfTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("Slides.pdf"), inTab: pdfTab, recordsHistory: true)
        let otherRightTab = layout.addTab(showing: try path("Other.md"))
        layout.focus(tabID: noteTab)
        layout.activateWithoutFocus(tabID: pdfTab)
        XCTAssertEqual(layout.activeTab.id, noteTab, "The note's side stays focused.")
        XCTAssertEqual(layout.groups[1].activeTabID, pdfTab)
        XCTAssertNotEqual(layout.groups[1].activeTabID, otherRightTab)
    }

    func testClosingATabActivatesItsRightNeighborThenItsLeft() throws {
        var layout = TabLayout()
        let first = try openHere("A.md", in: &layout)
        let second = layout.addTab(showing: try path("B.md"))
        let third = layout.addTab(showing: try path("C.md"))
        layout.focus(tabID: second)
        layout.closeTab(second)
        XCTAssertEqual(layout.activeTab.id, third)
        layout.closeTab(third)
        XCTAssertEqual(layout.activeTab.id, first)
        layout.closeTab(first)
        XCTAssertEqual(layout.focusedGroup.tabs.count, 1, "The last group keeps one empty tab.")
        XCTAssertNil(layout.activeTab.path)
        XCTAssertEqual(layout.closedPaths.map(\.name), ["B.md", "C.md", "A.md"])
    }

    func testAnEmptyTabContinuingAClosedTabsHistoryAddsTheNextFileAfterIt() throws {
        var layout = TabLayout()
        let leftTab = try openHere("A.md", in: &layout)
        layout.show(try path("B.md"), inTab: leftTab, recordsHistory: true)
        let groupID = try XCTUnwrap(layout.group(containing: leftTab)?.id)

        // The phone's Home: an empty tab in front, then the file's tab closed.
        let emptyTab = layout.addTab(inGroup: groupID, continuedHistory: layout.tab(withID: leftTab)?.history)
        layout.closeTab(leftTab)

        XCTAssertEqual(layout.activeTab.id, emptyTab)
        XCTAssertNil(layout.activeTab.path, "The tab is empty: nothing opens from its history.")
        XCTAssertEqual(layout.activeTab.history.entries.map(\.name), ["A.md", "B.md"])
        XCTAssertEqual(layout.closedPaths.map(\.name), ["B.md"])
        XCTAssertEqual(layout.saved.groups.first?.tabs.map(\.path), [nil], "The history is not saved with the tab.")
        layout.show(try path("C.md"), inTab: emptyTab, recordsHistory: true)
        XCTAssertEqual(layout.activeTab.history.entries.map(\.name), ["A.md", "B.md", "C.md"])
        XCTAssertEqual(layout.historyTarget(ofTab: emptyTab, steps: -1)?.name, "B.md", "Back from C goes to the closed file.")
    }

    func testClosingTheLastTabOfASplitGroupClosesTheSplit() throws {
        var layout = TabLayout()
        let leftTab = try openHere("Notes.md", in: &layout)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("Slides.pdf"), inTab: rightTab, recordsHistory: true)
        layout.closeTab(rightTab)
        XCTAssertFalse(layout.isSplit)
        XCTAssertEqual(layout.activeTab.id, leftTab)
        XCTAssertEqual(layout.popClosedPath { _ in true }, try path("Slides.pdf"))
        XCTAssertNil(layout.popClosedPath { _ in true })
    }

    func testReopeningSkipsFilesThatAreOpenAgain() throws {
        var layout = TabLayout()
        let tab = try openHere("A.md", in: &layout)
        layout.addTab(showing: try path("B.md"))
        layout.closeTab(tab)
        _ = try openHere("A.md", in: &layout)
        XCTAssertNil(layout.popClosedPath { _ in true }, "A.md is open again, so there is nothing to reopen.")
    }

    /// HUNT-539: a note closed on one side of the split was passed over while the other side still showed it.
    func testReopeningBringsBackANoteStillOpenOnTheOtherSide() throws {
        var layout = TabLayout()
        _ = try openHere("A.md", in: &layout)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("A.md"), inTab: rightTab, recordsHistory: true)
        layout.addTab(showing: try path("B.md"))
        layout.closeTab(rightTab)

        XCTAssertTrue(layout.canReopenClosedTab)
        XCTAssertEqual(layout.popClosedPath { _ in true }, try path("A.md"))
        XCTAssertFalse(layout.canReopenClosedTab)
    }

    /// A canvas shows once in a window, so one open on the other side has nothing to reopen.
    func testReopeningSkipsACanvasOpenOnTheOtherSide() throws {
        var layout = TabLayout()
        let leftTab = try openHere("Board.canvas", in: &layout)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("B.md"), inTab: rightTab, recordsHistory: true)
        layout.closeTab(leftTab)
        layout.addTab(showing: try path("Board.canvas"))
        layout.openOtherGroup()

        XCTAssertFalse(layout.canReopenClosedTab)
    }

    /// HUNT-610: the graph's tab, and a plugin's view, came back from a relaunch unpinned.
    func testAPinnedViewStaysPinnedAndAnEmptyTabDoesNot() throws {
        let board = SavedTabLayout.PluginView(viewType: "kanban", state: "{}")
        let saved = SavedTabLayout(groups: [SavedTabLayout.Group(tabs: [SavedTabLayout.Tab(path: nil, isPinned: true, coreView: "graph"),
                                                                        SavedTabLayout.Tab(path: nil, isPinned: true, pluginView: board),
                                                                        SavedTabLayout.Tab(path: nil, isPinned: true)], activeTabIndex: 0)],
                                   focusedGroupIndex: 0, splitFraction: 0.5)

        let restored = TabLayout(saved: saved) { _ in true }

        XCTAssertEqual(restored.allTabs.map(\.isPinned), [true, true, false])
    }

    /// HUNT-198: a file deleted in another app used to be popped and fail to open, and the
    /// entry was gone; the closed tab before it is reopened instead.
    func testReopeningSkipsAClosedFileThatWasDeletedElsewhereAndReopensTheNextOne() throws {
        var layout = TabLayout()
        let firstTab = try openHere("A.md", in: &layout)
        let secondTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("B.md"), inTab: secondTab, recordsHistory: true)
        layout.closeTab(firstTab)
        layout.closeTab(secondTab)
        XCTAssertEqual(layout.closedPaths.map(\.name), ["A.md", "B.md"])

        let reopened = layout.popClosedPath { closedPath in closedPath.name != "B.md" }

        XCTAssertEqual(reopened?.name, "A.md")
        XCTAssertEqual(layout.closedPaths, [], "B.md is dropped, not kept for another try.")
    }

    func testReopeningIsOfferedOnlyWhileSomeClosedFileIsNotOpenAgain() throws {
        var layout = TabLayout()
        XCTAssertFalse(layout.canReopenClosedTab)
        let tab = try openHere("A.md", in: &layout)
        layout.addTab(showing: try path("B.md"))
        layout.closeTab(tab)
        XCTAssertTrue(layout.canReopenClosedTab)
        _ = try openHere("A.md", in: &layout)
        XCTAssertFalse(layout.canReopenClosedTab, "A.md is open again, so the command would do nothing.")
    }

    /// HUNT-197: a stacked side shows all its tabs, so none of them may be taken for hidden.
    func testAStackedSideShowsEveryTabAndAPlainSideItsActiveTabOnly() throws {
        var layout = TabLayout()
        let firstTab = try openHere("A.md", in: &layout)
        layout.addTab(showing: try path("B.md"))
        layout.addTab(showing: try path("C.md"))
        let groupID = layout.focusedGroupID
        XCTAssertEqual(layout.shownTabIDs, [layout.activeTab.id])
        layout.setStacked(true, inGroup: groupID)
        XCTAssertEqual(layout.shownTabIDs, Set(layout.focusedGroup.tabs.map(\.id)))
        XCTAssertTrue(layout.shownTabIDs.contains(firstTab))
        XCTAssertEqual(layout.shownTabIDs.count, 3)
    }

    func testClosingOtherTabsKeepsPinnedTabs() throws {
        var layout = TabLayout()
        let pinned = try openHere("Pinned.md", in: &layout)
        layout.setPinned(true, tabID: pinned)
        layout.addTab(showing: try path("B.md"))
        let kept = layout.addTab(showing: try path("C.md"))
        layout.addTab(showing: try path("D.md"))
        let closed = layout.closeOtherTabs(keeping: kept)
        XCTAssertEqual(closed.count, 2)
        XCTAssertEqual(layout.focusedGroup.tabs.map { tab in tab.path?.name }, ["Pinned.md", "C.md"])
        XCTAssertEqual(layout.activeTab.id, kept)
        XCTAssertFalse(layout.focusedGroup.hasOtherTabsToClose(keeping: kept), "Only a pinned tab is left: Close Other Tabs is dimmed.")
        XCTAssertTrue(layout.focusedGroup.hasOtherTabsToClose(keeping: pinned))
    }

    /// Close Other Tabs saves the tabs first; a tab opened meanwhile is not among them and
    /// stays open, rather than being closed unsaved.
    func testClosingOtherTabsClosesOnlyTheTabsSaved() throws {
        var layout = TabLayout()
        let kept = try openHere("Kept.md", in: &layout)
        let saved = layout.addTab(showing: try path("Saved.md"))
        let openedMeanwhile = layout.addTab(showing: try path("New.md"))
        let closed = layout.closeOtherTabs(keeping: kept, onlyClosing: [saved])
        XCTAssertEqual(closed, [saved])
        XCTAssertTrue(layout.focusedGroup.tabs.contains { tab in tab.id == openedMeanwhile })
    }

    func testClosingAGroupReturnsItsTabs() throws {
        var layout = TabLayout()
        _ = try openHere("Notes.md", in: &layout)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("Slides.pdf"), inTab: rightTab, recordsHistory: true)
        let closed = layout.closeGroup(layout.focusedGroupID)
        XCTAssertEqual(closed, [rightTab])
        XCTAssertFalse(layout.isSplit)
        XCTAssertEqual(layout.activeTab.path?.name, "Notes.md")
        let remaining = layout.closeGroup(layout.focusedGroupID)
        XCTAssertEqual(remaining.count, 1)
        XCTAssertNil(layout.activeTab.path, "The last group is left with an empty tab.")
    }

    func testMovingATabToTheOtherGroup() throws {
        var layout = TabLayout()
        let lone = try openHere("Slides.pdf", in: &layout)
        layout.moveTabToOtherGroup(lone)
        XCTAssertTrue(layout.isSplit, "Moving the only tab creates the split.")
        XCTAssertNil(layout.groups[0].activeTab.path, "The group it left keeps an empty tab.")
        XCTAssertEqual(layout.groups[1].tabs.map(\.id), [lone])
        XCTAssertEqual(layout.focusedGroupID, layout.groups[1].id)
        layout.moveTabToOtherGroup(lone)
        XCTAssertFalse(layout.isSplit, "Moving the last tab of a group closes that group.")
        XCTAssertEqual(layout.activeTab.id, lone)
        XCTAssertEqual(layout.focusedGroup.tabs.count, 2)
    }

    func testDraggingATabReordersItsGroup() throws {
        var layout = TabLayout()
        let first = try openHere("A.md", in: &layout)
        let second = layout.addTab(showing: try path("B.md"))
        let third = layout.addTab(showing: try path("C.md"))
        let groupID = layout.focusedGroupID
        layout.moveTab(first, toGroup: groupID, at: 3)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [second, third, first])
        layout.moveTab(first, toGroup: groupID, at: 0)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [first, second, third])
        let rightGroup = layout.openOtherGroup()
        layout.moveTab(second, toGroup: rightGroup, at: 0)
        XCTAssertEqual(layout.groups[1].tabs.first?.id, second)
        XCTAssertEqual(layout.groups[0].tabs.map(\.id), [first, third])
    }

    func testACardDroppedOnAnotherTakesItsPlaceAndTheActiveTabStays() throws {
        var layout = TabLayout()
        let first = try openHere("A.md", in: &layout)
        let second = layout.addTab(showing: try path("B.md"))
        let third = layout.addTab(showing: try path("C.md"))
        let fourth = layout.addTab(showing: try path("D.md"))
        layout.focus(tabID: second)
        layout.moveTab(first, toPlaceOf: third)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [second, third, first, fourth], "From before: after the card it was dropped on.")
        layout.moveTab(fourth, toPlaceOf: second)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [fourth, second, third, first], "From after: before it.")
        XCTAssertEqual(layout.activeTab.id, second, "Moving cards does not change the tab in use.")
        layout.moveTab(third, toPlaceOf: third)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [fourth, second, third, first])
    }

    func testNextAndPreviousTabWrapAround() throws {
        var layout = TabLayout()
        let first = try openHere("A.md", in: &layout)
        let second = layout.addTab(showing: try path("B.md"))
        layout.activateNeighborTab(forward: true)
        XCTAssertEqual(layout.activeTab.id, first)
        layout.activateNeighborTab(forward: false)
        XCTAssertEqual(layout.activeTab.id, second)
        layout.activateTab(atPosition: 8)
        XCTAssertEqual(layout.activeTab.id, second, "A position past the end is the last tab.")
        layout.activateTab(atPosition: 0)
        XCTAssertEqual(layout.activeTab.id, first)
    }

    func testEachTabHasItsOwnHistory() throws {
        var layout = TabLayout()
        let leftTab = try openHere("A.md", in: &layout)
        layout.show(try path("B.md"), inTab: leftTab, recordsHistory: true)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("C.md"), inTab: rightTab, recordsHistory: true)
        XCTAssertNil(layout.historyTarget(ofTab: rightTab, forward: false))
        XCTAssertEqual(layout.historyTarget(ofTab: leftTab, forward: false), try path("A.md"))
        XCTAssertEqual(layout.tab(withID: leftTab)?.history.currentIndex, 1, "Looking does not move.")
        XCTAssertEqual(layout.moveInHistory(ofTab: leftTab, forward: false), try path("A.md"))
        layout.show(try path("A.md"), inTab: leftTab, recordsHistory: false)
        XCTAssertEqual(layout.historyTarget(ofTab: leftTab, forward: true), try path("B.md"))
    }

    func testRenamesAndDeletionsReachEveryTab() throws {
        var layout = TabLayout()
        let leftTab = try openHere("Course/Week 1.md", in: &layout)
        layout.show(try path("Course/Week 2.md"), inTab: leftTab, recordsHistory: true)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("Course/Slides.pdf"), inTab: rightTab, recordsHistory: true)
        layout.replacePrefix(try path("Course"), with: try path("Signals"))
        XCTAssertEqual(layout.tab(withID: leftTab)?.path, try path("Signals/Week 2.md"))
        XCTAssertEqual(layout.tab(withID: leftTab)?.history.entries, [try path("Signals/Week 1.md"), try path("Signals/Week 2.md")])
        XCTAssertEqual(layout.tab(withID: rightTab)?.path, try path("Signals/Slides.pdf"))

        let removed = layout.removeTabs(inside: try path("Signals/Slides.pdf"))
        XCTAssertEqual(removed, [rightTab])
        XCTAssertFalse(layout.isSplit, "The group left empty closes.")
        XCTAssertTrue(layout.closedPaths.isEmpty, "A deleted file cannot be reopened.")
        layout.removeTabs(inside: try path("Signals"))
        XCTAssertNil(layout.activeTab.path)
        XCTAssertEqual(layout.focusedGroup.tabs.count, 1)
    }

    func testAStackedGroupStaysStackedAcrossASaveAndOlderLayoutsReadUnstacked() throws {
        var layout = TabLayout()
        _ = try openHere("A.md", in: &layout)
        let groupID = layout.focusedGroupID
        let unstackedSave = try JSONEncoder().encode(layout.saved)
        XCTAssertFalse(String(decoding: unstackedSave, as: UTF8.self).contains("isStacked"), "An unstacked group saves as before stacking existed.")
        layout.setStacked(true, inGroup: groupID)
        XCTAssertTrue(layout.focusedGroup.isStacked)
        let saved = try JSONDecoder().decode(SavedTabLayout.self, from: try JSONEncoder().encode(layout.saved))
        let restored = TabLayout(saved: saved, fileExists: { _ in true })
        XCTAssertTrue(restored.focusedGroup.isStacked)
        let olderSave = Data(#"{"groups":[{"tabs":[{"path":"A.md","isPinned":false}],"activeTabIndex":0}],"focusedGroupIndex":0,"splitFraction":0.5}"#.utf8)
        let older = TabLayout(saved: try JSONDecoder().decode(SavedTabLayout.self, from: olderSave), fileExists: { _ in true })
        XCTAssertFalse(older.focusedGroup.isStacked)
        let stackedSave = Data(#"{"groups":[{"tabs":[{"path":"A.md","isPinned":false}],"activeTabIndex":0,"isStacked":true}],"focusedGroupIndex":0,"splitFraction":0.5}"#.utf8)
        let stacked = TabLayout(saved: try JSONDecoder().decode(SavedTabLayout.self, from: stackedSave), fileExists: { _ in true })
        XCTAssertTrue(stacked.focusedGroup.isStacked, "The format of a stacked group (ST-19).")
        layout.setStacked(false, inGroup: groupID)
        XCTAssertFalse(layout.focusedGroup.isStacked)
    }

    func testSplitDownPutsTheNewSideBelowAndTurningKeepsBothSides() throws {
        var layout = TabLayout()
        let notes = try openHere("Notes.md", in: &layout)
        XCTAssertEqual(layout.splitDirection, .sideBySide)
        let lowerGroup = layout.split(.aboveAndBelow)
        XCTAssertTrue(layout.isSplit)
        XCTAssertEqual(layout.splitDirection, .aboveAndBelow)
        XCTAssertEqual(layout.focusedGroupID, lowerGroup, "The new side is focused, as after Split right.")
        XCTAssertNil(layout.focusedGroup.activeTab.path)
        let slides = layout.tabForOpeningHere()
        layout.show(try path("Slides.pdf"), inTab: slides, recordsHistory: true)

        XCTAssertEqual(layout.split(.sideBySide), lowerGroup, "Turning a split keeps the focused side.")
        XCTAssertEqual(layout.splitDirection, .sideBySide)
        XCTAssertEqual(layout.groups.map { group in group.tabs.map(\.id) }, [[notes], [slides]], "Turning moves no tab.")
        XCTAssertEqual(layout.split(.sideBySide), layout.groups[0].id, "Split right on a split side by side goes to the other side.")

        layout.split(.aboveAndBelow)
        layout.closeGroup(lowerGroup)
        XCTAssertFalse(layout.isSplit)
        layout.moveTabToOtherGroup(notes)
        XCTAssertEqual(layout.splitDirection, .aboveAndBelow, "A side opened again goes where the last split put it.")
    }

    func testTheSplitDirectionIsSavedOnlyWhenOneAboveTheOther() throws {
        var layout = TabLayout()
        _ = try openHere("Notes.md", in: &layout)
        layout.split(.sideBySide)
        let sideBySideSave = String(decoding: try JSONEncoder().encode(layout.saved), as: UTF8.self)
        XCTAssertFalse(sideBySideSave.contains("splitDirection"), "A split side by side saves as before Split down existed.")
        layout.split(.aboveAndBelow)
        layout.splitFraction = 0.4
        let saved = try JSONDecoder().decode(SavedTabLayout.self, from: try JSONEncoder().encode(layout.saved))
        XCTAssertEqual(saved.splitDirection, "aboveAndBelow")
        let restored = TabLayout(saved: saved, fileExists: { _ in true })
        XCTAssertEqual(restored.splitDirection, .aboveAndBelow)
        XCTAssertEqual(restored.splitFraction, 0.4)

        let olderSave = Data(#"{"groups":[{"tabs":[{"path":"A.md","isPinned":false}],"activeTabIndex":0},{"tabs":[{"isPinned":false}],"activeTabIndex":0}],"focusedGroupIndex":0,"splitFraction":0.5}"#.utf8)
        let older = TabLayout(saved: try JSONDecoder().decode(SavedTabLayout.self, from: olderSave), fileExists: { _ in true })
        XCTAssertEqual(older.splitDirection, .sideBySide)
        let newerSave = Data(#"{"groups":[{"tabs":[{"isPinned":false}],"activeTabIndex":0}],"focusedGroupIndex":0,"splitFraction":0.5,"splitDirection":"diagonal"}"#.utf8)
        let newer = TabLayout(saved: try JSONDecoder().decode(SavedTabLayout.self, from: newerSave), fileExists: { _ in true })
        XCTAssertEqual(newer.splitDirection, .sideBySide, "A direction saved by a newer build reads as side by side.")
    }

    func testSavedLayoutsRestoreWithoutMissingFilesOrAFileRepeatedOnASide() throws {
        var layout = TabLayout()
        let notes = try openHere("Notes.md", in: &layout)
        layout.setPinned(true, tabID: notes)
        layout.addTab(showing: try path("Gone.md"))
        layout.addTab(showing: try path("Kept.md"))
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("Slides.pdf"), inTab: rightTab, recordsHistory: true)
        layout.splitFraction = 0.6
        layout.focus(tabID: notes)
        var saved = layout.saved
        XCTAssertEqual(saved.groups.map { group in group.tabs.map(\.path) }, [["Notes.md", "Gone.md", "Kept.md"], ["Slides.pdf"]])
        saved.groups[0].activeTabIndex = 1
        // A file may show on each side once: the note on the other side stays, the PDF's second tab on its side goes.
        saved.groups[1].tabs.append(SavedTabLayout.Tab(path: "Notes.md", isPinned: false))
        saved.groups[1].tabs.append(SavedTabLayout.Tab(path: "Slides.pdf", isPinned: false))

        let data = try JSONEncoder().encode(saved)
        let decoded = try JSONDecoder().decode(SavedTabLayout.self, from: data)
        let restored = TabLayout(saved: decoded) { path in path.name != "Gone.md" }
        XCTAssertEqual(restored.groups.map { group in group.tabs.map { tab in tab.path?.name } }, [["Notes.md", "Kept.md"], ["Slides.pdf", "Notes.md"]])
        XCTAssertEqual(restored.groups[0].activeTab.path?.name, "Notes.md", "The missing active tab's left neighbor becomes active.")
        XCTAssertEqual(restored.groups[0].tabs.first?.isPinned, true)
        XCTAssertEqual(restored.focusedGroupID, restored.groups[0].id)
        XCTAssertEqual(restored.splitFraction, 0.6)
        XCTAssertEqual(restored.groups[0].tabs.first?.history.entries.map(\.name), ["Notes.md"])

        let nothingLeft = TabLayout(saved: decoded) { _ in false }
        XCTAssertEqual(nothingLeft.groups.count, 1)
        XCTAssertNil(nothingLeft.activeTab.path)
    }

    func testEmptyTabsKeepThePluginViewsTheyShowed() throws {
        let drawing = SavedTabLayout.PluginView(viewType: "excalidraw", state: #"{"file":"Drawing.excalidraw.md"}"#)
        var saved = SavedTabLayout(groups: [SavedTabLayout.Group(tabs: [SavedTabLayout.Tab(path: "Gone.md", isPinned: false),
                                                                        SavedTabLayout.Tab(path: nil, isPinned: false, pluginView: drawing),
                                                                        SavedTabLayout.Tab(path: nil, isPinned: false)], activeTabIndex: 1)],
                                   focusedGroupIndex: 0, splitFraction: 0.5)
        saved.sidebarPluginViews = [SavedTabLayout.PluginView(viewType: "notebook-navigator", state: "{}")]
        saved.shownSidebarPluginViewType = "notebook-navigator"
        let decoded = try JSONDecoder().decode(SavedTabLayout.self, from: try JSONEncoder().encode(saved))
        XCTAssertEqual(decoded, saved)
        let restored = TabLayout(saved: decoded) { _ in false }
        XCTAssertEqual(restored.groups[0].tabs.count, 2)
        XCTAssertEqual(restored.pluginViewsToRestore, [restored.groups[0].tabs[0].id: drawing], "The view stays with its tab after a missing file's tab is left out.")
        XCTAssertNil(restored.saved.groups[0].tabs[0].pluginView, "The app adds the views it shows to what it saves.")

        let layoutSavedBeforePluginViews = #"{"groups":[{"tabs":[{"isPinned":false}],"activeTabIndex":0}],"focusedGroupIndex":0,"splitFraction":0.5}"#
        let older = try JSONDecoder().decode(SavedTabLayout.self, from: Data(layoutSavedBeforePluginViews.utf8))
        XCTAssertNil(older.groups[0].tabs[0].pluginView)
        XCTAssertNil(older.sidebarPluginViews)
    }

    // MARK: The graph in a tab

    func testTheGraphOpensInATabOfItsOwnThatFilesOpenedHereLeaveAlone() throws {
        var layout = TabLayout()
        let noteTab = try openHere("A.md", in: &layout)
        let graphTab = layout.showCoreView(.graph)
        XCTAssertNotEqual(graphTab, noteTab, "A note's tab keeps its note.")
        XCTAssertEqual(layout.activeTab.id, graphTab)
        XCTAssertEqual(layout.activeTab.coreView, .graph)
        XCTAssertNil(layout.activeTab.path)
        XCTAssertEqual(layout.tabID(showing: .graph), graphTab)

        let hereTab = layout.tabForOpeningHere()
        XCTAssertNotEqual(hereTab, graphTab, "A file opened while the graph is in front goes to another tab.")
        layout.show(try path("B.md"), inTab: hereTab, recordsHistory: true)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.coreView), [nil, .graph, nil])

        layout.focus(tabID: noteTab)
        XCTAssertEqual(layout.showCoreView(.graph), graphTab, "Asking for the graph again shows its tab.")
        XCTAssertEqual(layout.focusedGroup.tabs.count, 3)
    }

    func testTheGraphTakesTheEmptyTabTheAppGivesIt() throws {
        var layout = TabLayout()
        let emptyTab = layout.activeTab.id
        XCTAssertEqual(layout.showCoreView(.graph, inEmptyTab: emptyTab), emptyTab)
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.coreView), [.graph])
        let noteTab = try openHere("A.md", in: &layout)
        XCTAssertEqual(layout.showCoreView(.graph, inEmptyTab: noteTab), emptyTab, "The graph's own tab wins over a tab given for it.")
        layout.closeTab(emptyTab)
        XCTAssertNotEqual(layout.showCoreView(.graph, inEmptyTab: noteTab), noteTab, "A tab with a file is not given to the graph.")
        XCTAssertEqual(layout.tab(withID: noteTab)?.path?.name, "A.md")
    }

    func testANoteOpenedFromTheGraphGoesBesideIt() throws {
        var layout = TabLayout()
        let graphTab = layout.showCoreView(.graph, inEmptyTab: layout.activeTab.id)
        let firstNoteTab = layout.tabForOpening(besideTab: graphTab)
        XCTAssertNotEqual(firstNoteTab, graphTab)
        layout.show(try path("A.md"), inTab: firstNoteTab, recordsHistory: true)
        XCTAssertEqual(layout.tabForOpening(besideTab: graphTab), firstNoteTab, "The next note replaces the one beside the graph.")
        layout.setPinned(true, tabID: firstNoteTab)
        let secondNoteTab = layout.tabForOpening(besideTab: graphTab)
        XCTAssertFalse([graphTab, firstNoteTab].contains(secondNoteTab), "A pinned neighbor keeps its file.")
        XCTAssertEqual(layout.focusedGroup.tabs.map(\.id), [graphTab, secondNoteTab, firstNoteTab], "The new tab sits right of the graph.")

        layout.show(try path("B.md"), inTab: secondNoteTab, recordsHistory: true)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try path("C.md"), inTab: rightTab, recordsHistory: true)
        layout.focus(tabID: graphTab)
        XCTAssertEqual(layout.tabForOpening(besideTab: graphTab), rightTab, "Split, a note opens on the other side.")
        XCTAssertEqual(layout.focusedGroupID, layout.group(containing: rightTab)?.id)
        XCTAssertEqual(layout.tab(withID: graphTab)?.coreView, .graph, "The graph stays where it is.")
    }

    func testSavedLayoutsKeepTheGraphTab() throws {
        var layout = TabLayout()
        _ = try openHere("A.md", in: &layout)
        layout.showCoreView(.graph)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(layout.saved), as: UTF8.self)
        XCTAssertEqual(json, #"{"focusedGroupIndex":0,"groups":[{"activeTabIndex":1,"tabs":[{"isPinned":false,"path":"A.md"},{"coreView":"graph","isPinned":false}]}],"splitFraction":0.5}"#)

        let restored = TabLayout(saved: try JSONDecoder().decode(SavedTabLayout.self, from: Data(json.utf8))) { _ in true }
        XCTAssertEqual(restored.groups[0].tabs.map(\.coreView), [nil, .graph])
        XCTAssertEqual(restored.activeTab.coreView, .graph)

        let savedByANewerBuild = #"{"focusedGroupIndex":0,"groups":[{"activeTabIndex":0,"tabs":[{"coreView":"canvas-of-the-future","isPinned":false}]}],"splitFraction":0.5}"#
        let fromANewerBuild = TabLayout(saved: try JSONDecoder().decode(SavedTabLayout.self, from: Data(savedByANewerBuild.utf8))) { _ in true }
        XCTAssertNil(fromANewerBuild.activeTab.coreView, "A view this build does not know restores an empty tab, and the rest of the layout with it.")
    }

    func testTheSplitFractionStaysInRange() {
        var layout = TabLayout()
        layout.splitFraction = 0.95
        XCTAssertEqual(layout.splitFraction, TabLayout.splitFractionRange.upperBound)
        layout.splitFraction = 0.1
        XCTAssertEqual(layout.splitFraction, TabLayout.splitFractionRange.lowerBound)
    }

    /// A file shows at most once on each side: both sides can show it, one side only once, and a saved layout keeps it
    /// so (Docs/Same-file-on-both-sides-todo.md).
    func testAFileShowsOnceOnEachSide() throws {
        var layout = TabLayout()
        let lecture = try path("Lecture.pdf")
        let leftTab = try openHere("Lecture.pdf", in: &layout)
        let leftGroupID = layout.focusedGroupID
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(lecture, inTab: rightTab, recordsHistory: true)
        let rightGroupID = layout.focusedGroupID

        XCTAssertEqual(layout.tabID(showing: lecture, inGroup: leftGroupID), leftTab)
        XCTAssertEqual(layout.tabID(showing: lecture, inGroup: rightGroupID), rightTab)
        XCTAssertEqual(layout.tabID(showing: lecture), rightTab, "The focused side's tab comes first.")
        layout.focus(tabID: leftTab)
        XCTAssertEqual(layout.tabID(showing: lecture), leftTab)
        XCTAssertEqual(Set(layout.tabIDs(showing: lecture)), [leftTab, rightTab])

        // A saved layout with the file twice on one side, as an older build could not write, keeps its first tab there.
        var saved = layout.saved
        saved.groups[1].tabs.append(SavedTabLayout.Tab(path: lecture.rawValue, isPinned: false, coreView: nil))
        let restored = TabLayout(saved: saved, fileExists: { _ in true })
        XCTAssertEqual(restored.groups.count, 2)
        XCTAssertEqual(restored.groups.map { group in group.tabs.filter { tab in tab.path == lecture }.count }, [1, 1],
                       "Each side keeps one tab of the file.")
    }
}
