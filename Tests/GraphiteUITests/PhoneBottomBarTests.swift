/**
 * File: PhoneBottomBarTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The iPhone's bottom bar: when a scroll hides it and brings it back, and the back button's history menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class PhoneBottomBarTests: XCTestCase {
    /// Scrolls from `start` by `step` points every 1/60 s, `count` times, and returns the verdicts after each step.
    private func scroll(_ visibility: inout PhoneBottomBarScrollVisibility, from start: CGFloat, by step: CGFloat, count: Int,
                        startingAt startTime: TimeInterval = 0, maximumOffset: CGFloat = 10_000) -> [Bool] {
        var verdicts: [Bool] = []
        for index in 0...count {
            visibility.scrolled(to: start + step * CGFloat(index), maximumOffset: maximumOffset, at: startTime + Double(index) / 60)
            verdicts.append(visibility.isHidden)
        }
        return verdicts
    }

    func testADeliberateScrollDownHidesTheBarAndAScrollUpBringsItBack() {
        var visibility = PhoneBottomBarScrollVisibility()
        // 8 points a frame is 480 points a second.
        let down = scroll(&visibility, from: 400, by: 8, count: 12)
        XCTAssertFalse(down[0])
        XCTAssertEqual(down.firstIndex(of: true), 5, "Hidden once the scroll went 36 points at speed.")
        let up = scroll(&visibility, from: 496, by: -8, count: 6, startingAt: 1)
        XCTAssertEqual(up.firstIndex(of: false), 3, "Back after 24 points up: the way back is shorter than the way out.")
    }

    func testASlowCrawlDownNeverHidesTheBarButALongOneUpBringsItBack() {
        var visibility = PhoneBottomBarScrollVisibility()
        // Half a point a frame is 30 points a second, below the speed that hides it.
        XCTAssertFalse(scroll(&visibility, from: 400, by: 0.5, count: 600).contains(true))
        _ = scroll(&visibility, from: 700, by: 10, count: 10, startingAt: 20)
        XCTAssertTrue(visibility.isHidden)
        let slowUp = scroll(&visibility, from: 800, by: -1, count: 160, startingAt: 30)
        XCTAssertEqual(slowUp.firstIndex(of: false), 140, "A slow scroll up shows it after 140 points.")
    }

    func testAWobbleDoesNotFlickerTheBar() {
        var visibility = PhoneBottomBarScrollVisibility()
        _ = scroll(&visibility, from: 400, by: 10, count: 10)
        XCTAssertTrue(visibility.isHidden)
        // Back and forth by 10 points: each turn starts the distance again, so it never reaches 24 up.
        var verdicts: [Bool] = []
        var offset: CGFloat = 500
        for index in 0..<40 {
            offset += index.isMultiple(of: 2) ? -10 : 10
            visibility.scrolled(to: offset, maximumOffset: 10_000, at: 2 + Double(index) / 60)
            verdicts.append(visibility.isHidden)
        }
        XCTAssertFalse(verdicts.contains(false))
    }

    func testNearTheTopTheBarAlwaysShows() {
        var visibility = PhoneBottomBarScrollVisibility()
        _ = scroll(&visibility, from: 400, by: 10, count: 10)
        XCTAssertTrue(visibility.isHidden)
        visibility.scrolled(to: 10, maximumOffset: 10_000, at: 5)
        XCTAssertFalse(visibility.isHidden)
    }

    func testTheBarComesBackAfterTheKeyboardEvenIfAScrollHadHiddenIt() {
        var visibility = PhoneBottomBarScrollVisibility()
        _ = scroll(&visibility, from: 400, by: 10, count: 10)
        XCTAssertTrue(visibility.isHidden)
        // The keyboard came and went: no offsets were read meanwhile.
        XCTAssertTrue(visibility.barReturned(), "It says the bar had been hidden, so the view is told.")
        XCTAssertFalse(visibility.isHidden)
        XCTAssertFalse(visibility.barReturned(), "Shown already: nothing to tell.")
        // The next offset starts afresh: a jump while typing is no scroll.
        visibility.scrolled(to: 2_000, maximumOffset: 10_000, at: 9)
        visibility.scrolled(to: 2_010, maximumOffset: 10_000, at: 9 + 1.0 / 60)
        XCTAssertFalse(visibility.isHidden)
    }

    /// The iPhone review of 2026-12-02: at the end of a note the bar stayed away. Safari brings its bar back at the end of
    /// a page, where nothing more is under it.
    func testReachingTheEndBringsTheBarBackAndTheBounceChangesNothing() {
        var visibility = PhoneBottomBarScrollVisibility()
        let down = scroll(&visibility, from: 400, by: 10, count: 20, maximumOffset: 600)
        XCTAssertTrue(down[10], "Hidden on the way down.")
        XCTAssertTrue(down[19], "Still hidden 10 points before the end.")
        XCTAssertFalse(down[20], "Back at the end.")
        // Past the end by up to 80 points, then back to the end: only offsets inside the content count.
        let bounce = scroll(&visibility, from: 680, by: -10, count: 8, startingAt: 3, maximumOffset: 600)
        XCTAssertFalse(bounce.contains(true))
        // Within a few points of the end counts as the end, as a fling rests there.
        var nearTheEnd = PhoneBottomBarScrollVisibility()
        _ = scroll(&nearTheEnd, from: 400, by: 10, count: 15, maximumOffset: 600)
        XCTAssertTrue(nearTheEnd.isHidden)
        nearTheEnd.scrolled(to: 597, maximumOffset: 600, at: 1)
        XCTAssertFalse(nearTheEnd.isHidden)
        // A scroll down from the end again, once the content grew, hides it as anywhere else.
        let again = scroll(&nearTheEnd, from: 597, by: 10, count: 8, startingAt: 2, maximumOffset: 2_000)
        XCTAssertTrue(again.last ?? false)
    }

    func testAnotherScrollViewStartsFromItsOwnFirstOffset() {
        var visibility = PhoneBottomBarScrollVisibility()
        _ = scroll(&visibility, from: 400, by: 10, count: 10)
        visibility.beginWatchingAnotherScrollView()
        // A jump from 500 to 3,000 between two scroll views is no scroll.
        visibility.scrolled(to: 3_000, maximumOffset: 10_000, at: 4)
        visibility.scrolled(to: 2_990, maximumOffset: 10_000, at: 4 + 1.0 / 60)
        XCTAssertTrue(visibility.isHidden)
        visibility.reset()
        XCTAssertFalse(visibility.isHidden)
    }

    func testTheBackMenuListsTheNearestNoteFirstAndTheNotesAheadUnderForward() throws {
        var history = NavigationHistory()
        for name in ["Recipes.md", "Pasta.md", "Pictures/Plate.png", "Shopping.md"] { history.visit(try VaultPath(name)) }
        _ = history.move(steps: -1)
        let content = PhoneHistoryMenuContent(history: history) { path in path.name }
        XCTAssertEqual(content.backEntries.map(\.title), ["Pasta.md", "Recipes.md"])
        XCTAssertEqual(content.backEntries.map(\.steps), [-1, -2])
        XCTAssertEqual(content.forwardEntries.map(\.title), ["Shopping.md"])
        XCTAssertEqual(content.forwardEntries.map(\.steps), [1])
        XCTAssertEqual(content.backEntries.first?.systemImage, DocumentKind(path: try VaultPath("Pasta.md")).systemImage)
        XCTAssertTrue(PhoneHistoryMenuContent(history: NavigationHistory()) { path in path.name }.isEmpty)
    }

    func testATabCardClosesFromWhereTheSwipeWasGoing() {
        // A card 180 points wide closes past 90 points, projected.
        XCTAssertTrue(TabCardSwipe.closes(translation: -120, velocity: 0, cardWidth: 180))
        XCTAssertFalse(TabCardSwipe.closes(translation: -60, velocity: 0, cardWidth: 180), "A slow drag short of half stays.")
        XCTAssertTrue(TabCardSwipe.closes(translation: -40, velocity: -800, cardWidth: 180), "A quick flick closes as a long drag does.")
        XCTAssertFalse(TabCardSwipe.closes(translation: -150, velocity: 1_200, cardWidth: 180), "A flick back toward the middle keeps it.")
        XCTAssertFalse(TabCardSwipe.closes(translation: -10, velocity: -3_000, cardWidth: 180), "A finger that hardly moved closes nothing.")
        XCTAssertTrue(TabCardSwipe.closes(translation: 130, velocity: 0, cardWidth: 180), "Either way, as in Safari.")
        XCTAssertEqual(TabCardSwipe.followedOffset(translation: -100, cardWidth: 180), -100)
        XCTAssertGreaterThan(TabCardSwipe.followedOffset(translation: -400, cardWidth: 180), -180, "Past three quarters it follows less.")
    }

    @MainActor
    func testThePhonesPaletteLeavesOutWhatDoesNothingThereAndNamesTheLinksSheetAsItsMenu() {
        let commands = ["switcher", "toggle-stacked-tabs", "toggle-left-sidebar", "toggle-right-sidebar", "new-note"].map { identifier in
            PaletteCommand(id: identifier, title: "Title of " + identifier, systemImage: "circle") {}
        }
        let phoneCommands = WorkspaceCommandList.phoneCommands(commands)
        XCTAssertEqual(phoneCommands.map(\.id), ["toggle-right-sidebar", "new-note"])
        XCTAssertEqual(phoneCommands.first?.title, "Links and Outline")
        XCTAssertEqual(phoneCommands.last?.title, "New Note", "The phone names it in plain words (`PhoneCommandWording`).")
        XCTAssertEqual(WorkspaceCommandList.phoneCommands(commands, isCompactWidth: false).map(\.id), commands.map(\.id).filter { identifier in identifier != "switcher" },
                       "iPhone Duo's open display has a sidebar and rows of tabs.")
    }

    @MainActor
    func testACommandKeepsItsNameWhenIPhoneDuoIsOpened() {
        let commands = [PaletteCommand(id: "map-open", title: "Map view: Open map view", systemImage: "map") {}]
        XCTAssertEqual(CommandPalette.listed(commands, on: .phone, isCompactWidth: true).map(\.title), ["Map View"])
        XCTAssertEqual(CommandPalette.listed(commands, on: .phone, isCompactWidth: false).map(\.title), ["Map View"])
        XCTAssertEqual(CommandPalette.listed(commands, on: .pad, isCompactWidth: true).map(\.title), ["Map view: Open map view"])
        XCTAssertEqual(CommandPalette.listed(commands, on: .mac, isCompactWidth: false).map(\.title), ["Map view: Open map view"])
    }

    func testANotesMenuOffersAddPropertyOnBothDisplaysOfIPhoneDuo() {
        XCTAssertTrue(SettingsDevice.phone.noteMenuOffersAddProperty(isCompactWidth: true))
        XCTAssertTrue(SettingsDevice.phone.noteMenuOffersAddProperty(isCompactWidth: false))
        XCTAssertTrue(SettingsDevice.mac.noteMenuOffersAddProperty(isCompactWidth: false))
        XCTAssertTrue(SettingsDevice.pad.noteMenuOffersAddProperty(isCompactWidth: true), "A narrow window's menu is the only place for it.")
        XCTAssertFalse(SettingsDevice.pad.noteMenuOffersAddProperty(isCompactWidth: false))
    }

    func testThePhonesTabOverviewListsBothSidesAsOneWithoutLeftAndRight() throws {
        var layout = TabLayout()
        layout.show(try VaultPath("Recipes.md"), inTab: layout.tabForOpeningHere(), recordsHistory: true)
        let rightTab = layout.tabForOpeningInOtherGroup()
        layout.show(try VaultPath("Pasta.md"), inTab: rightTab, recordsHistory: true)
        XCTAssertTrue(layout.isSplit)
        let title: (WorkspaceTab) -> String = { tab in tab.path?.name ?? "" }
        XCTAssertEqual(TabOverviewSection.sections(of: layout, matching: "", title: title).map(\.title), ["Left", "Right"])
        let merged = TabOverviewSection.sections(of: layout, matching: "", title: title, mergesSides: true)
        XCTAssertEqual(merged.map(\.title), [nil])
        XCTAssertEqual(merged.first?.tabs.map(title), ["Recipes.md", "Pasta.md"])
        XCTAssertEqual(merged.first?.tabCount, 2)
        XCTAssertEqual(TabOverviewSection.sections(of: layout, matching: "past", title: title, mergesSides: true).first?.tabs.map(title), ["Pasta.md"])
    }

    func testTheBackMenuKeepsAtMostTwelveNotesEachWay() throws {
        var history = NavigationHistory()
        for index in 0..<30 { history.visit(try VaultPath("Note \(index).md")) }
        let content = PhoneHistoryMenuContent(history: history) { path in path.name }
        XCTAssertEqual(content.backEntries.count, PhoneHistoryMenuContent.limit)
        XCTAssertEqual(content.backEntries.first?.title, "Note 28.md")
    }
}
