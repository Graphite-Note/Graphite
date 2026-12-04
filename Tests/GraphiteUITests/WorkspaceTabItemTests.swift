/**
 * File: WorkspaceTabItemTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A tab of the tab bar: what VoiceOver reads for it, its fill from touch-down, and the file its long
 *              press shows above its menu, read by its path even where another note has its name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WorkspaceTabItemTests: XCTestCase {
    func testATabIsReadWithItsNameThatItIsATabAndItsPlace() {
        XCTAssertEqual(TabAccessibilityLabel.text(title: "Week 1", position: 1, count: 3), "Week 1, tab, 2 of 3")
        XCTAssertEqual(TabAccessibilityLabel.text(title: "Lecture", position: 0, count: 1), "Lecture, tab, 1 of 1")
    }

    func testAPlacePastTheCountIsNeverReadAsMoreThanTheCount() {
        XCTAssertEqual(TabAccessibilityLabel.text(title: "New Tab", position: 3, count: 3), "New Tab, tab, 4 of 4")
    }

    func testTheTabInUseIsFilledAndAnotherIsHalfFilledOnlyWhileAFingerIsOnIt() {
        XCTAssertEqual(TabButtonStyle.fillOpacity(isActive: true, isPressed: false), 1)
        XCTAssertEqual(TabButtonStyle.fillOpacity(isActive: true, isPressed: true), 1)
        XCTAssertEqual(TabButtonStyle.fillOpacity(isActive: false, isPressed: true), TabButtonStyle.pressedFillOpacity)
        XCTAssertEqual(TabButtonStyle.fillOpacity(isActive: false, isPressed: false), 0)
        XCTAssertLessThan(TabButtonStyle.pressedFillOpacity, 1)
    }

    func testOnlyNotesAndPicturesShowTheirContentAboveTheMenu() throws {
        XCTAssertTrue(TabFilePreview.showsContent(of: try VaultPath("Notes/Week 1.md")))
        XCTAssertTrue(TabFilePreview.showsContent(of: try VaultPath("Pictures/Board.png")))
        XCTAssertFalse(TabFilePreview.showsContent(of: try VaultPath("Lecture.pdf")))
        XCTAssertFalse(TabFilePreview.showsContent(of: try VaultPath("Map.canvas")))
        XCTAssertFalse(TabFilePreview.showsContent(of: nil), "An empty tab or a view shows its name only.")
    }

    func testTheFileIsNamedByItsWholePathAsAnAbsoluteWikilink() throws {
        XCTAssertEqual(TabFilePreview.linkTarget(for: try VaultPath("Notes/Week 1.md")), "Notes/Week 1")
        XCTAssertEqual(TabFilePreview.linkTarget(for: try VaultPath("Pictures/Board.png")), "Pictures/Board.png")
    }

    func testThePreviewReadsTheTabsOwnNoteWhereAnotherNoteHasItsName() async throws {
        let root = try TemporaryVault.make(prefix: "TabPreviewVault", files: [
            "Physics/Week 1.md": "# Week 1\n\nForces and motion.\n",
            "Chemistry/Week 1.md": "# Week 1\n\nAtoms and bonds.\n",
        ], for: self).root
        let indexFolder = try TemporaryVault.make(prefix: "TabPreviewIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: root)
        let vault = try XCTUnwrap(ReadingVault(root, index, store: VaultStore(root: root)))
        var configuration = ReadingConfiguration()
        configuration.showsProperties = false
        let reading = LinkPreviewReading(vault: vault, configuration: configuration)

        let chemistry = await TabFilePreview.content(of: try VaultPath("Chemistry/Week 1.md"), reading: reading)
        let chemistryText = LinkPreviewTestVault.text(of: try XCTUnwrap(chemistry).blocks)
        XCTAssertTrue(chemistryText.contains("Atoms and bonds."), chemistryText)
        XCTAssertFalse(chemistryText.contains("Forces"), chemistryText)
        let physics = await TabFilePreview.content(of: try VaultPath("Physics/Week 1.md"), reading: reading)
        XCTAssertTrue(LinkPreviewTestVault.text(of: try XCTUnwrap(physics).blocks).contains("Forces and motion."))
    }

    func testWithNoVaultOpenThePreviewHasNoContent() async throws {
        let content = await TabFilePreview.content(of: try VaultPath("Week 1.md"), reading: nil)
        XCTAssertNil(content)
    }
}
