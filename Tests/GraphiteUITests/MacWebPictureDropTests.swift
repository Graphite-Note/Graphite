/**
 * File: MacWebPictureDropTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The picture a drag from a web page carries on the Mac: the file its browser promises, or else the picture data
 *              beside it, and nothing for a link or a file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import UniformTypeIdentifiers
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class MacWebPictureDropTests: XCTestCase {
    private let bed = WorkspaceModelTestBed()
    private let naming = PromisedPictureName()

    override func tearDown() async throws {
        bed.tearDown()
        try await super.tearDown()
    }

    /// Writes a picture as a browser does: a promised file, its address and its data on one item.
    private final class PictureOfPage: NSFilePromiseProvider {
        var pictureData = Data()

        override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] { super.writableTypes(for: pasteboard) + [.URL, .tiff] }

        override func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
            type == .URL || type == .tiff ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
        }

        override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
            switch type {
            case .URL: "https://example.com/pictures/Lighthouse.png"
            case .tiff: pictureData
            default: super.pasteboardPropertyList(forType: type)
            }
        }
    }

    private static func tiffPicture() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(bitmap.tiffRepresentation)
    }

    private func pasteboardOfPage() throws -> NSPasteboard {
        let picture = PictureOfPage(fileType: UTType.png.identifier, delegate: naming)
        picture.pictureData = try Self.tiffPicture()
        return PromiseKeeper.pasteboard(promising: [picture], for: self)
    }

    func testThePromisedFileIsAskedForDuringTheDropAndTaken() async throws {
        let keeper = try PromiseKeeper(fileContents: Data("png".utf8), for: self)
        let pasteboard = try pasteboardOfPage()
        let reading = try XCTUnwrap(keeper.perform { MacDroppedFiles.startReadingWebPicture(from: pasteboard) })
        let files = await reading.value
        defer { DroppedFileBatch(files: files).discard() }
        XCTAssertEqual(files.map(\.location.lastPathComponent), ["Sunset 1.png"])
        XCTAssertEqual(keeper.askedDuringDrop, [true])
    }

    func testThePictureDataIsTakenWhenThePromiseBringsNoFile() async throws {
        let keeper = try PromiseKeeper(fileContents: nil, for: self)
        let pasteboard = try pasteboardOfPage()
        let reading = try XCTUnwrap(keeper.perform { MacDroppedFiles.startReadingWebPicture(from: pasteboard) })
        let files = await reading.value
        defer { DroppedFileBatch(files: files).discard() }
        let file = try XCTUnwrap(files.first)
        XCTAssertEqual(file.location.pathExtension, "png", "A TIFF is saved in a format Obsidian shows.")
        XCTAssertNotNil(NSImage(contentsOf: file.location))
    }

    func testALinkAndAFileAreNoPictureOfAPage() throws {
        let link = NSPasteboardItem()
        link.setString("https://example.com", forType: .URL)
        let file = try TemporaryVault.make(prefix: "OutsidePicture", files: ["Beach.png": "beach"], for: self).root.appendingPathComponent("Beach.png")
        for writer in [link, file as NSURL] as [any NSPasteboardWriting] {
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            pasteboard.clearContents()
            XCTAssertTrue(pasteboard.writeObjects([writer]))
            XCTAssertNil(MacDroppedFiles.startReadingWebPicture(from: pasteboard))
        }
    }

    /// The reading view added nothing and said nothing, as the item provider SwiftUI makes for the picture loads nothing.
    func testAPictureOfAPageDroppedOnTheReadingViewIsEmbeddedAtTheNotesEnd() async throws {
        let vault = try bed.makeVault(files: ["Trip.md": "First line\n"])
        let workspace = try bed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let tab = try await bed.open("Trip.md", in: workspace)
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        let unloadable = NSItemProvider()
        unloadable.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
            completion(nil, CocoaError(.fileReadUnknown))
            return nil
        }
        let keeper = try PromiseKeeper(fileContents: nil, for: self)
        let pasteboard = try pasteboardOfPage()
        let webPicture = try XCTUnwrap(keeper.perform { MacDroppedFiles.startReadingWebPicture(from: pasteboard) })

        XCTAssertTrue(workspace.receiveDrop([unloadable], intoNote: session, webPicture: webPicture))
        try await waitUntil("the picture is in the note", timeoutSeconds: 10) { session.text.contains("![[Pasted image ") }
        XCTAssertTrue(session.text.hasPrefix("First line\n![[Pasted image "), session.text)
    }
}
#endif
