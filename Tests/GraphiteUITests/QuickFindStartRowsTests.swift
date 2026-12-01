/**
 * File: QuickFindStartRowsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The iPhone's find field: what its text means (a first > lists commands), and the rows it lists before
 *              anything is typed (Today's Note, New from Template, pinned and recent notes).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The iPhone's find field: what its text means, and the rows it lists before anything is typed.
@MainActor
final class QuickFindStartRowsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private func path(_ text: String) throws -> VaultPath { try VaultPath(text) }

    // MARK: The field's mode

    func testAFirstGreaterThanSignTurnsTheFieldIntoTheCommandPaletteFilteredByWhatFollows() {
        XCTAssertEqual(FindFieldMode(fieldText: ">", acceptsCommands: true), .commands(""))
        XCTAssertEqual(FindFieldMode(fieldText: ">new note", acceptsCommands: true), .commands("new note"))
        XCTAssertEqual(FindFieldMode(fieldText: ">  settings ", acceptsCommands: true), .commands("settings"))
    }

    func testDeletingTheGreaterThanSignGoesBackToFindingNotes() {
        XCTAssertEqual(FindFieldMode(fieldText: "", acceptsCommands: true), .notes(""))
        XCTAssertEqual(FindFieldMode(fieldText: "new note", acceptsCommands: true), .notes("new note"))
    }

    func testAGreaterThanSignAfterTheFirstCharacterIsPartOfTheName() {
        XCTAssertEqual(FindFieldMode(fieldText: "a > b", acceptsCommands: true), .notes("a > b"))
        XCTAssertEqual(FindFieldMode(fieldText: " >x", acceptsCommands: true), .notes(" >x"))
    }

    func testWhereTheFieldIsOnlyForNotesAGreaterThanSignStaysText() {
        XCTAssertEqual(FindFieldMode(fieldText: ">new", acceptsCommands: false), .notes(">new"))
        XCTAssertFalse(FindFieldMode(fieldText: ">new", acceptsCommands: false).isCommands)
        XCTAssertTrue(FindFieldMode(fieldText: ">new", acceptsCommands: true).isCommands)
    }

    // MARK: The rows before anything is typed

    func testQuickRowsComeFirstThenPinnedThenRecentNotes() throws {
        let start = QuickFindStartRows(offersTodaysNote: true, offersNewFromTemplate: true,
                                       pinnedPaths: [try path("Plan.md")], recentPaths: [try path("Ideas.md"), try path("Trip.md")])
        XCTAssertEqual(start.rows, [.todaysNote, .newFromTemplate, .pinned(try path("Plan.md")), .recent(try path("Ideas.md")), .recent(try path("Trip.md"))])
        XCTAssertEqual(start.rows.map(\.group), [.quick, .quick, .pinnedAndRecent, .pinnedAndRecent, .pinnedAndRecent])
    }

    func testTodaysNoteIsHiddenWithDailyNotesOffAndNewFromTemplateWithoutTemplates() throws {
        let start = QuickFindStartRows(offersTodaysNote: false, offersNewFromTemplate: false, pinnedPaths: [], recentPaths: [try path("Ideas.md")])
        XCTAssertEqual(start.rows, [.recent(try path("Ideas.md"))])
        XCTAssertEqual(QuickFindStartRows(offersTodaysNote: true, offersNewFromTemplate: false, pinnedPaths: [], recentPaths: []).rows, [.todaysNote])
        XCTAssertEqual(QuickFindStartRows(offersTodaysNote: false, offersNewFromTemplate: true, pinnedPaths: [], recentPaths: []).rows, [.newFromTemplate])
    }

    func testANotePinnedAndRecentIsListedOnceAsPinned() throws {
        let start = QuickFindStartRows(offersTodaysNote: false, offersNewFromTemplate: false,
                                       pinnedPaths: [try path("Plan.md"), try path("Plan.md")], recentPaths: [try path("Plan.md"), try path("Ideas.md")])
        XCTAssertEqual(start.rows, [.pinned(try path("Plan.md")), .recent(try path("Ideas.md"))])
    }

    func testNotesAreCappedAndPinnedNotesNeverCrowdOutTheRecentOnes() throws {
        let pinned = try (1...10).map { number in try path("Pinned \(number).md") }
        let recent = try (1...10).map { number in try path("Recent \(number).md") }
        let start = QuickFindStartRows(offersTodaysNote: true, offersNewFromTemplate: true, pinnedPaths: pinned, recentPaths: recent)
        let noteRows = start.rows.filter { row in row.group == .pinnedAndRecent }
        XCTAssertEqual(noteRows.count, QuickFindStartRows.maximumNoteCount)
        XCTAssertEqual(noteRows.filter { row in if case .pinned = row { true } else { false } }.count, QuickFindStartRows.maximumPinnedCount)
        XCTAssertEqual(noteRows.last, .recent(try path("Recent 4.md")))
    }

    func testEveryRowHasItsOwnIdentifier() throws {
        let start = QuickFindStartRows(offersTodaysNote: true, offersNewFromTemplate: true,
                                       pinnedPaths: [try path("A.md")], recentPaths: [try path("B.md"), try path("C.md")])
        XCTAssertEqual(Set(start.rows.map(\.id)).count, start.rows.count)
    }

    func testTheGroupTitlesAreTheOnesTheDesignNames() {
        XCTAssertEqual(QuickFindStartGroup.quick.title, "Quick")
        XCTAssertEqual(QuickFindStartGroup.pinnedAndRecent.title, "Pinned and Recent")
    }

    func testASectionTitleIsDrawnOnlyAboveTheFirstRowOfItsSection() {
        XCTAssertEqual(PaletteSections.title(of: "Quick", after: nil), "Quick")
        XCTAssertNil(PaletteSections.title(of: "Quick", after: "Quick"))
        XCTAssertEqual(PaletteSections.title(of: "Pinned and Recent", after: "Quick"), "Pinned and Recent")
        XCTAssertNil(PaletteSections.title(of: nil, after: "Quick"))
        XCTAssertNil(PaletteSections.title(of: nil, after: nil))
    }

    // MARK: Commands behind ">"

    func testCommandRowsAreFilteredByWhatFollowsTheGreaterThanSign() {
        var recent: [String] = []
        let recentBinding = Binding(get: { recent }, set: { recent = $0 })
        var ran: [String] = []
        let commands = [PaletteCommand(id: "new-note", title: "Create new note", systemImage: "square.and.pencil") { ran.append("new-note") },
                        PaletteCommand(id: "settings", title: "Open settings", systemImage: "gearshape") { ran.append("settings") }]
        XCTAssertEqual(CommandPaletteItems.items(for: commands, matching: "", recentCommandIdentifiers: recentBinding, now: Date(timeIntervalSince1970: 0)).map(\.id), ["new-note", "settings"])
        let filtered = CommandPaletteItems.items(for: commands, matching: "sett", recentCommandIdentifiers: recentBinding, now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(filtered.map(\.id), ["settings"])
        filtered[0].run()
        XCTAssertEqual(ran, ["settings"])
        XCTAssertEqual(recent, ["settings"], "A command that was run is listed first the next time.")
        XCTAssertEqual(CommandPaletteItems.items(for: commands, matching: "", recentCommandIdentifiers: recentBinding, now: Date(timeIntervalSince1970: 0)).map(\.id), ["settings", "new-note"])
    }

    func testOnlyTheLatestCommandsAreRemembered() {
        var recent: [String] = []
        let recentBinding = Binding(get: { recent }, set: { recent = $0 })
        let commands = (1...12).map { number in PaletteCommand(id: "command-\(number)", title: "Command \(number)", systemImage: "gearshape") {} }
        for item in CommandPaletteItems.items(for: commands, matching: "", recentCommandIdentifiers: recentBinding, now: Date(timeIntervalSince1970: 0)) { item.run() }
        XCTAssertEqual(recent.count, CommandPaletteItems.maximumRecentCount)
        XCTAssertEqual(recent.first, "command-12")
    }

    // MARK: New from Template

    func testANewNoteFromATemplateIsMadeAndFilledFromTheTemplate() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            ".obsidian/templates.json": #"{"folder": "Templates"}"#,
            "Templates/Meeting.md": "## Agenda\n\n- first\n",
            "Welcome.md": "Welcome\n",
        ])
        await workspace.createNote(fromTemplate: try path("Templates/Meeting.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        XCTAssertEqual(session.path.stem, "Untitled")
        XCTAssertTrue(session.text.contains("## Agenda"), "The template's text is in the new note: \(session.text)")
    }
}
