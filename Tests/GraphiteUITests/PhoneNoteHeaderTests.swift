/**
 * File: PhoneNoteHeaderTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The top of a note on the phone: New Note made at once as "Untitled", the inline title that renames the
 *              note, the Properties rows calm until tapped, and the headings held back at the accessibility text sizes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PhoneNoteHeaderTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
        try await super.tearDown()
    }

    private func opened(files: [String: String]) async throws -> (workspace: WorkspaceModel, vault: URL) {
        let vault = try testBed.makeVault(files: files)
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.hasCompletedIndexScan && !workspace.isIndexing }
        return (workspace, vault)
    }

    // MARK: New Note

    /// A plain note is made and opened at once on every device (#409): named in its title on the phone and the iPad, in
    /// its row on the Mac and on an iPad whose inline title is off. Other kinds keep their sheet.
    func testAPlainNewNoteIsMadeAtOnceOnEveryDeviceAndNamedInItsTitleOrRow() {
        XCTAssertEqual(NewNoteNaming.place(for: .note, device: .phone, showsInlineTitle: true), .title)
        XCTAssertEqual(NewNoteNaming.place(for: .note, device: .pad, showsInlineTitle: true), .title)
        XCTAssertEqual(NewNoteNaming.place(for: .note, device: .pad, showsInlineTitle: false), .fileTreeRow)
        XCTAssertEqual(NewNoteNaming.place(for: .note, device: .mac, showsInlineTitle: true), .fileTreeRow)
        for device in [SettingsDevice.phone, .pad, .mac] {
            for kind in [CreationKind.notebook, .base, .canvas] {
                XCTAssertNil(NewNoteNaming.place(for: kind, device: device, showsInlineTitle: true), "\(kind) keeps its own sheet")
            }
        }
    }

    func testUntitledNotesAreNumberedWhenTheNameIsTakenAndOpenWithTheCursorInTheTitle() async throws {
        let (workspace, vault) = try await opened(files: ["Untitled.md": "kept"])

        await workspace.createUntitledNote(in: nil)
        XCTAssertEqual(workspace.selection, try VaultPath("Untitled 1.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        XCTAssertTrue(session.namesTitleWhenShown)
        XCTAssertFalse(session.startsEditingWhenShown, "The cursor waits in the title, not in the text.")
        XCTAssertNotEqual(session.viewMode, .reading)

        await workspace.createUntitledNote(in: nil)
        XCTAssertEqual(workspace.selection, try VaultPath("Untitled 2.md"))
        XCTAssertEqual(try String(contentsOf: vault.appending(path: "Untitled.md"), encoding: .utf8), "kept")
        XCTAssertEqual(try Data(contentsOf: vault.appending(path: "Untitled 2.md")), Data(), "Empty, as in Obsidian.")
    }

    func testAnUntitledNoteGoesToTheVaultsFolderForNewNotes() async throws {
        let settings = #"{"newFileLocation": "folder", "newFileFolderPath": "Inbox"}"#
        let (workspace, _) = try await opened(files: [".obsidian/app.json": settings, "Top.md": "text"])

        await workspace.createUntitledNote(in: nil)
        XCTAssertEqual(workspace.selection, try VaultPath("Inbox/Untitled.md"))

        await workspace.createUntitledNote(in: try VaultPath("Projects"))
        XCTAssertEqual(workspace.selection, try VaultPath("Projects/Untitled.md"), "A folder's own New Note keeps its folder.")
    }

    // MARK: The inline title

    func testThePhoneAlwaysShowsTheInlineTitleAndTheOtherDevicesFollowTheSetting() {
        XCTAssertTrue(InlineTitleVisibility.isShown(settingShowsIt: false, device: .phone))
        XCTAssertFalse(InlineTitleVisibility.isShown(settingShowsIt: false, device: .pad))
        XCTAssertFalse(InlineTitleVisibility.isShown(settingShowsIt: false, device: .mac))
        XCTAssertTrue(InlineTitleVisibility.isShown(settingShowsIt: true, device: .mac))
    }

    func testWhatATitleEditDoesWithTheTypedText() {
        XCTAssertEqual(InlineTitleEdit.outcome(typed: "Untitled", currentName: "Untitled"), .keep)
        XCTAssertEqual(InlineTitleEdit.outcome(typed: "   ", currentName: "Untitled"), .keep, "Nothing typed keeps the name.")
        XCTAssertEqual(InlineTitleEdit.outcome(typed: "  Trip plan ", currentName: "Untitled"), .rename(to: "Trip plan"))
        XCTAssertEqual(InlineTitleEdit.outcome(typed: "Trip\nplan", currentName: "Untitled"), .rename(to: "Trip plan"),
                       "A pasted line break reads as a space.")
    }

    func testANameThatCannotBeUsedIsSaidInAFewWords() async throws {
        let (workspace, _) = try await opened(files: ["Note.md": "text", "Other.md": "text"])
        let path = try VaultPath("Note.md")

        XCTAssertEqual(workspace.inlineTitleProblem("Other", renaming: path), "A note named “Other” is already in this folder.")
        XCTAssertNotNil(workspace.inlineTitleProblem("A/B", renaming: path))
        XCTAssertNotNil(workspace.inlineTitleProblem("Week #2", renaming: path), "A # would break links to the note.")
        XCTAssertNil(workspace.inlineTitleProblem("Renamed", renaming: path))
        XCTAssertNil(workspace.inlineTitleProblem("note", renaming: path), "A change of capitals names the same note.")
    }

    func testRenamingFromTheTitleMovesTheFileAndTheLinksFollow() async throws {
        let settings = #"{"alwaysUpdateLinks": true}"#
        let (workspace, vault) = try await opened(files: [".obsidian/app.json": settings, "Note.md": "body", "Linker.md": "See [[Note]]."])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)

        let nameAfterwards = await workspace.inlineTitleRenaming(of: session).rename("Renamed")

        XCTAssertEqual(nameAfterwards, "Renamed")
        XCTAssertEqual(session.path, try VaultPath("Renamed.md"), "The note goes on in its own session.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appending(path: "Renamed.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appending(path: "Note.md").path))
        XCTAssertEqual(try String(contentsOf: vault.appending(path: "Linker.md"), encoding: .utf8), "See [[Renamed]].")
    }

    // MARK: Properties

    func testARowOpensWhenTappedAndGoesCalmWhenAnotherOrTheNoteIsTouched() {
        let editingStatus = PropertyRowsMode.calm.activating("status")
        XCTAssertEqual(editingStatus, .editing(key: "status"))
        XCTAssertEqual(editingStatus.presentation(of: "status"), .editing)
        XCTAssertEqual(editingStatus.presentation(of: "tags"), .calm)
        XCTAssertEqual(editingStatus.activating("tags"), .editing(key: "tags"), "Only one row is open at a time.")
        XCTAssertEqual(editingStatus.calmed, .calm)
        XCTAssertTrue(PropertyRowPresentation.editing.showsEditingControls)
        XCTAssertFalse(PropertyRowPresentation.calm.showsEditingControls)
        XCTAssertFalse(PropertyRowPresentation.calm.showsReorderGrip)
    }

    func testTheGripsShowOnlyWhileRearrangingUntilDone() {
        let request = PropertyEntryRequest()
        request.activateRow("status")
        request.beginRearranging()
        XCTAssertEqual(request.rowsMode, .rearranging)
        XCTAssertTrue(request.rowsMode.presentation(of: "tags").showsReorderGrip)
        request.activateRow("tags")
        request.calmRows()
        XCTAssertEqual(request.rowsMode, .rearranging, "A row touched to be dragged does not end rearranging.")
        request.endRearranging()
        XCTAssertEqual(request.rowsMode, .calm)
    }

    // MARK: Opening at the top

    func testAJumpToTheNotesFirstLineShowsTheTitleAboveIt() {
        // 32 points of top inset, a 41-point title and its 20 points of room: the text starts 93 points down.
        let firstLine = EditorTopLineOffset.offset(showingLineAt: 0, characterLocation: 0, distanceIntoLine: 0, textTopInset: 93, coveredTop: 62)
        XCTAssertEqual(firstLine, -62, "The note's top, with the title below the bar, not the first line 12 points under it.")
        let insideTallProperties = EditorTopLineOffset.offset(showingLineAt: 0, characterLocation: 0, distanceIntoLine: 300, textTopInset: 93, coveredTop: 62)
        XCTAssertEqual(insideTallProperties, 0 + 93 - 12 + 300 - 62, "A place inside properties taller than the screen is kept.")
        let laterLine = EditorTopLineOffset.offset(showingLineAt: 500, characterLocation: 120, distanceIntoLine: 0, textTopInset: 93, coveredTop: 62)
        XCTAssertEqual(laterLine, 500 + 93 - 12 - 62)
    }

    // MARK: Headings

    func testHeadingsAreHeldBackOnlyOnThePhoneAtTheAccessibilitySizes() {
        XCTAssertEqual(HeadingGrowth.shown(isPhone: true, dynamicTypeSize: .accessibility1), .restrained)
        XCTAssertEqual(HeadingGrowth.shown(isPhone: true, dynamicTypeSize: .accessibility5), .restrained)
        XCTAssertEqual(HeadingGrowth.shown(isPhone: true, dynamicTypeSize: .xxxLarge), .full)
        XCTAssertEqual(HeadingGrowth.shown(isPhone: false, dynamicTypeSize: .accessibility5), .full, "The iPad and the Mac keep theirs.")
    }

    func testARestrainedHeadingIsAtMostAboutOneAndAHalfTimesTheTextAndTheLevelsStillDiffer() {
        let restrained = HeadingGrowth.restrained
        let levels = (1...6).map { level in restrained.scale(HeadingTypography.fontScale(level: level)) }
        XCTAssertLessThanOrEqual(restrained.scale(CGFloat(InlineTitleStyle.fontScale)), HeadingGrowth.restrainedMaximumScale)
        XCTAssertEqual(levels[0], 1.33, accuracy: 0.01)
        XCTAssertEqual(levels, levels.sorted(by: >), "A first-level heading stays the largest.")
        XCTAssertEqual(restrained.scale(0.8), 0.8, "A theme's heading smaller than the text stays as it is.")
        XCTAssertEqual(HeadingGrowth.full.scale(1.6), 1.6)

        let textSize: CGFloat = 53
        let heading = HeadingTypography.font(level: 1, textSize: textSize, typography: .standard, theme: nil, growth: .restrained)
        let title = InlineTitleStyle.font(textSize: Double(textSize), typography: .standard, theme: nil, growth: .restrained)
        XCTAssertLessThanOrEqual(heading.pointSize, textSize * 1.4)
        XCTAssertEqual(title.pointSize, textSize * 1.4, accuracy: 0.01)
    }

    func testThePhoneShowsTheNameOnceWhenTheNoteOpensWithAHeadingThatIsItsName() {
        XCTAssertTrue(InlineTitleVisibility.openingHeadingRepeats("Balcony Garden", in: "---\ncover: x.png\n---\n\n# balcony garden \n\nText"))
        XCTAssertTrue(InlineTitleVisibility.openingHeadingRepeats("Recipes", in: "# Recipes"))
        XCTAssertFalse(InlineTitleVisibility.openingHeadingRepeats("Start here", in: "# Welcome to the Graphite Guide\n"))
        XCTAssertFalse(InlineTitleVisibility.openingHeadingRepeats("Recipes", in: "Intro\n# Recipes"))
        XCTAssertFalse(InlineTitleVisibility.openingHeadingRepeats("Recipes", in: "## Recipes"))
        XCTAssertFalse(InlineTitleVisibility.openingHeadingRepeats("Untitled", in: ""))
        XCTAssertFalse(InlineTitleVisibility.openingHeadingRepeats("Notes", in: "---\ntags: [a]\n"))
    }
}
