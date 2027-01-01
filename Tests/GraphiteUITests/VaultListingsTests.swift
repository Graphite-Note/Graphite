/**
 * File: VaultListingsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: What the file lists show of a vault's folders, and which folders a change has listed again, without a window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VaultListingsTests: XCTestCase {
    /// Stands for the window: the vault it has open, its file order, and what the listings told it.
    private final class Window {
        var store: VaultStore?
        /// Taken once `store` was read again: the vault is left just after a listing of it began.
        var storeAfterNextReading: VaultStore?
        var sortOrder = FileSortOrder.alphabetical
        /// Taken once the order was read again, as when the vault's settings arrive while its root is being sorted.
        var sortOrderAfterNextReading: FileSortOrder?
        var rootsTold: [[String]] = []
        var problemCount = 0

        func readStore() -> VaultStore? {
            defer { if let next = storeAfterNextReading { store = next; storeAfterNextReading = nil } }
            return store
        }

        func readSortOrder() -> FileSortOrder {
            defer { if let next = sortOrderAfterNextReading { sortOrder = next; sortOrderAfterNextReading = nil } }
            return sortOrder
        }
    }

    private func make(files: [String: String]) throws -> (listings: VaultListings, window: Window, root: URL) {
        let root = try TemporaryVault.make(prefix: "VaultListings", files: files, for: self).root
        let window = Window()
        window.store = VaultStore(root: root)
        let listings = VaultListings(store: window.readStore, sortOrder: window.readSortOrder,
                                     rootDidChange: { entries in window.rootsTold.append(entries.map(\.path.rawValue)) },
                                     reportProblem: { _ in window.problemCount += 1 })
        return (listings, window, root)
    }

    private func names(in listings: VaultListings) -> [String] { listings.rootEntries.map(\.path.rawValue) }

    // MARK: The root

    func testAnUnchangedRootIsToldOfOnce() async throws {
        let (listings, window, _) = try make(files: ["B.md": "", "A.md": "", "Folder/C.md": ""])
        XCTAssertFalse(listings.hasListedRoot)
        await listings.listRoot()
        await listings.listRoot()
        XCTAssertTrue(listings.hasListedRoot)
        XCTAssertEqual(names(in: listings), ["Folder", "A.md", "B.md"])
        XCTAssertEqual(window.rootsTold, [["Folder", "A.md", "B.md"]])
    }

    func testARootThatCannotBeListedIsReportedAndCountsAsListed() async throws {
        let (listings, window, root) = try make(files: ["A.md": ""])
        try FileManager.default.removeItem(at: root)
        await listings.listRoot()
        XCTAssertEqual(window.problemCount, 1)
        XCTAssertTrue(listings.hasListedRoot, "The list says it is empty, and does not go on waiting.")
    }

    func testAnOrderThatArrivesWhileTheRootIsListedIsUsed() async throws {
        let (listings, window, _) = try make(files: ["A.md": "", "B.md": ""])
        let store = try XCTUnwrap(window.store)
        window.sortOrderAfterNextReading = .alphabeticalReverse // The listing begins with the first order.
        await listings.listRoot()
        XCTAssertEqual(names(in: listings), ["B.md", "A.md"])
        XCTAssertEqual(store.directoryListingCount, 2)
    }

    func testAListingAskedForLaterWins() async throws {
        let (listings, window, _) = try make(files: ["A.md": "", "B.md": ""])
        window.sortOrderAfterNextReading = .alphabeticalReverse
        // Both are asked for before either reads: the main actor runs what was asked of it in turn.
        let earlierListing = Task { await listings.listRoot() }, laterListing = Task { await listings.listRoot() }
        await earlierListing.value
        await laterListing.value
        XCTAssertEqual(window.rootsTold, [["B.md", "A.md"]], "The earlier one, in the first order, is dropped.")
    }

    func testAListingOfAnotherVaultThanTheOneOpenIsDropped() async throws {
        let (listings, window, _) = try make(files: ["A.md": ""])
        let otherRoot = try TemporaryVault.make(prefix: "VaultListingsOther", files: ["Other.md": ""], for: self).root
        window.storeAfterNextReading = VaultStore(root: otherRoot)
        await listings.listRoot()
        XCTAssertFalse(listings.hasListedRoot)
        XCTAssertTrue(listings.rootEntries.isEmpty)
    }

    func testAListingUnderWayAsItsVaultIsForgottenIsDropped() async throws {
        let (listings, _, _) = try make(files: ["A.md": ""])
        let listing = Task { await listings.listRoot() }
        await Task.yield()
        listings.forgetVault()
        await listing.value
        XCTAssertFalse(listings.hasListedRoot, "The same vault opened again lists its root anew.")
        XCTAssertTrue(listings.rootEntries.isEmpty)
    }

    // MARK: Coming back

    func testAShortAbsenceListsAgainOnlyWhenANameCameOrWent() async throws {
        let (listings, window, root) = try make(files: ["A.md": ""])
        await listings.listAgain()
        let store = try XCTUnwrap(window.store), listingsBefore = store.directoryListingCount
        await listings.listAgainAfterAbsence(wasLong: false)
        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(listings.everyFolderVersion, 1)

        try Data().write(to: root.appendingPathComponent("New.md"))
        // The folder's date may be as coarse as a second on some volumes.
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: root.path)
        await listings.listAgainAfterAbsence(wasLong: false)
        XCTAssertEqual(names(in: listings), ["A.md", "New.md"])
        XCTAssertEqual(listings.everyFolderVersion, 2)
    }

    func testALongAbsenceListsAgainWhateverTheDateSays() async throws {
        let (listings, _, _) = try make(files: ["A.md": ""])
        await listings.listAgain()
        await listings.listAgainAfterAbsence(wasLong: true)
        XCTAssertEqual(listings.everyFolderVersion, 2)
    }

    // MARK: Named changes

    func testAFileMadeInNewFoldersHasEachFolderAboveItListed() async throws {
        let (listings, _, root) = try make(files: ["Top.md": ""])
        await listings.listRoot()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Made/Deep"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("Made/Deep/Note.md"))
        await listings.refreshFolders(above: [try VaultPath("Made/Deep/Note.md")])
        XCTAssertEqual(names(in: listings), ["Made", "Top.md"])
        XCTAssertEqual(listings.folderVersions, [.root: 1, try VaultPath("Made"): 1, try VaultPath("Made/Deep"): 1])
        XCTAssertEqual(listings.everyFolderVersion, 0, "No other folder lists itself.")
    }

    func testADeletedFileLeavesTheRootWithoutListingIt() async throws {
        let (listings, window, root) = try make(files: ["A.md": "", "B.md": ""])
        await listings.listRoot()
        let store = try XCTUnwrap(window.store), listingsBefore = store.directoryListingCount
        try FileManager.default.removeItem(at: root.appendingPathComponent("A.md"))
        await listings.refresh(changedItems: [try VaultPath("A.md")], foldersToListAgain: [])
        XCTAssertEqual(names(in: listings), ["B.md"])
        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertTrue(listings.folderVersions.isEmpty)
    }

    /// What it read could otherwise bring back what changed since.
    func testARefreshWaitsForTheListingUnderWay() async throws {
        let (listings, _, _) = try make(files: ["A.md": ""])
        let listing = Task { await listings.listRoot() }
        await Task.yield()
        XCTAssertFalse(listings.hasListedRoot)
        await listings.refresh(changedItems: [], foldersToListAgain: [.root])
        XCTAssertTrue(listings.hasListedRoot)
        await listing.value
    }

    func testChangesPlacedAtTheSameTimeAreAllKept() async throws {
        let (listings, window, _) = try make(files: ["A.md": "", "B.md": "", "C.md": ""])
        await listings.listRoot()
        let store = try XCTUnwrap(window.store), noteA = try VaultPath("A.md"), noteB = try VaultPath("B.md")
        let withoutA = Task { await listings.placeInRoot([noteA: nil], of: store) }
        let withoutB = Task { await listings.placeInRoot([noteB: nil], of: store) }
        await withoutA.value
        await withoutB.value
        XCTAssertEqual(names(in: listings), ["C.md"])
    }

    func testTheTopLevelItemOfAPathIsTheRootsOwn() throws {
        XCTAssertEqual(VaultListings.topLevelItem(of: try VaultPath("Course/Week/Note.md")), try VaultPath("Course"))
        XCTAssertEqual(VaultListings.topLevelItem(of: try VaultPath("Note.md")), try VaultPath("Note.md"))
        XCTAssertNil(VaultListings.topLevelItem(of: .root))
    }

    // MARK: Leaving

    func testNothingOfAVaultLeftStays() async throws {
        let (listings, _, _) = try make(files: ["Folder/A.md": ""])
        await listings.listRoot()
        await listings.refreshFolders(above: [try VaultPath("Folder/A.md")])
        listings.listingsAfterSaves.recordSave(of: try VaultPath("Folder/A.md"))
        listings.forgetVault()
        XCTAssertTrue(listings.rootEntries.isEmpty)
        XCTAssertFalse(listings.hasListedRoot)
        XCTAssertTrue(listings.folderVersions.isEmpty)
        XCTAssertTrue(listings.listingsAfterSaves.lastSavedFiles.isEmpty)
        let isRootUnmoved = await listings.isRootUnmoved()
        XCTAssertFalse(isRootUnmoved, "The next vault's root was never listed.")
    }
}
