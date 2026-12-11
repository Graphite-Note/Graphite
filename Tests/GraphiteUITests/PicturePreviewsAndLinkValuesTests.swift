/**
 * File: PicturePreviewsAndLinkValuesTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Pictures show themselves where they are chosen or written (link suggestions in a note and in a property,
 *              a property's link value) instead of a photo symbol, and a link value is changed without Source mode.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

#if os(macOS)
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Asked for 2026-12-11: a property's value "is not really straightforward … I had to go into source mode to do it", and
/// "we should like show like a small preview rather than just a small random image icon".
@MainActor
final class PicturePreviewsAndLinkValuesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.orderOut(nil)
        window = nil
        testBed.tearDown()
    }

    // MARK: Suggestions and values

    func testAPictureSuggestedForALinkOrEmbedCarriesItsFileAndANoteDoesNot() async throws {
        let (workspace, vault) = try await openedVaultWithPicture(editing: "![[Pho")
        let session = try XCTUnwrap(workspace.markdownSession)
        let context = try XCTUnwrap(LinkCompletion.context(in: "![[Pho" as NSString, cursor: 6))
        let items = await CompletionProvider(workspace: workspace, session: session).items(for: context)

        let picture = try XCTUnwrap(items.first { item in item.id.hasPrefix("Media/Photo.png") })
        XCTAssertEqual(picture.pictureLocation?.standardizedFileURL, vault.appendingPathComponent("Media/Photo.png").standardizedFileURL,
                       "The row draws the picture itself")
        let note = try XCTUnwrap(items.first { item in item.title == "Photography" })
        XCTAssertNil(note.pictureLocation, "A note keeps its symbol")
    }

    func testAPropertysLinkSuggestionsAndItsPictureValueFindThePicture() async throws {
        let (workspace, vault) = try await openedVaultWithPicture(editing: "Text.")
        let notePath = try VaultPath("Editing.md")
        let suggested = await workspace.propertySuggestions(linkingFrom: notePath).notes(matching: "Pho")
        let picture = try XCTUnwrap(suggested.first { suggestion in suggestion.text.hasSuffix(".png") })
        let pictureFile = vault.appendingPathComponent("Media/Photo.png").standardizedFileURL
        XCTAssertEqual(picture.pictureLocation?.standardizedFileURL, pictureFile)
        XCTAssertNil(suggested.first { suggestion in suggestion.text == "Photography" }?.pictureLocation)

        let lookup = workspace.propertySuggestionLookup(linkingFrom: notePath)
        let pictureOfValue = try XCTUnwrap(lookup.pictureLocation)
        let valueLocation = await pictureOfValue("Photo.png")
        XCTAssertEqual(valueLocation?.standardizedFileURL, pictureFile, "`cover: \"[[Photo.png]]\"` shows the picture")
        let noteValueLocation = await pictureOfValue("Photography")
        XCTAssertNil(noteValueLocation, "A link to a note shows no picture")
    }

    func testChangingALinkAndLeavingItUnfinishedKeepsTheLinkItHad() {
        let before = "[[Photo.png]]"
        XCTAssertEqual(PropertyLinkTyping.textAfterChanging(before, draft: "[[Photo.png"), before, "Opened by Change Link and left")
        XCTAssertEqual(PropertyLinkTyping.textAfterChanging(before, draft: "[[Ga"), before, "A new link typed halfway")
        XCTAssertEqual(PropertyLinkTyping.textAfterChanging(before, draft: "[["), before, "Everything after [[ deleted")
        XCTAssertEqual(PropertyLinkTyping.textAfterChanging(before, draft: "[[Garden.png]]"), "[[Garden.png]]", "A new link written whole")
        XCTAssertEqual(PropertyLinkTyping.textAfterChanging(before, draft: "plain text"), "plain text", "Typed over with text")
    }

    func testLeavingTheFieldWritesWhatWasTypedAndAnUnfinishedChangeNothing() {
        let link = PropertyValue.text("[[Photo.png]]")
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "[[Pho", for: link, linkBeforeChanging: "[[Photo.png]]"),
                       PropertyDraftOutcome(newValue: nil, shownText: "[[Photo.png]]"), "The link stays and the field shows it again")
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "[[Garden.png]]", for: link, linkBeforeChanging: "[[Photo.png]]"),
                       PropertyDraftOutcome(newValue: .text("[[Garden.png]]"), shownText: nil))
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "[[", for: .empty, linkBeforeChanging: nil), PropertyDraftOutcome(),
                       "A new link property left at [[ writes nothing")
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "abc", for: .number(3), linkBeforeChanging: nil), PropertyDraftOutcome(shownText: "3"))
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "", for: .number(3), linkBeforeChanging: nil), PropertyDraftOutcome(newValue: .empty))
        XCTAssertEqual(PropertyDraftCommit.outcome(of: "2027-03-14", for: .date("2027-03-13"), linkBeforeChanging: nil),
                       PropertyDraftOutcome(newValue: .date("2027-03-14")))
    }

    func testOnlyAPicturesVaultPathHasAPictureLocation() throws {
        let root = URL(fileURLWithPath: "/Vault")
        XCTAssertEqual(try VaultPath("Media/Photo.png").pictureLocation(in: root)?.path, "/Vault/Media/Photo.png")
        XCTAssertEqual(try VaultPath("Media/Scan.JPG").pictureLocation(in: root)?.path, "/Vault/Media/Scan.JPG")
        XCTAssertNil(try VaultPath("Notes/Photo.md").pictureLocation(in: root))
        XCTAssertNil(try VaultPath("Slides.pdf").pictureLocation(in: root))
        XCTAssertNil(try VaultPath("Media/Photo.png").pictureLocation(in: nil), "No vault open")
    }

    // MARK: The thumbnail

    func testTheThumbnailDrawsThePictureAndAMissingFileKeepsTheSymbol() async throws {
        let vault = try testBed.makeVault(files: [:])
        let picture = vault.appendingPathComponent("Red.png")
        try writePicture(to: picture, red: 0.9)
        let hostingView = NSHostingView(rootView: HStack(spacing: 20) {
            VaultPictureThumbnail(location: picture, size: CGSize(width: 40, height: 40))
            VaultPictureThumbnail(location: vault.appendingPathComponent("Missing.png"), size: CGSize(width: 40, height: 40))
        }
        .padding(10)
        .background(Color.white)
        .environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hostingView
        window.showInvisibly()
        self.window = window

        try await waitUntil("the picture is drawn", timeoutSeconds: 10) {
            (try? self.color(atX: 30, y: 30, in: hostingView)).map { color in color.red > 0.8 && color.green < 0.6 } ?? false
        }
        let missing = try color(atX: 90, y: 30, in: hostingView)
        XCTAssertFalse(missing.red > 0.8 && missing.green < 0.6, "No picture where the file is missing")
    }

    // MARK: Helpers

    /// A vault with `Media/Photo.png`, a note `Photography.md` and `Editing.md` holding `editing`, open and indexed.
    private func openedVaultWithPicture(editing: String) async throws -> (WorkspaceModel, URL) {
        let vault = try testBed.makeVault(files: ["Editing.md": editing, "Photography.md": "About pictures."])
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Media"), withIntermediateDirectories: true)
        try writePicture(to: vault.appendingPathComponent("Media/Photo.png"), red: 0.9)
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        try await testBed.open("Editing.md", in: workspace)
        return (workspace, vault)
    }

    private func color(atX x: Int, y: Int, in view: NSView) throws -> (red: CGFloat, green: CGFloat) {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        let color = try XCTUnwrap(bitmap.colorAt(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale))?.usingColorSpace(.deviceRGB))
        return (color.redComponent, color.greenComponent)
    }

    private func writePicture(to location: URL, red: CGFloat) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0.2, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
#endif
