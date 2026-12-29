/**
 * File: StickerCollectionTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A window's stickers: they follow its vault, a saved one is offered first and shows in the file list, a
 *              failed save is told in the form or the window, and the grid's search, highlight and unreadable folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class StickerCollectionTests: XCTestCase {
    private var vault: TemporaryVault!
    private var preferences: StickerPreferences!
    private var windowProblems: [String] = []
    private let testBed = WorkspaceModelTestBed()

    private struct MadeUpFailure: LocalizedError {
        var errorDescription: String? { "The made-up picture is too made up." }
    }

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "StickerCollection", for: self)
        preferences = StickerPreferences(defaults: try IsolatedDeviceState.make(prefix: "StickerCollection", for: self).preferences)
    }

    override func tearDown() async throws {
        preferences = nil
        testBed.tearDown()
    }

    private func makeCollection(stickerWasAdded: @escaping (VaultPath) async -> Void = { _ in }) -> StickerCollection {
        StickerCollection(store: VaultStore(root: vault.root), preferences: preferences,
                          showProblem: { [weak self] problem in self?.windowProblems.append(problem) }, stickerWasAdded: stickerWasAdded)
    }

    func testASavedStickerIsOfferedFirstAndThenTheOneLastPlaced() async throws {
        try vault.writeFile("Stickers/Arrow.png", text: "png")
        var added: [VaultPath] = []
        let collection = makeCollection { sticker in added.append(sticker) }
        let saved = try await collection.save(named: "Star") { Data("png".utf8) }
        XCTAssertEqual(added, [saved])
        let afterSaving = try await collection.stickers()
        XCTAssertEqual(afterSaving.map(\.stem), ["Star", "Arrow"])
        XCTAssertEqual(collection.take(try VaultPath("Stickers/Arrow.png"))?.path, vault.location(of: "Stickers/Arrow.png").path)
        let afterPlacing = try await collection.stickers()
        XCTAssertEqual(afterPlacing.map(\.stem), ["Arrow", "Star"])
        XCTAssertEqual(collection.location(of: saved)?.path, vault.location(of: "Stickers/Star.png").path)
    }

    func testAPictureThatCannotBeMadeSavesNothing() async throws {
        do {
            try await makeCollection().save(named: "Star") { throw MadeUpFailure() }
            XCTFail("Nothing was made, so nothing can be saved.")
        } catch is MadeUpFailure {}
        XCTAssertFalse(vault.fileExists(at: "Stickers"))
        XCTAssertEqual(preferences.lastUsedNames, [])
    }

    func testAFailedSaveIsToldInTheFormWhileItIsOpenAndASecondTryWorks() async throws {
        let failing = StickerSaving(draft: StickerDraft { throw MadeUpFailure() }, stickers: makeCollection())
        let wasSaved = await failing.save(named: "Star")
        XCTAssertFalse(wasSaved)
        XCTAssertEqual(failing.problem, MadeUpFailure().errorDescription)
        XCTAssertFalse(failing.isUnderWay)
        XCTAssertEqual(windowProblems, [])

        let working = StickerSaving(draft: StickerDraft { Data("png".utf8) }, stickers: makeCollection())
        let wasRefused = await working.save(named: "Star/Red")
        XCTAssertFalse(wasRefused)
        XCTAssertNotNil(working.problem)
        let isThere = await working.save(named: "Star")
        XCTAssertTrue(isThere)
        XCTAssertNil(working.problem)
        XCTAssertTrue(vault.fileExists(at: "Stickers/Star.png"))
    }

    /// The Mac's popover closes with a click beside it, also while the picture is written.
    func testASaveThatFailsAfterTheFormClosedIsToldByTheWindow() async throws {
        let formClosed = DispatchSemaphore(value: 0)
        let saving = StickerSaving(draft: StickerDraft {
            formClosed.wait()
            throw MadeUpFailure()
        }, stickers: makeCollection())
        let save = Task { await saving.save(named: "Star") }
        try await waitUntil("the save is under way") { saving.isUnderWay }
        saving.formDidClose()
        formClosed.signal()
        let wasSaved = await save.value
        XCTAssertFalse(wasSaved)
        XCTAssertEqual(windowProblems, ["The made-up picture is too made up."])
        XCTAssertNil(saving.problem)
    }

    func testAFolderThatCannotBeReadShowsWhyAndNotThatThereAreNoStickers() async throws {
        try vault.writeFile("Stickers/Star.png", text: "png")
        let folder = vault.location(of: "Stickers")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // So the vault can be removed.
        guard case .unreadable(let message) = await StickerGrid.listing(of: makeCollection()) else { return XCTFail("The locked folder was listed.") }
        XCTAssertFalse(message.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        let listing = await StickerGrid.listing(of: makeCollection())
        XCTAssertEqual(listing, .listed([try VaultPath("Stickers/Star.png")]))
    }

    /// A window's views get the stickers of the vault opened last (`StickerLayer`).
    func testTheViewsOfAWindowGetTheStickersOfTheVaultOpenedLast() async throws {
        final class Received { var stickers: StickerCollection? }
        struct Probe: View {
            let received: Received
            @Environment(\.stickers) private var stickers
            var body: some View {
                Color.clear.onChange(of: stickers.map(ObjectIdentifier.init), initial: true) { received.stickers = stickers }
            }
        }
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Stickers/Star.png": "png"])
        let received = Received()
        let layer = StickerLayer(store: { workspace.store }, makeStickers: { workspace.makeStickerCollection() })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Probe(received: received).modifier(layer))
        window.showInvisibly()
        defer { window.close() }
        try await waitUntil("the first vault's stickers arrive") { received.stickers != nil }
        let firstVaultsStickers = try await XCTUnwrap(received.stickers).stickers()
        XCTAssertEqual(firstVaultsStickers.map(\.stem), ["Star"])

        let first = received.stickers
        let secondVault = try testBed.makeVault(files: ["Stickers/Heart.png": "png"])
        try await workspace.openFolderAsVault(secondVault)
        try await waitUntil("the second vault's stickers arrive") { received.stickers != nil && received.stickers !== first }
        let secondVaultsStickers = try await XCTUnwrap(received.stickers).stickers()
        XCTAssertEqual(secondVaultsStickers.map(\.stem), ["Heart"])
    }

    func testTheArrowKeysMoveTheHighlightFromTheFirstStickerAndTheSearchKeepsItAmongThoseShown() throws {
        let stickers = try (1...7).map { number in try VaultPath("Stickers/\(number).png") }
        XCTAssertEqual(StickerHighlight.current(nil, among: stickers), stickers[0], "Return places the first before any arrow.")
        XCTAssertEqual(StickerHighlight.reached(from: nil, direction: .right, among: stickers, columnCount: 3), stickers[1])
        XCTAssertEqual(StickerHighlight.reached(from: stickers[1], direction: .down, among: stickers, columnCount: 3), stickers[4])
        XCTAssertEqual(StickerHighlight.reached(from: stickers[4], direction: .up, among: stickers, columnCount: 3), stickers[1])
        XCTAssertEqual(StickerHighlight.current(stickers[4], among: [stickers[2], stickers[3]]), stickers[2], "The search left it out: the first one found.")
        XCTAssertNil(StickerHighlight.current(stickers[4], among: []))
        XCTAssertNil(StickerHighlight.reached(from: nil, direction: .down, among: [], columnCount: 3))
    }

    func testAWindowWithoutAVaultHasNoStickersAndASavedOneShowsInTheFileList() async throws {
        let workspace = WorkspaceModel()
        XCTAssertNil(workspace.makeStickerCollection(), "No vault, no stickers.")
        workspace.folderAccess = FolderAccess(root: vault.root)
        workspace.store = VaultStore(root: vault.root)
        workspace.index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        await workspace.listings.listAgain()
        XCTAssertTrue(workspace.listings.rootEntries.isEmpty)
        let collection = try XCTUnwrap(workspace.makeStickerCollection())
        let saved = try await collection.save(named: "Star") { Data("png".utf8) }
        XCTAssertTrue(vault.fileExists(at: saved.rawValue))
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path), [saved.parent], "The stickers folder is a folder like any other.")
    }

    /// The stickers vanished from the list, and the next one went into a new folder of the old name.
    func testARenamedStickersFolderStaysTheOneUsed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Stickers/Star.png": "png"])
        let collection = try XCTUnwrap(workspace.makeStickerCollection())
        try await waitUntil("the vault is read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.move(StickerListing.defaultFolder, to: try VaultPath("Icons"))
        let stickers = try await collection.stickers()
        XCTAssertEqual(stickers.map(\.rawValue), ["Icons/Star.png"])
        let saved = try await collection.save(named: "Heart") { Data("png".utf8) }
        XCTAssertEqual(saved.rawValue, "Icons/Heart.png")
        XCTAssertEqual(collection.folderName, "“Icons”")
    }

    /// Save beside the name field had the color chosen on the device, and Graphite's own blue without one.
    func testTheNameFormHasTheAccentOfTheWindowsVault() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [".obsidian/appearance.json": ##"{"accentColor": "#445566"}"##])
        await workspace.appearance.reload()
        let collection = try XCTUnwrap(workspace.makeStickerCollection())
        XCTAssertEqual(collection.accentColor(), GraphitePreferences.accentColor(forHex: "#445566"))

        workspace.preferences.chosenAccentHex = "#112233"
        XCTAssertEqual(collection.accentColor(), GraphitePreferences.accentColor(forHex: "#112233"), "The device's choice comes first.")
    }

    func testAStickersPictureIsDecodedNoLargerThanItIsShown() {
        let size = CGSize(width: 72, height: 72)
        XCTAssertEqual(VaultPictureThumbnail.decodedPixelWidth(for: size, scale: 2, contentMode: .fit), 144)
        XCTAssertEqual(VaultPictureThumbnail.decodedPixelWidth(for: size, scale: 2), 288, "A picture that fills its square can be wider than it.")
    }

    func testTheGridFindsAStickerByPartOfItsNameWhateverItsCapitalsAndAccents() throws {
        let stickers = [try VaultPath("Stickers/Red Étoile.png"), try VaultPath("Stickers/Arrow.png")]
        XCTAssertEqual(StickerGrid.matching(stickers, searchText: " etoile "), [stickers[0]])
        XCTAssertEqual(StickerGrid.matching(stickers, searchText: "  "), stickers)
        XCTAssertEqual(StickerGrid.matching(stickers, searchText: "png"), [], "The ending is no part of the name shown.")
    }

    /// In Turkish `I` is the capital of `ı`: "istanbul" and "idea" found none of these.
    func testTheGridFindsAStickerOfAnyLanguageOnATurkishDevice() throws {
        let stickers = [try VaultPath("Stickers/Istanbul.png"), try VaultPath("Stickers/Idea.png")]
        for identifier in ["tr_TR", "az_AZ", "en_US"] {
            let locale = Locale(identifier: identifier)
            XCTAssertEqual(StickerGrid.matching(stickers, searchText: "istanbul", locale: locale), [stickers[0]], identifier)
            XCTAssertEqual(StickerGrid.matching(stickers, searchText: "idea", locale: locale), [stickers[1]], identifier)
        }
    }
}
#endif
