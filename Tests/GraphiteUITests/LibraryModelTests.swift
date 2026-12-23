/**
 * File: LibraryModelTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A look chosen in Graphite on the Mac is written where Finder reads it, so the tile
 *
 * Authors: Bahey Shalash
 * Version: 0.18
 * Date: 23/12/2026
 */

import XCTest
import CoreGraphics
import GraphiteCore
import GraphiteApple
import GraphiteTestSupport
#if os(macOS)
import AppKit
#endif
@testable import GraphiteUI

@MainActor
final class LibraryModelTests: XCTestCase {
    private var vault: URL!

    override func setUp() async throws {
        let files = ["Courses/Week 1.pdf": "x", "Courses/Summary.md": "x", "Courses/Photos/board.png": "x", "Inbox.md": "x"]
        vault = try TemporaryVault.make(prefix: "LibraryModel", files: files, for: self).root
    }

    private func source(identifier: UUID = UUID()) -> LibraryModel.Source {
        let loader = LibraryPreviewLoader(root: vault) { _, _ in nil }
        return LibraryModel.Source(vaultIdentifier: identifier, store: VaultStore(root: vault), finderAttributes: FinderFolderAttributes(root: vault)) { path, longerSidePixels in
            await loader.preview(of: path, longerSidePixels: longerSidePixels)
        }
    }

    func testListsTheVaultRootFoldersFirst() async {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        XCTAssertEqual(library.items.map(\.path.rawValue), ["Courses", "Inbox.md"])
    }

    func testShowingAFolderListsItAndTheFilterApplies() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        await library.show(try VaultPath("Courses"))
        XCTAssertEqual(library.items.map(\.path.name), ["Photos", "Summary.md", "Week 1.pdf"])
        library.filter = .notebooks
        await library.filterTask?.value
        XCTAssertEqual(library.items.map(\.path.name), ["Photos", "Week 1.pdf"])
    }

    /// The library lists a folder in the file list's sort order, folders first in each, and a filter keeps that order.
    func testTheListingFollowsTheSortOrderAndTheFilterKeepsIt() async throws {
        let courses = vault.appendingPathComponent("Courses")
        let older = Date(timeIntervalSince1970: 1_700_000_000), newer = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes([.modificationDate: newer], ofItemAtPath: courses.appendingPathComponent("Summary.md").path)
        try FileManager.default.setAttributes([.modificationDate: older], ofItemAtPath: courses.appendingPathComponent("Week 1.pdf").path)
        let library = LibraryModel()
        let orders: [(FileSortOrder, [String])] = [
            (.alphabetical, ["Photos", "Summary.md", "Week 1.pdf"]),
            (.alphabeticalReverse, ["Photos", "Week 1.pdf", "Summary.md"]),
            (.byModifiedTime, ["Photos", "Summary.md", "Week 1.pdf"]),
            (.byModifiedTimeReverse, ["Photos", "Week 1.pdf", "Summary.md"]),
        ]
        for (order, expectedNames) in orders {
            await library.reload(source: source(), sortOrder: order)
            await library.show(try VaultPath("Courses"))
            library.filter = .all
            await library.filterTask?.value
            XCTAssertEqual(library.items.map(\.path.name), expectedNames, "\(order)")
            library.filter = .notebooks
            await library.filterTask?.value
            XCTAssertEqual(library.items.map(\.path.name), expectedNames.filter { name in !name.hasSuffix(".md") }, "\(order) filtered")
        }
    }

    func testAnotherVaultStartsAtItsRoot() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        await library.show(try VaultPath("Courses"))
        await library.reload(source: source(), sortOrder: .alphabetical)
        XCTAssertEqual(library.folder, .root)
    }

    func testAFolderDeletedWhileShownGoesUpToOneThatExists() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        await library.show(try VaultPath("Courses/Photos"))
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Courses/Photos"))
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        XCTAssertEqual(library.folder, try VaultPath("Courses"))
        XCTAssertNil(library.failure)
    }

    func testAFolderStyleIsSavedInTheVault() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        await library.setStyle(FolderStyle(color: .green, mark: .symbol("flask")), for: try VaultPath("Courses"))
        XCTAssertNil(library.failure)
        XCTAssertEqual(library.folderLooks.styles.style(for: try VaultPath("Courses")), FolderStyle(color: .green, mark: .symbol("flask")))
        let stored = try FolderStyleList(configurationData: Data(contentsOf: vault.appendingPathComponent(FolderStyleList.configurationPath)))
        XCTAssertEqual(stored.style(for: try VaultPath("Courses"))?.color, .green)
    }

    #if os(macOS)
    /// A look chosen in Graphite on the Mac is written where Finder reads it, so the tile
    /// then shows the system's own icon of the folder.
    func testOnTheMacALookIsWrittenWhereFinderReadsIt() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        let style = FolderStyle(color: .orange, mark: .emoji("🥸"))

        await library.setStyle(style, for: courses)

        XCTAssertNil(library.failure)
        XCTAssertEqual(library.folderLooks.finderLooks[courses]?.style, style)
        XCTAssertEqual(library.folderLooks.shownLook(of: courses), .drawnByFinder(style))
        await library.setStyle(nil, for: courses)
        XCTAssertEqual(library.folderLooks.shownLook(of: courses), .plain)
    }

    /// Writing a picture draws Finder's icon first, which took longer than Clear, chosen right after it: the picture came
    /// back on the folder (HUNT-638).
    func testTheLastLookChosenStaysWhenAnEarlierOneTakesLongerToWrite() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let framedPicture = try XCTUnwrap(context.makeImage())
        let chosenPicture = await library.setPicture(framedPicture, layout: .onFolder, color: nil, for: courses)
        var pictureInRed = try XCTUnwrap(chosenPicture)
        pictureInRed.color = .red

        let folderLooks = library.folderLooks
        let slowChoice = Task { [pictureInRed] in await folderLooks.writeFinderLook(pictureInRed, of: courses) }
        let lastChoice = Task { await folderLooks.writeFinderLook(nil, of: courses) }
        let areWritten = await [slowChoice.value, lastChoice.value]

        XCTAssertEqual(areWritten, [true, true])
        XCTAssertEqual(FinderFolderAttributes(root: vault).look(of: courses), .plain)
        XCTAssertEqual(folderLooks.finderLooks[courses], .plain)
    }
    #endif

    /// A folder's picture is saved in the vault and drawn on the folder's tile while it is on screen.
    func testAPictureIsSavedAndDrawnOnTheTile() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        let courses = try XCTUnwrap(library.items.first { entry in entry.path.rawValue == "Courses" })
        // As SwiftUI rebuilds a grid: the new tile appears before the old one goes.
        library.tileAppeared(courses)
        library.tileAppeared(courses)
        library.tileDisappeared(courses)
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))

        // Red: a color Finder's custom icon cannot show, so the tile draws the picture itself on every platform.
        let style = await library.setPicture(try XCTUnwrap(context.makeImage()), layout: .onFolder, color: .red, for: courses.path)

        let picture = try XCTUnwrap(style?.picture)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try picture.path.url(in: vault).path))
        // On the Mac the picture becomes Finder's custom icon, so the tile is the system's icon.
        XCTAssertEqual(library.folderLooks.shownLook(of: courses.path), .drawnByFinder(try XCTUnwrap(style)))
        try await waitUntil("the tile has its picture", timeoutSeconds: 5) { library.folderLooks.tileImages[courses.path] != nil }
    }

    /// A Genmoji or sticker chosen with the folder popover's Emoji button is the folder's picture, placed on the folder:
    /// a 512-pixel square PNG in the vault, transparent around the sticker (Docs/Genmoji-icons-todo.md).
    func testAStickerFromTheEmojiButtonIsSavedAsAPictureOnTheFolder() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        let actions = FolderPictureActions(findVaultPictures: { _ in [] }, readVaultPicture: { _ in Data() },
                                           applyPicture: { picture, layout, color in await library.setPicture(picture, layout: layout, color: color, for: courses) },
                                           drawPreview: { _ in nil }, drawFolderArt: { _ in nil })
        let sticker = StickerPicture(imageContent: TestStickerContent.heic(sides: [40, 160]), contentDescription: "red disc")

        let style = try await FolderCustomizationPopover.applySticker(sticker, color: .red, actions: actions)

        XCTAssertNil(library.failure)
        let picture = try XCTUnwrap(style?.picture)
        XCTAssertEqual(picture.layout, .onFolder)
        XCTAssertEqual(style?.color, .red)
        let saved = try XCTUnwrap(FolderIconRenderer.decodedPicture(from: Data(contentsOf: try picture.path.url(in: vault))))
        XCTAssertEqual(saved.width, FolderIconRenderer.outputPixels)
        XCTAssertEqual(saved.height, FolderIconRenderer.outputPixels)
        let context = try XCTUnwrap(CGContext(data: nil, width: saved.width, height: saved.height, bitsPerComponent: 8, bytesPerRow: saved.width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(saved, in: CGRect(x: 0, y: 0, width: saved.width, height: saved.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(bytes[3], 0, "The corner outside the sticker stays transparent on the folder")
        XCTAssertEqual(bytes[(256 * saved.width + 256) * 4 + 3], 255)
    }

    func testAStickerWithoutAPictureLeavesTheFolderAsItWas() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        var appliedCount = 0
        let actions = FolderPictureActions(findVaultPictures: { _ in [] }, readVaultPicture: { _ in Data() },
                                           applyPicture: { _, _, _ in appliedCount += 1; return nil },
                                           drawPreview: { _ in nil }, drawFolderArt: { _ in nil })
        do {
            _ = try await FolderCustomizationPopover.applySticker(StickerPicture(imageContent: Data("none".utf8), contentDescription: ""),
                                                                  color: nil, actions: actions)
            XCTFail("A sticker without a picture is refused")
        } catch {
            XCTAssertEqual(error as? StickerPicture.Failure, .noPicture)
        }
        XCTAssertEqual(appliedCount, 0)
    }

    /// The reported bug of 2026-10-21: looks chosen before Graphite wrote folder attributes
    /// showed in Graphite and not in Files. Listing the folder now writes them.
    func testALookOnlyInGraphitesFileIsWrittenToTheFolderWhenListed() async throws {
        let styleFile = vault.appendingPathComponent(FolderStyleList.configurationPath)
        try FileManager.default.createDirectory(at: styleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"folders": {"Courses": {"color": "red", "emoji": "⚡️"}}}"#.utf8).write(to: styleFile)
        let library = LibraryModel()

        await library.reload(source: source(), sortOrder: .alphabetical)

        let courses = try VaultPath("Courses")
        XCTAssertNil(library.failure)
        let written = FinderFolderAttributes(root: vault).look(of: courses)
        XCTAssertEqual(written.style, FolderStyle(color: .red, mark: .emoji("⚡️")))
        XCTAssertEqual(library.folderLooks.shownLook(of: courses), .drawnByFinder(FolderStyle(color: .red, mark: .emoji("⚡️"))))
    }

    /// A look changed in Finder or Files after Graphite's becomes Graphite's style too.
    func testALookChangedInFinderIsAdoptedWhenListed() async throws {
        let styleFile = vault.appendingPathComponent(FolderStyleList.configurationPath)
        try FileManager.default.createDirectory(at: styleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"folders": {"Courses": {"color": "orange", "symbol": "airplane"}}}"#.utf8).write(to: styleFile)
        let path = vault.appendingPathComponent("Courses").path
        let tags = try PropertyListSerialization.data(fromPropertyList: ["Green\n2"], format: .binary, options: 0)
        let icon = Data(#"{"sym":"airplane"}"#.utf8)
        let information = Data([0, 0, 0, 0, 0, 0, 0, 0, 0x04] + [UInt8](repeating: 0, count: 23))
        for (name, attributeData) in [(FinderFolderLook.tagsAttributeName, tags), (FinderFolderLook.iconAttributeName, icon),
                                      (FinderFolderLook.finderInformationAttributeName, information)] {
            XCTAssertEqual(attributeData.withUnsafeBytes { buffer in setxattr(path, name, buffer.baseAddress, buffer.count, 0, 0) }, 0)
        }
        let library = LibraryModel()

        await library.reload(source: source(), sortOrder: .alphabetical)

        let stored = try FolderStyleList(configurationData: Data(contentsOf: styleFile)).style(for: try VaultPath("Courses"))
        XCTAssertEqual(stored, FolderStyle(color: .green, mark: .symbol("airplane")))
    }

    /// A listing reads the folder's attributes while another look is chosen: what it read just before the look was written
    /// passed for a change made in Finder, and the former look came back.
    func testALookReadJustBeforeAnotherIsWrittenDoesNotComeBack() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        await library.setStyle(FolderStyle(color: .red), for: courses)
        let (heldReads, holdRead) = AsyncStream.makeStream(of: Void.self)
        let (releases, release) = AsyncStream.makeStream(of: Void.self)
        library.folderLooks.readLooks = { attributes, folders in
            let looks = Dictionary(uniqueKeysWithValues: folders.map { folder in (folder, attributes.look(of: folder)) })
            holdRead.yield()
            for await _ in releases { break }
            return looks
        }

        let listing = Task { await library.reload(source: self.source(identifier: identifier), sortOrder: .alphabetical) }
        for await _ in heldReads { break }
        await library.setStyle(FolderStyle(color: .green), for: courses)
        // The held read, and the one that reads the changed folder again.
        release.yield()
        release.yield()
        await listing.value

        XCTAssertEqual(library.folderLooks.finderLooks[courses]?.style, FolderStyle(color: .green))
        XCTAssertEqual(FinderFolderAttributes(root: vault).look(of: courses).style, FolderStyle(color: .green))
        let stored = try FolderStyleList(configurationData: Data(contentsOf: vault.appendingPathComponent(FolderStyleList.configurationPath)))
        XCTAssertEqual(stored.style(for: courses), FolderStyle(color: .green))
    }

    /// The style is saved before the folder's attributes are written, and a listing in between finds the former look there.
    func testAListingWhileALookIsWrittenLeavesTheNewStyle() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        await library.setStyle(FolderStyle(color: .red), for: courses)
        library.folderLooks.beginLookChange(of: courses)
        _ = try await VaultStore(root: vault).updateFolderStyles { @Sendable styles in styles.setStyle(FolderStyle(color: .green), for: courses) }

        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)

        let styleFile = vault.appendingPathComponent(FolderStyleList.configurationPath)
        XCTAssertEqual(try FolderStyleList(configurationData: Data(contentsOf: styleFile)).style(for: courses), FolderStyle(color: .green))
        library.folderLooks.endLookChange(of: courses)
    }

    /// Two windows on one vault: one listed the folder between the other's saving of a style and its writing to the folder.
    func testALookOneWindowChangesIsLeftAloneAndThenShownByTheOther() async throws {
        let identifier = UUID(), changes = FolderLookChanges()
        var sharedSource = source(identifier: identifier)
        sharedSource.folderLookChanges = changes
        let first = LibraryModel(), second = LibraryModel()
        await first.reload(source: sharedSource, sortOrder: .alphabetical)
        await second.reload(source: sharedSource, sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        await first.setStyle(FolderStyle(color: .red), for: courses)
        XCTAssertEqual(second.folderLooks.shownLook(of: courses), .drawnByFinder(FolderStyle(color: .red)), "Shown without a listing.")

        changes.begin(for: courses)
        _ = try await VaultStore(root: vault).updateFolderStyles { @Sendable styles in styles.setStyle(FolderStyle(color: .green), for: courses) }
        await second.reload(source: sharedSource, sortOrder: .alphabetical)
        let styleFile = vault.appendingPathComponent(FolderStyleList.configurationPath)
        XCTAssertEqual(try FolderStyleList(configurationData: Data(contentsOf: styleFile)).style(for: courses), FolderStyle(color: .green))
        _ = await first.folderLooks.writeFinderLook(FolderStyle(color: .green), of: courses)
        changes.end(for: courses)
        XCTAssertEqual(second.folderLooks.finderLooks[courses]?.style, FolderStyle(color: .green), "A folder left out of a listing is not forgotten.")
        XCTAssertFalse(changes.isUnderWay(for: courses))
    }

    /// A style from another device can arrive before the folder's attributes: the former look, still there, passed for one
    /// changed in Finder and took the place of the new one. A look changed in Finder afterwards still counts.
    func testAStyleFromAnotherDeviceIsNotUndoneByTheLookItReplaces() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        let courses = try VaultPath("Courses")
        let star = FolderStyle(color: .red, mark: .symbol("star.fill")), heart = FolderStyle(color: .red, mark: .symbol("heart.fill"))
        await library.setStyle(star, for: courses)
        _ = try await VaultStore(root: vault).updateFolderStyles { @Sendable styles in styles.setStyle(heart, for: courses) }

        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)

        let attributes = FinderFolderAttributes(root: vault)
        XCTAssertEqual(library.folderLooks.styles.style(for: courses), heart)
        XCTAssertEqual(attributes.look(of: courses).style, heart)

        try attributes.write(FinderFolderLookChange.change(for: star, from: attributes.look(of: courses), colorTagNames: [:]), to: courses)
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        XCTAssertEqual(library.folderLooks.styles.style(for: courses), star)
    }

    #if os(macOS)
    /// A style can arrive before its picture: an alert said Finder could not be given the look, and it was not tried again
    /// when the picture came.
    func testAStyleThatArrivesBeforeItsPictureWaitsWithoutAnAlert() async throws {
        let store = VaultStore(root: vault), courses = try VaultPath("Courses")
        let context = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let picture = try await store.saveFolderPicture(FolderIconRenderer.pngData(of: try XCTUnwrap(context.makeImage())))
        let style = FolderStyle(color: .red, mark: .picture(FolderPicture(path: picture, layout: .onFolder)))
        _ = try await store.updateFolderStyles { @Sendable styles in styles.setStyle(style, for: courses) }
        let location = try picture.url(in: vault), pictureNotArrived = vault.appendingPathComponent("not-arrived.png")
        try FileManager.default.moveItem(at: location, to: pictureNotArrived)
        let identifier = UUID(), attributes = FinderFolderAttributes(root: vault)
        let library = LibraryModel()
        var attributeDates: Set<Date> = []

        for _ in 0..<2 {
            await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
            XCTAssertNil(library.failure)
            XCTAssertEqual(library.folderLooks.shownLook(of: courses), .drawnByGraphite(style))
            XCTAssertEqual(attributes.look(of: courses).style, FolderStyle(color: .red), "The color is written meanwhile.")
            XCTAssertFalse(attributes.look(of: courses).showsCustomIconFile)
            let values = try URL(fileURLWithPath: vault.appendingPathComponent("Courses").path).resourceValues(forKeys: [.attributeModificationDateKey])
            attributeDates.insert(try XCTUnwrap(values.attributeModificationDate))
        }
        XCTAssertEqual(attributeDates.count, 1, "A listing that finds it still waiting writes nothing, which would be reported and listed again.")

        try FileManager.default.moveItem(at: pictureNotArrived, to: location)
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        XCTAssertNil(library.failure)
        XCTAssertTrue(attributes.look(of: courses).showsCustomIconFile)
        XCTAssertEqual(library.folderLooks.shownLook(of: courses), .drawnByFinder(style))
    }

    /// A picture of one color, saved for a folder.
    private func savedPicture(red: CGFloat, in store: VaultStore) async throws -> FolderPicture {
        let context = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        return FolderPicture(path: try await store.saveFolderPicture(FolderIconRenderer.pngData(of: try XCTUnwrap(context.makeImage()))), layout: .onFolder)
    }

    /// The library as a new launch shows it, with what the device keeps.
    private func listedLibrary(of identifier: UUID, keptIn defaults: UserDefaults) async -> LibraryModel {
        var source = source(identifier: identifier)
        source.folderLookChanges = FolderLookChanges(writtenIcons: WrittenFolderIcons(defaults: defaults, vaultIdentifier: identifier))
        let library = LibraryModel()
        await library.reload(source: source, sortOrder: .alphabetical)
        return library
    }

    /// Removing a folder's picture in Finder, as Get Info does, was undone by the next listing while the folder had a color.
    func testAPictureRemovedInFinderStaysRemoved() async throws {
        let store = VaultStore(root: vault), courses = try VaultPath("Courses"), identifier = UUID()
        let defaults = try IsolatedDeviceState.make(prefix: "LibraryModel", for: self).preferences, attributes = FinderFolderAttributes(root: vault)
        let style = FolderStyle(color: .red, mark: .picture(try await savedPicture(red: 1, in: store)))
        await listedLibrary(of: identifier, keptIn: defaults).setStyle(style, for: courses)
        XCTAssertTrue(attributes.look(of: courses).showsCustomIconFile)

        XCTAssertTrue(NSWorkspace.shared.setIcon(nil, forFile: vault.appendingPathComponent("Courses").path, options: []))
        let library = await listedLibrary(of: identifier, keptIn: defaults)

        XCTAssertFalse(attributes.look(of: courses).showsCustomIconFile)
        XCTAssertEqual(library.folderLooks.shownLook(of: courses), .drawnByFinder(FolderStyle(color: .red)))
        let storedStyle = try await store.folderStyles().style(for: courses)
        XCTAssertEqual(storedStyle, FolderStyle(color: .red))
        XCTAssertNil(defaults.object(forKey: WrittenFolderIcons.defaultsKey(forVault: identifier)), "Chosen again, the picture is written again.")
    }

    /// A folder put in the place of the one with the icon, as from a backup without it, and a device that knows nothing yet.
    func testAPictureIsWrittenAgainWhereNothingIsKnownOfItsRemoval() async throws {
        let store = VaultStore(root: vault), courses = try VaultPath("Courses"), identifier = UUID()
        let defaults = try IsolatedDeviceState.make(prefix: "LibraryModel", for: self).preferences, attributes = FinderFolderAttributes(root: vault)
        let style = FolderStyle(color: .red, mark: .picture(try await savedPicture(red: 1, in: store)))
        await listedLibrary(of: identifier, keptIn: defaults).setStyle(style, for: courses)
        let location = vault.appendingPathComponent("Courses")
        try FileManager.default.moveItem(at: location, to: vault.appendingPathComponent("Former"))
        try FileManager.default.createDirectory(at: location, withIntermediateDirectories: false)

        _ = await listedLibrary(of: identifier, keptIn: defaults)
        XCTAssertTrue(attributes.look(of: courses).showsCustomIconFile, "Another folder.")

        XCTAssertTrue(NSWorkspace.shared.setIcon(nil, forFile: location.path, options: []))
        _ = await listedLibrary(of: UUID(), keptIn: defaults)
        XCTAssertTrue(attributes.look(of: courses).showsCustomIconFile, "Another device.")
        let storedStyle = try await store.folderStyles().style(for: courses)
        XCTAssertEqual(storedStyle, style)
    }

    /// Another picture chosen on the iPad arrives as a style: Finder and the library kept the picture before it.
    func testAnotherPictureFromAnotherDeviceReplacesTheIconGraphiteWrote() async throws {
        let store = VaultStore(root: vault), courses = try VaultPath("Courses"), identifier = UUID()
        let defaults = try IsolatedDeviceState.make(prefix: "LibraryModel", for: self).preferences, attributes = FinderFolderAttributes(root: vault)
        let former = FolderStyle(color: .red, mark: .picture(try await savedPicture(red: 1, in: store)))
        let newer = FolderStyle(color: .red, mark: .picture(try await savedPicture(red: 0.5, in: store)))
        await listedLibrary(of: identifier, keptIn: defaults).setStyle(former, for: courses)
        let formerFiles = attributes.iconFiles(of: courses)
        _ = try await store.updateFolderStyles { @Sendable styles in styles.setStyle(newer, for: courses) }

        _ = await listedLibrary(of: identifier, keptIn: defaults)
        let newerFiles = attributes.iconFiles(of: courses)
        XCTAssertNotNil(newerFiles?.iconFileNumber)
        XCTAssertNotEqual(newerFiles, formerFiles)
        _ = await listedLibrary(of: identifier, keptIn: defaults)
        XCTAssertEqual(attributes.iconFiles(of: courses), newerFiles, "Written once.")

        // The person's own icon, set in Finder since, is left alone.
        let ownIcon = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        XCTAssertTrue(NSWorkspace.shared.setIcon(ownIcon, forFile: vault.appendingPathComponent("Courses").path, options: []))
        let ownFiles = attributes.iconFiles(of: courses)
        _ = try await store.updateFolderStyles { @Sendable styles in styles.setStyle(former, for: courses) }
        _ = await listedLibrary(of: identifier, keptIn: defaults)
        XCTAssertEqual(attributes.iconFiles(of: courses), ownFiles)
    }
    #endif

    /// A look set in Finder, and not in Graphite, shows in the library.
    func testALookSetOnlyInFinderIsShown() async throws {
        let path = vault.appendingPathComponent("Courses").path
        let icon = Data(#"{"sym":"star.fill"}"#.utf8)
        let information = Data([0, 0, 0, 0, 0, 0, 0, 0, 0x04] + [UInt8](repeating: 0, count: 23))
        XCTAssertEqual(icon.withUnsafeBytes { buffer in setxattr(path, FinderFolderLook.iconAttributeName, buffer.baseAddress, buffer.count, 0, 0) }, 0)
        XCTAssertEqual(information.withUnsafeBytes { buffer in setxattr(path, FinderFolderLook.finderInformationAttributeName, buffer.baseAddress, buffer.count, 0, 0) }, 0)
        let library = LibraryModel()

        await library.reload(source: source(), sortOrder: .alphabetical)

        XCTAssertEqual(library.folderLooks.shownLook(of: try VaultPath("Courses")), .drawnByFinder(FolderStyle(mark: .symbol("star.fill"))))
    }

    /// HUNT-373, the reported folder of 2026-11-19: iCloud Drive left its red tag as
    /// `"Red\n1"`, Finder showed it red, and Graphite had saved it gray. Listing it gives the
    /// style its red back, and Graphite draws the tile, as the system's icon would be gray.
    func testAFolderWhoseTagNumberICloudRewroteShowsItsNamedColor() async throws {
        let styleFile = vault.appendingPathComponent(FolderStyleList.configurationPath)
        try FileManager.default.createDirectory(at: styleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"folders": {"Courses": {"color": "gray", "symbol": "frying.pan.fill"}}}"#.utf8).write(to: styleFile)
        let path = vault.appendingPathComponent("Courses").path
        let tags = try PropertyListSerialization.data(fromPropertyList: ["Red\n1"], format: .binary, options: 0)
        let icon = Data(#"{"sym":"frying.pan.fill"}"#.utf8)
        let information = Data([0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x02] + [UInt8](repeating: 0, count: 22))
        for (name, attributeData) in [(FinderFolderLook.tagsAttributeName, tags), (FinderFolderLook.iconAttributeName, icon),
                                      (FinderFolderLook.finderInformationAttributeName, information)] {
            XCTAssertEqual(attributeData.withUnsafeBytes { buffer in setxattr(path, name, buffer.baseAddress, buffer.count, 0, 0) }, 0)
        }
        let library = LibraryModel()

        await library.reload(source: source(), sortOrder: .alphabetical)

        let courses = try VaultPath("Courses")
        let red = FolderStyle(color: .red, mark: .symbol("frying.pan.fill"))
        XCTAssertEqual(try FolderStyleList(configurationData: Data(contentsOf: styleFile)).style(for: courses), red)
        XCTAssertEqual(library.folderLooks.shownLook(of: courses), .drawnByGraphite(red))
        XCTAssertEqual(library.folderLooks.tagColors(of: courses), [.red])
    }

    func testHomeStartsShownAndStepsBackWhenADocumentIsChosen() async {
        let library = LibraryModel()
        XCTAssertTrue(library.isShownAsHome)
        library.leaveHome()
        XCTAssertFalse(library.isShownAsHome)
        await library.showHome()
        XCTAssertTrue(library.isShownAsHome)
    }

    func testHomeReturnsToTheFolderShownThenToTheVaultRoot() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        await library.show(try VaultPath("Courses/Photos"))
        library.leaveHome()
        await library.showHome()
        XCTAssertTrue(library.isShownAsHome)
        XCTAssertEqual(library.folder, try VaultPath("Courses/Photos"))
        await library.showHome()
        XCTAssertEqual(library.folder, .root)
        XCTAssertEqual(library.items.map(\.path.rawValue), ["Courses", "Inbox.md"])
    }
}

extension LibraryModelTests {
    /// SwiftUI showed a rebuilt grid's tile before removing the old one; the old tile's
    /// disappearance cancelled the new tile's preview, and the grid stayed blank.
    func testAPreviewSurvivesItsOldTileDisappearingAfterTheNewOneAppeared() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        let note = try XCTUnwrap(library.items.first { entry in entry.path.name == "Inbox.md" })
        library.tileAppeared(note)
        library.tileAppeared(note)
        library.tileDisappeared(note)
        try await waitUntil("the preview is drawn") { library.visiblePreviews[note.path] != nil }
        library.tileDisappeared(note)
        XCTAssertNil(library.visiblePreviews[note.path])
    }
}

// MARK: Regression tests for the delta audit's findings

/// A render that waits until the test lets it finish, and records how many ran at once and
/// which were cancelled while they ran.
private actor RenderProbe {
    private(set) var startedPaths: [VaultPath] = []
    private(set) var cancelledPaths: [VaultPath] = []
    private(set) var maximumRunningCount = 0
    private var runningCount = 0
    private var waitingRenders: [CheckedContinuation<Void, Never>] = []

    func render(_ path: VaultPath) async -> LibraryTilePreview {
        startedPaths.append(path)
        runningCount += 1
        maximumRunningCount = max(maximumRunningCount, runningCount)
        await withCheckedContinuation { continuation in waitingRenders.append(continuation) }
        runningCount -= 1
        if Task.isCancelled { cancelledPaths.append(path) }
        return .kindIcon
    }

    func finishWaitingRenders() {
        for continuation in waitingRenders { continuation.resume() }
        waitingRenders = []
    }
}

extension LibraryModelTests {
    private func probedSource(_ probe: RenderProbe) -> LibraryModel.Source {
        LibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: vault), finderAttributes: FinderFolderAttributes(root: vault)) { path, _ in
            await probe.render(path)
        }
    }

    /// BUG-SHELL-07: a style file that is not Graphite's format made every folder "Can't Show
    /// This Folder", until the person deleted the hidden file by hand.
    func testAStyleFileNotInGraphitesFormatIsKeptAsideAndTheFolderStillShows() async throws {
        let styleFile = vault.appendingPathComponent(FolderStyleList.configurationPath)
        try FileManager.default.createDirectory(at: styleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"folders": []}"#.utf8).write(to: styleFile)
        let library = LibraryModel()

        await library.reload(source: source(), sortOrder: .alphabetical)

        XCTAssertEqual(library.items.map(\.path.rawValue), ["Courses", "Inbox.md"])
        XCTAssertEqual(library.failure, .folderStylesSetAside(keptCopyName: "graphite-folder-styles.unreadable.json"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: styleFile.path))
        let keptCopy = vault.appendingPathComponent(".obsidian/graphite-folder-styles.unreadable.json")
        XCTAssertEqual(try String(contentsOf: keptCopy, encoding: .utf8), #"{"folders": []}"#)
    }

    /// BUG-SHELL-08: a file that changed while its tile was on screen kept its old preview.
    func testAFileChangedWhileItsTileIsShownGetsANewPreview() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        try Data("Old text".utf8).write(to: vault.appendingPathComponent("Inbox.md"))
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        let note = try XCTUnwrap(library.items.first { entry in entry.path.name == "Inbox.md" })
        library.tileAppeared(note)
        try await waitUntil("the first preview is drawn") { self.noteText(in: library, at: note.path) == "Old text" }

        try Data("New, longer text".utf8).write(to: vault.appendingPathComponent("Inbox.md"))
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)

        try await waitUntil("the changed note's preview is drawn") { self.noteText(in: library, at: note.path) == "New, longer text" }
    }

    /// A notebook written in Graphite and saved after the library had listed its folder kept its blank tile:
    /// Graphite's own saves list no folder again, so the tile hears of the save itself.
    func testAFileGraphiteSavesWhileItsTileIsShownGetsANewPreview() async throws {
        let library = LibraryModel()
        try Data("Old text".utf8).write(to: vault.appendingPathComponent("Inbox.md"))
        await library.reload(source: source(), sortOrder: .alphabetical)
        let note = try XCTUnwrap(library.items.first { entry in entry.path.name == "Inbox.md" })
        library.tileAppeared(note)
        try await waitUntil("the first preview is drawn") { self.noteText(in: library, at: note.path) == "Old text" }

        try Data("New, longer text".utf8).write(to: vault.appendingPathComponent("Inbox.md"))
        await library.filesWereSaved([note.path, try VaultPath("Courses/Summary.md")])

        try await waitUntil("the saved note's preview is drawn") { self.noteText(in: library, at: note.path) == "New, longer text" }
        let listedNote = try XCTUnwrap(library.items.first { entry in entry.path == note.path })
        XCTAssertNotEqual(LibraryPreviewCache.Key(entry: listedNote), LibraryPreviewCache.Key(entry: note), "the tile is given the saved version")
    }

    /// BUG-SHELL-09: every tile on screen rendered at once, without a limit.
    func testNoMoreRendersRunAtOnceThanTheLimit() async throws {
        for number in 1...10 { try Data("x".utf8).write(to: vault.appendingPathComponent("Page \(number).md")) }
        let probe = RenderProbe()
        let library = LibraryModel()
        await library.reload(source: probedSource(probe), sortOrder: .alphabetical)
        let files = library.items.filter { entry in !entry.isDirectory }
        XCTAssertEqual(files.count, 11)

        for file in files { library.tileAppeared(file) }
        try await waitUntil("the first renders start") { await probe.startedPaths.count == LibraryModel.maximumConcurrentRenders }
        for _ in 0..<20 { await Task.yield() }
        let startedBeforeAnyFinished = await probe.startedPaths.count
        XCTAssertEqual(startedBeforeAnyFinished, LibraryModel.maximumConcurrentRenders)

        try await waitUntil("every tile has its preview") {
            await probe.finishWaitingRenders()
            return library.visiblePreviews.count == files.count
        }
        let maximumRunningCount = await probe.maximumRunningCount
        XCTAssertLessThanOrEqual(maximumRunningCount, LibraryModel.maximumConcurrentRenders)
    }

    /// BUG-SHELL-09: a tile scrolled away cancelled only the task waiting for its render; the
    /// render itself ran on in a detached task.
    func testATileScrolledAwayCancelsItsRender() async throws {
        let probe = RenderProbe()
        let library = LibraryModel()
        await library.reload(source: probedSource(probe), sortOrder: .alphabetical)
        let note = try XCTUnwrap(library.items.first { entry in entry.path.name == "Inbox.md" })

        library.tileAppeared(note)
        try await waitUntil("the render starts") { await probe.startedPaths == [note.path] }
        library.tileDisappeared(note)
        try await waitUntil("the render ends") {
            await probe.finishWaitingRenders()
            return await !probe.cancelledPaths.isEmpty
        }

        let cancelledPaths = await probe.cancelledPaths
        XCTAssertEqual(cancelledPaths, [note.path])
        XCTAssertNil(library.visiblePreviews[note.path])
    }

    /// CC-SHELL-11: the cache counted previews but not their memory.
    func testACachedPreviewCostsItsPixelsBytes() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        XCTAssertEqual(LibraryPreviewCache.costBytes(of: .picture(image)), image.bytesPerRow * 200)
        XCTAssertEqual(LibraryPreviewCache.costBytes(of: .note(NotePreviewSummary(blocks: [], firstPictureTarget: nil), picture: image)), image.bytesPerRow * 200)
        XCTAssertEqual(LibraryPreviewCache.costBytes(of: .kindIcon), 0)
        XCTAssertGreaterThanOrEqual(LibraryModel.cachedPreviewBytes / (LibraryModel.previewPixels * LibraryModel.previewPixels * 4), 16)
    }

    private func noteText(in library: LibraryModel, at path: VaultPath) -> String? {
        guard case .note(let summary, _) = library.visiblePreviews[path], case .paragraph(let text) = summary.blocks.first else { return nil }
        return String(text.characters)
    }
}

// MARK: Bug hunt, section 10

/// Answers "In iCloud" for a file until the test says it was downloaded, and counts the questions.
private actor DownloadProbe {
    private(set) var renderCount = 0
    private var isDownloaded = false

    func render() -> LibraryTilePreview {
        renderCount += 1
        return isDownloaded ? .kindIcon : .notDownloaded
    }

    func download() { isDownloaded = true }
}

extension LibraryModelTests {
    private func isNotDownloaded(_ preview: LibraryTilePreview?) -> Bool {
        if case .notDownloaded = preview { true } else { false }
    }

    /// HUNT-202: downloading a file changes neither its date nor its size, so its tile kept saying "In iCloud".
    func testATileSayingInICloudIsAskedAgainWhenTheFolderIsListedAgain() async throws {
        let probe = DownloadProbe()
        let identifier = UUID()
        let cloudSource = LibraryModel.Source(vaultIdentifier: identifier, store: VaultStore(root: vault), finderAttributes: FinderFolderAttributes(root: vault)) { _, _ in
            await probe.render()
        }
        let library = LibraryModel()
        await library.reload(source: cloudSource, sortOrder: .alphabetical)
        let note = try XCTUnwrap(library.items.first { entry in entry.path.name == "Inbox.md" })
        library.tileAppeared(note)
        try await waitUntil("the tile says it is in iCloud") { self.isNotDownloaded(library.visiblePreviews[note.path]) }

        await probe.download()
        await library.reload(source: cloudSource, sortOrder: .alphabetical)

        try await waitUntil("the tile shows the downloaded file") {
            guard let preview = library.visiblePreviews[note.path] else { return false }
            return !self.isNotDownloaded(preview)
        }
    }

    /// HUNT-202: a tile that already has its final preview is not rendered again by a listing that changed nothing.
    func testAFinishedPreviewIsNotRenderedAgainByAListingThatChangedNothing() async throws {
        let probe = DownloadProbe()
        await probe.download()
        let identifier = UUID()
        let cloudSource = LibraryModel.Source(vaultIdentifier: identifier, store: VaultStore(root: vault), finderAttributes: FinderFolderAttributes(root: vault)) { _, _ in
            await probe.render()
        }
        let library = LibraryModel()
        await library.reload(source: cloudSource, sortOrder: .alphabetical)
        let note = try XCTUnwrap(library.items.first { entry in entry.path.name == "Inbox.md" })
        library.tileAppeared(note)
        try await waitUntil("the preview is drawn") { library.visiblePreviews[note.path] != nil }
        await library.reload(source: cloudSource, sortOrder: .alphabetical)
        for _ in 0..<20 { await Task.yield() }
        let renderCount = await probe.renderCount
        XCTAssertEqual(renderCount, 1)
    }

    /// HUNT-213: the "Show" filter went back to All at every folder, including going up.
    func testTheFilterStaysWhenAnotherFolderIsOpenedAndEndsWithTheVault() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        library.filter = .notebooks
        await library.show(try VaultPath("Courses"))
        XCTAssertEqual(library.filter, .notebooks)
        XCTAssertEqual(library.items.map(\.path.name), ["Photos", "Week 1.pdf"])
        await library.show(.root)
        XCTAssertEqual(library.filter, .notebooks)
        await library.reload(source: source(), sortOrder: .alphabetical)
        XCTAssertEqual(library.filter, .all, "Another vault starts with everything shown.")
    }

    /// HUNT-205 and HUNT-215: the previous folder's tiles stayed under the new title, and a folder being listed read as empty.
    func testAFolderBeingListedShowsNoTilesOfThePreviousFolderAndIsNotYetListed() async throws {
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        XCTAssertTrue(library.hasListedFolder)
        XCTAssertFalse(library.items.isEmpty)

        let courses = try VaultPath("Courses")
        let opening = Task { await library.show(courses) }
        await Task.yield()
        XCTAssertTrue(library.items.isEmpty, "Nothing of the vault's root is shown under the new folder's title.")
        XCTAssertFalse(library.hasListedFolder)

        await opening.value
        XCTAssertTrue(library.hasListedFolder)
        XCTAssertEqual(library.items.map(\.path.name), ["Photos", "Summary.md", "Week 1.pdf"])
    }

    /// HUNT-631: two listings of a folder run side by side, and the older one, ending last, brought back the older contents.
    func testAnOlderListingThatEndsLastDoesNotTakeTheNewerOnesPlace() async throws {
        let identifier = UUID()
        let library = LibraryModel()
        let held = HeldListing()
        library.listChildren = { store, folder, sortOrder in
            let entries = try await store.children(of: folder, sortedBy: sortOrder)
            await held.waitIfFirst()
            return entries
        }
        let olderListing = Task { await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical) }
        try await waitUntil("the first listing has read the folder") { held.isHolding }
        try Data("x".utf8).write(to: vault.appendingPathComponent("New.md"))
        await library.reload(source: source(identifier: identifier), sortOrder: .alphabetical)
        XCTAssertEqual(library.items.map(\.path.rawValue), ["Courses", "Inbox.md", "New.md"])

        held.release()
        await olderListing.value

        XCTAssertEqual(library.items.map(\.path.rawValue), ["Courses", "Inbox.md", "New.md"])
    }

    /// HUNT-631: with two vaults open one after the other, the first one's root could come last and show in the second.
    func testAListingOfTheVaultLeftDoesNotShowInTheNextOne() async throws {
        let otherVault = try TemporaryVault.make(prefix: "OtherLibrary", files: ["Other.md": "x"], for: self).root
        let library = LibraryModel()
        let held = HeldListing()
        library.listChildren = { store, folder, sortOrder in
            let entries = try await store.children(of: folder, sortedBy: sortOrder)
            await held.waitIfFirst()
            return entries
        }
        let firstVaultListing = Task { await library.reload(source: source(), sortOrder: .alphabetical) }
        try await waitUntil("the first vault's root was read") { held.isHolding }
        let otherSource = LibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: otherVault),
                                              finderAttributes: FinderFolderAttributes(root: otherVault)) { _, _ in .kindIcon }
        await library.reload(source: otherSource, sortOrder: .alphabetical)

        held.release()
        await firstVaultListing.value

        XCTAssertEqual(library.items.map(\.path.rawValue), ["Other.md"])
    }

    /// HUNT-215: an empty folder, once listed, is empty and no longer "being listed".
    func testAnEmptyFolderIsListedAsEmpty() async throws {
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Empty"), withIntermediateDirectories: true)
        let library = LibraryModel()
        await library.reload(source: source(), sortOrder: .alphabetical)
        await library.show(try VaultPath("Empty"))
        XCTAssertTrue(library.items.isEmpty)
        XCTAssertTrue(library.hasListedFolder)
    }
}

/// Holds the first listing asked for after it has read its folder, until the test lets it go.
@MainActor
private final class HeldListing {
    private(set) var isHolding = false
    private var hasHeld = false
    private var continuation: CheckedContinuation<Void, Never>?

    func waitIfFirst() async {
        guard !hasHeld else { return }
        hasHeld = true
        await withCheckedContinuation { waiting in
            continuation = waiting
            isHolding = true
        }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}
