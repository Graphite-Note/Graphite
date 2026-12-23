/**
 * File: LastVaultReadingTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The vault used last, read while the window is made: what the first frame shows, and when it is left to
 *              the usual opening.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class LastVaultReadingTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// A vault that was open with `Lecture.md` in front, closed again, and its entry in the vault list.
    private func closedVault(files: [String: String] = [:]) async throws -> (vault: KnownVault, folder: URL) {
        let allFiles = ["Lecture.md": "A lecture.\n", "Second.md": "Second.\n"].merging(files) { _, given in given }
        let folder = try testBed.makeVault(files: allFiles)
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(folder)
        try await testBed.open("Lecture.md", in: workspace)
        workspace.windowDidClose()
        return (try XCTUnwrap(try testBed.isolatedDevice().makeServices().vaultLibrary.list.mostRecentlyOpened), folder)
    }

    private func reading(of vault: KnownVault) async -> LastVaultReading {
        let reading = LastVaultReading(vaultIdentifier: vault.id)
        await reading.read(vault, updatesLinksWhenKeyIsAbsent: false)
        return reading
    }

    private func vaultAtFirst(_ reading: LastVaultReading) -> LastVaultReading.InWindow { LastVaultReading.InWindow(reading: reading, tabs: .vaultsLast) }

    func testTheFirstFrameHasTheNoteItsFontsAndTheFileListAndTheRestFollows() async throws {
        let (vault, _) = try await closedVault(files: [
            ".obsidian/appearance.json": #"{"baseFontSize": 21}"#,
            ".obsidian/app.json": #"{"tabSize": 7}"#,
            ".obsidian/templates.json": #"{"folder": "Models"}"#,
        ])
        let reading = await reading(of: vault)
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))

        XCTAssertEqual(workspace.currentVaultIdentifier, vault.id)
        XCTAssertEqual(workspace.selection?.rawValue, "Lecture.md")
        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Lecture.md", "Second.md"])
        XCTAssertEqual(workspace.vaultAppearance.baseFontSize, 21)
        XCTAssertEqual(workspace.vaultSettings.tabSize, 7)
        XCTAssertNil(workspace.index, "The first frame does not wait for the index.")

        let store = workspace.store
        await workspace.restoreVault()

        XCTAssertTrue(workspace.store === store, "The vault shown at first is not opened a second time.")
        XCTAssertNotNil(workspace.index)
        XCTAssertEqual(workspace.templateSettings.folder, "Models")
        XCTAssertEqual(workspace.selection?.rawValue, "Lecture.md")
        XCTAssertNil(workspace.errorMessage)
    }

    func testAVaultReadOnlyOnceTheWindowIsMadeShowsWhenItStartsToOpenIt() async throws {
        let (vault, _) = try await closedVault()
        let reading = LastVaultReading(vaultIdentifier: vault.id)
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))
        XCTAssertNil(workspace.store, "Not read yet.")
        await reading.read(vault, updatesLinksWhenKeyIsAbsent: false)
        workspace.showVaultReadAtStart()

        XCTAssertEqual(workspace.selection?.rawValue, "Lecture.md")
        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Lecture.md", "Second.md"])
        await workspace.restoreVault()
        XCTAssertNotNil(workspace.index)
    }

    func testAFileAddedAfterTheReadingShowsOnceTheVaultIsOpen() async throws {
        let (vault, folder) = try await closedVault()
        let reading = await reading(of: vault)
        try Data("Third.\n".utf8).write(to: folder.appendingPathComponent("Third.md"))
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))
        await workspace.restoreVault()

        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Lecture.md", "Second.md", "Third.md"])
    }

    func testASettingsFileStillInICloudLeavesTheVaultToTheUsualOpening() async throws {
        let (vault, folder) = try await closedVault()
        let settingsFile = try FileThatWaitsToBeRead(at: folder.appendingPathComponent(".obsidian/app.json"))
        defer { settingsFile.stopWaiting() }
        let reading = LastVaultReading(vaultIdentifier: vault.id)
        let readingUnderWay = Task { await reading.read(vault, updatesLinksWhenKeyIsAbsent: false) }
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))
        XCTAssertNil(workspace.store, "The window does not wait for the file.")

        settingsFile.stopWaiting()
        await workspace.restoreVault()
        await readingUnderWay.value
        XCTAssertEqual(workspace.selection?.rawValue, "Lecture.md")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(reading.take(), "What is read after the window opened its vault itself is given to nobody.")
    }

    func testAVaultWhoseFolderIsGoneIsReportedAsBefore() async throws {
        let (vault, folder) = try await closedVault()
        try FileManager.default.removeItem(at: folder)
        let withoutReading = try testBed.isolatedDevice().makeWorkspace()
        await withoutReading.restoreVault()
        let reading = await reading(of: vault)
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))
        await workspace.restoreVault()

        XCTAssertNil(workspace.store)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(workspace.errorMessage, withoutReading.errorMessage)
    }

    func testAnotherKnownVaultPutInItsPlaceOpensAsItself() async throws {
        let otherFolder = try testBed.makeVault(files: ["Other.md": "Other.\n"])
        let otherWorkspace = try testBed.isolatedDevice().makeWorkspace()
        try await otherWorkspace.openFolderAsVault(otherFolder)
        let otherVaultIdentifier = try XCTUnwrap(otherWorkspace.currentVaultIdentifier)
        otherWorkspace.windowDidClose()
        let (vault, folder) = try await closedVault()
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: otherFolder, to: folder)
        let reading = await reading(of: vault)
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))
        XCTAssertNil(workspace.store, "The tabs of the vault that was there are not those of the one there now.")
        await workspace.restoreVault()

        XCTAssertEqual(workspace.currentVaultIdentifier, otherVaultIdentifier)
        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Other.md"])
    }

    func testOnlyTheFirstWindowTakesTheReading() async throws {
        let (vault, _) = try await closedVault()
        let reading = await reading(of: vault)
        let firstWindow = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))
        let secondWindow = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))

        XCTAssertNotNil(firstWindow.store)
        XCTAssertNil(secondWindow.store)
    }

    func testAnotherVaultPickedBeforeTheRestIsReadIsTheOneThatStays() async throws {
        let (vault, _) = try await closedVault()
        let otherFolder = try testBed.makeVault(files: ["Other.md": "Other.\n"])
        let reading = await reading(of: vault)
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))

        try await workspace.openFolderAsVault(otherFolder)
        await workspace.restoreVault()

        XCTAssertNotEqual(workspace.currentVaultIdentifier, vault.id)
        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Other.md"])
    }

    func testAWindowOpenedForAFileShowsThatFileInTheVaultShownAtFirst() async throws {
        let (vault, _) = try await closedVault()
        let reading = await reading(of: vault)
        let workspace = try testBed.isolatedDevice().makeWorkspace(vaultAtFirst: vaultAtFirst(reading))

        await workspace.openVaultOfWindow(vault.id, tabs: .none, showing: try VaultPath("Second.md"))

        XCTAssertEqual(workspace.selection?.rawValue, "Second.md")
        XCTAssertEqual(workspace.openTabCount, 1)
    }

    func testTheTabsAWindowShowsAtFirst() throws {
        let vaultIdentifier = UUID()
        func tabs(_ content: GraphiteWindowContent?, kept: Data? = nil) -> WindowTabsToRestore? {
            GraphiteWindowScene.tabsToShowAtFirst(of: content, keptWindowTabs: kept, vaultIdentifier: vaultIdentifier)
        }
        let keptLayout = TabLayout().saved
        let keptTabs = try JSONEncoder().encode(WindowTabs(vaultIdentifier: vaultIdentifier, layout: keptLayout))

        XCTAssertEqual(tabs(nil), .vaultsLast)
        XCTAssertEqual(tabs(GraphiteWindowContent(vaultIdentifier: vaultIdentifier)), .vaultsLast)
        XCTAssertEqual(tabs(GraphiteWindowContent(vaultIdentifier: vaultIdentifier), kept: keptTabs), .window(keptLayout))
        XCTAssertNil(tabs(GraphiteWindowContent(vaultIdentifier: UUID())), "Another vault opens as any other.")
        XCTAssertNil(tabs(GraphiteWindowContent(vaultIdentifier: vaultIdentifier, opensFreshTabs: true)))
        XCTAssertNil(tabs(GraphiteWindowContent(vaultIdentifier: vaultIdentifier, filePath: "Second.md")))
    }
}
