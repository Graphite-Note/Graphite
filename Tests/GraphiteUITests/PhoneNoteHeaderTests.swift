/**
 * File: PhoneNoteHeaderTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The top of a note on the phone: New Note made at once as "Untitled", the inline title that renames the
 *              note, the Properties rows calm until tapped, the phone's smaller title and headings, held back further
 *              at the accessibility text sizes, and the room around a property row.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
#endif
import XCTest
import os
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
        try await waitUntil { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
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

    func testATitleWithOnlyTheCursorInItTakesANameGivenElsewhere() {
        XCTAssertTrue(InlineTitleEdit.showsNameGivenElsewhere(typed: "Trip", previousName: "Trip", isEditing: true),
                      "The old name left in the field would rename the note back.")
        XCTAssertFalse(InlineTitleEdit.showsNameGivenElsewhere(typed: "Trip to Bern", previousName: "Trip", isEditing: true),
                       "A name being typed is not overwritten.")
        XCTAssertTrue(InlineTitleEdit.showsNameGivenElsewhere(typed: "Trip to Bern", previousName: "Trip", isEditing: false))
    }

    func testANameThatCannotBeUsedIsSaidInAFewWords() async throws {
        let (workspace, _) = try await opened(files: ["Note.md": "text", "Other.md": "text"])
        let path = try VaultPath("Note.md")

        XCTAssertEqual(workspace.inlineTitleProblem("Other", renaming: path), "A note named “Other” is already in this folder.")
        XCTAssertNotNil(workspace.inlineTitleProblem("A/B", renaming: path))
        XCTAssertNotNil(workspace.inlineTitleProblem("Week #2", renaming: path), "A # would break links to the note.")
        XCTAssertNil(workspace.inlineTitleProblem("Renamed", renaming: path))
        XCTAssertNil(workspace.inlineTitleProblem("note", renaming: path), "A change of capitals names the same note.")
        XCTAssertEqual(workspace.inlineTitleProblem("Other.md", renaming: path), "A note named “Other” is already in this folder.")
    }

    func testRenamingFromTheTitleMovesTheFileAndTheLinksFollow() async throws {
        let settings = #"{"alwaysUpdateLinks": true}"#
        let (workspace, vault) = try await opened(files: [".obsidian/app.json": settings, "Note.md": "body", "Linker.md": "See [[Note]]."])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)

        let nameAfterwards = await workspace.inlineTitleRenaming(of: session).rename("Renamed.md")

        XCTAssertEqual(nameAfterwards, "Renamed", "The extension the note keeps is not doubled.")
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
        XCTAssertEqual(HeadingGrowth.shown(isPhone: true, dynamicTypeSize: .xxxLarge), .compact)
        XCTAssertEqual(HeadingGrowth.shown(isPhone: false, dynamicTypeSize: .large), .full)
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

    func testThePhonesTitleIsOneAndAHalfTimesTheTextAndStaysAboveItsHeadings() {
        let title = InlineTitleStyle.shownScale(theme: nil, growth: .compact)
        let levels = (1...6).map { level in HeadingTypography.shownScale(level: level, theme: nil, growth: .compact) }
        XCTAssertEqual(title, 1.5, accuracy: 0.001)
        XCTAssertEqual(levels[0], 1.4, accuracy: 0.001)
        XCTAssertEqual(levels, levels.sorted(by: >), "The levels still differ.")
        XCTAssertGreaterThan(title, levels[0])
        XCTAssertEqual(InlineTitleStyle.shownScale(theme: nil, growth: .full), 1.75, "The iPad, the Mac and a PDF keep theirs.")
        XCTAssertEqual(HeadingTypography.shownScale(level: 1, theme: nil, growth: .full), 1.6)
        for level in 1...6 {
            XCTAssertLessThanOrEqual(HeadingTypography.shownScale(level: level, theme: nil, growth: .restrained), levels[level - 1],
                                     "Nothing grows at the accessibility sizes.")
        }
        let titleFont = InlineTitleStyle.font(textSize: 20, typography: .standard, theme: nil, growth: .compact)
        XCTAssertEqual(titleFont.pointSize, 30, accuracy: 0.01)
    }

    func testAThemesOwnTitleAndHeadingSizesAreKeptOnThePhone() {
        var light = ThemeModeTokens()
        light.inlineTitle.sizeScale = 2.2
        light.headings[1].sizeScale = 1.9
        let theme = NoteThemeStyle(tokens: VaultThemeTokens(fingerprint: "test", themeName: "Test", light: light, dark: ThemeModeTokens()))
        XCTAssertEqual(InlineTitleStyle.shownScale(theme: theme, growth: .compact), 2.2, accuracy: 0.001)
        XCTAssertEqual(HeadingTypography.shownScale(level: 2, theme: theme, growth: .compact), 1.9, accuracy: 0.001)
        XCTAssertEqual(HeadingTypography.shownScale(level: 1, theme: theme, growth: .compact), 1.4, accuracy: 0.001, "A level the theme leaves is Graphite's.")
    }

    func testAPhonesPropertyRowAddsNoRoomAroundItsFortyFourPoints() {
        XCTAssertEqual(PropertyRow.verticalPadding(isPhoneControlRow: true, stacksNameAboveValue: false), 0)
        XCTAssertEqual(PropertyRow.verticalPadding(isPhoneControlRow: true, stacksNameAboveValue: true), 7, "A name above its value: the gap tells the rows apart.")
        XCTAssertEqual(PropertyRow.verticalPadding(isPhoneControlRow: false, stacksNameAboveValue: false), 7, "The iPad, the Mac and Reading.")
    }

    #if os(macOS)
    /// The row laid out as the phone's: its height is the name's 44 points, not those and padding around them.
    func testAPhonesPropertyRowOfOneLineIsFortyFourPointsHigh() {
        func height(usesPhoneEditing: Bool) -> CGFloat {
            let controls = PropertyRowControls(entry: nil, pageLookActions: nil, rename: { _ in })
            let row = PropertyRow(property: NoteProperty(key: "status", value: .text("Draft")), declaredType: nil, isEditable: true,
                                  keyColumnWidth: 120, follow: nil, suggestions: nil, controls: controls, usesPhoneEditing: usesPhoneEditing,
                                  commit: { _ in }, remove: {})
            return NSHostingView(rootView: row.textFieldStyle(.plain).frame(width: 360)).fittingSize.height
        }
        XCTAssertEqual(height(usesPhoneEditing: true), 44, accuracy: 2)
        XCTAssertLessThan(height(usesPhoneEditing: false), 44, "The Mac's rows keep their height.")
    }
    #endif

    func testThePhoneShowsTheNameOnceWhenTheNoteOpensWithAHeadingThatIsItsName() {
        func opens(_ text: String, withName name: String) -> Bool {
            InlineTitleVisibility.isName(name, openingHeading: InlineTitleVisibility.openingHeading(of: text))
        }
        XCTAssertTrue(opens("---\ncover: x.png\n---\n\n# balcony garden \n\nText", withName: "Balcony Garden"))
        XCTAssertTrue(opens("# Recipes", withName: "Recipes"))
        XCTAssertTrue(opens("# Week 1: Sampling", withName: "Week 1 - Sampling"), "A file's name cannot hold the heading's colon.")
        XCTAssertTrue(opens("# Week 1 - Sampling", withName: "Week 1 - Sampling"))
        XCTAssertFalse(opens("# Week 1: Sampling", withName: "Week 2 - Sampling"))
        XCTAssertFalse(opens("# Week 1", withName: "Week 1 - Sampling"))
        XCTAssertFalse(opens("# Welcome to the Graphite Guide\n", withName: "Start here"))
        XCTAssertFalse(opens("Intro\n# Recipes", withName: "Recipes"))
        XCTAssertFalse(opens("## Recipes", withName: "Recipes"))
        XCTAssertFalse(opens("", withName: "Untitled"))
        XCTAssertFalse(opens("---\ntags: [a]\n", withName: "Notes"))
        XCTAssertTrue(opens("---\r\ncover: x.png\r\n---\r\n\r\n# Recipes\r\nText", withName: "Recipes"), "A note written on Windows.")
    }

    /// The note's pane follows the opening heading, to leave out a title that repeats it. Following the text there rebuilt
    /// the pane, its toolbar and its editor at every keystroke, a quarter of a keystroke's work.
    func testTypingTellsNoOneThatFollowsTheOpeningHeadingUntilThatChanges() async throws {
        let root = try TemporaryVault.make(prefix: "OpeningHeading", for: self).root
        let path = try VaultPath("Recipes.md")
        try Data("# Recipes\n\nBread".utf8).write(to: root.appendingPathComponent(path.rawValue))
        let store = VaultStore(root: root)
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        XCTAssertEqual(session.openingHeading, "Recipes")
        let timesTold = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking { _ = session.openingHeading } onChange: { timesTold.withLock { count in count += 1 } }
        session.text += " and butter"
        session.text += "\n\n# Another heading"
        XCTAssertEqual(timesTold.withLock { count in count }, 0, "The text changed, its opening heading did not")
        session.text = "# Recipe book\n\nBread"
        XCTAssertEqual(timesTold.withLock { count in count }, 1)
        XCTAssertEqual(session.openingHeading, "Recipe book")
        session.text = "Bread"
        XCTAssertNil(session.openingHeading)
    }
}
