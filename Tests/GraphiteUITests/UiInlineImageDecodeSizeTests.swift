/**
 * File: UiInlineImageDecodeSizeTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Photos shown side by side at a width are decoded for that width, never as the full camera
 *              image: a Live Preview line of ten 250-point photos, the same photos in a table cell drawn by the
 *              reading view's renderer, and a picture without a width, which keeps the inline limit (issue #102); a
 *              picture inside text drawn and decoded zoomed with the note (HUNT-388); an icon that is an SVG file, as wide as the file says.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
@testable import Textual
import GraphiteTestSupport

/// The reported "Butter-basted steak.md" shows ten camera photos at `|250` on one line. Each picture is to be
/// decoded off the main actor, through `ReadingImageCache`, at 250 points times the screen's scale: decoded
/// at the inline limit, ten 4:3 photos held about 97 MB; at 250 points on a Retina screen, about 5 MB.
@MainActor
final class UiInlineImageDecodeSizeTests: XCTestCase {
    private var vault: URL!
    private var window: NSWindow?

    /// A camera photo's size, larger than every limit a picture is decoded within.
    private static let photoPixelWidth = 3000
    private static let photoPixelHeight = 2250

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "InlineImageDecodeSize", for: self).root
    }

    override func tearDown() async throws {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
    }

    /// Ten JPEG photos of one color, named as the real ones are, with names no other test uses.
    private func writePhotos(prefix: String, count: Int = 10) throws -> [URL] {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: Self.photoPixelWidth, height: Self.photoPixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.8, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: Self.photoPixelWidth, height: Self.photoPixelHeight))
        let photo = try XCTUnwrap(context.makeImage())
        return try (1...count).map { number in
            let location = vault.appendingPathComponent("\(prefix)_\(6651 + number).JPG")
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, photo, [kCGImageDestinationLossyCompressionQuality: 0.5] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            return location
        }
    }

    /// At Graphite's default text size, where a `|250` picture is 250 points wide, or at `textSize`.
    private func environment(textSize: Double = Double(NoteFontSize.defaultSize)) -> LivePreviewEnvironment {
        LivePreviewEnvironment(root: vault, textSize: textSize, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                               resolve: { target, _ in try? VaultPath(target) }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
    }

    /// Shows `view` in a window no one sees, 1,800 points wide so the ten photos fit, and returns its pixels a point.
    private func show(_ view: some View) -> CGFloat {
        let hostingView = NSHostingView(rootView: view.frame(width: 1800))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1800, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hostingView
        window.showInvisibly()
        hostingView.layoutSubtreeIfNeeded()
        self.window = window
        return window.backingScaleFactor
    }

    /// 250 points at `scale` pixels a point, as `EmbeddedImageDisplayWidth` rounds it.
    private func pixelWidth(ofPoints points: CGFloat, scale: CGFloat) -> Int {
        Int((points * max(scale, 1)).rounded(.up))
    }

    // MARK: Live Preview

    func testALivePreviewLineOfTenPhotosAtTwoHundredFiftyPointsDecodesEachForThatWidth() async throws {
        let photos = try writePhotos(prefix: "IMG")
        let line = photos.map { photo in "![[\(photo.lastPathComponent)|250]]" }.joined(separator: " ")
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: line as NSString).first)
        let scale = show(LivePreviewWidgetView(block: block, environment: environment(), revealSource: {}, reportHeight: { _ in }))
        let expectedWidth = pixelWidth(ofPoints: 250, scale: scale)

        try await waitUntil("all ten photos are decoded") {
            photos.allSatisfy { photo in ReadingImageCache.shared.lastThumbnail(for: photo, kind: .block, displayPixelWidth: expectedWidth) != nil }
        }
        var decodedBytes = 0
        for photo in photos {
            let thumbnail = try XCTUnwrap(ReadingImageCache.shared.lastThumbnail(for: photo, kind: .block, displayPixelWidth: expectedWidth))
            XCTAssertEqual(thumbnail.image.width, expectedWidth, "\(photo.lastPathComponent) is decoded for 250 points at \(scale)x.")
            XCTAssertEqual(thumbnail.image.height, expectedWidth * 3 / 4, accuracy: 1)
            XCTAssertNil(ReadingImageCache.shared.lastThumbnail(for: photo, kind: .block), "\(photo.lastPathComponent) is never decoded whole.")
            decodedBytes += thumbnail.image.bytesPerRow * thumbnail.image.height
        }
        // At most 750 by 563 pixels of four bytes each, at three pixels a point.
        XCTAssertLessThanOrEqual(decodedBytes, 10 * 750 * 563 * 4 + 10 * 4096, "The row holds \(decodedBytes) decoded bytes.")
    }

    // MARK: The reading view's renderer

    /// A table cell's pictures are drawn inside text by the reading view's renderer, the one the reading view
    /// draws a paragraph of side-by-side photos with: given a width, each is decoded for it.
    func testPhotosWithAWidthInATableCellAreDecodedForThatWidthAndOneWithoutKeepsTheInlineLimit() async throws {
        let photos = try writePhotos(prefix: "Cell", count: 3)
        let cell = photos.dropLast().map { photo in "![[\(photo.lastPathComponent)\\|250]]" }.joined(separator: " ")
        let table = "| Photos | Without a width |\n| --- | --- |\n| \(cell) | ![[\(photos[2].lastPathComponent)]] |\n"
        let scale = show(RenderedMarkdownBlock(markdown: table, environment: environment()))
        let expectedWidth = pixelWidth(ofPoints: 250, scale: scale)

        try await waitUntil("the table's three photos are decoded") {
            photos.dropLast().allSatisfy { photo in ReadingImageCache.shared.lastThumbnail(for: photo, kind: .inline, displayPixelWidth: expectedWidth) != nil }
                && ReadingImageCache.shared.lastThumbnail(for: photos[2], kind: .inline) != nil
        }
        for photo in photos.dropLast() {
            let thumbnail = try XCTUnwrap(ReadingImageCache.shared.lastThumbnail(for: photo, kind: .inline, displayPixelWidth: expectedWidth))
            XCTAssertEqual(thumbnail.image.width, expectedWidth, "\(photo.lastPathComponent) is decoded for 250 points at \(scale)x.")
            XCTAssertNil(ReadingImageCache.shared.lastThumbnail(for: photo, kind: .inline), "\(photo.lastPathComponent) is not decoded at the inline limit.")
        }
        // A picture without a width is laid out at its pixel size, so it keeps the longest side an inline picture may have.
        let unsized = try XCTUnwrap(ReadingImageCache.shared.lastThumbnail(for: photos[2], kind: .inline))
        XCTAssertEqual(unsized.image.width, ReadingThumbnailKind.inline.maximumDimension)
    }

    func testTheLoaderDecodesForTheEmbedsWidthAtTheScreensScale() throws {
        let location = vault.appendingPathComponent("Photo.JPG")
        let sized = PreviewImageFragment.url(for: location, displaySize: EmbedDisplaySize(width: 250, height: nil), version: 0)
        XCTAssertEqual(VaultImageLoader(root: vault, displayScale: 3, iconPictures: nil).displayPixelWidth(for: sized), 750)
        XCTAssertEqual(VaultImageLoader(root: vault, displayScale: 2, iconPictures: nil).displayPixelWidth(for: sized), 500)
        // A view not on a screen yet reports no scale: one pixel a point, decoded again once it is.
        XCTAssertEqual(VaultImageLoader(root: vault, displayScale: 0, iconPictures: nil).displayPixelWidth(for: sized), 250)
        let unsized = PreviewImageFragment.url(for: location, displaySize: nil, version: 0)
        XCTAssertNil(VaultImageLoader(root: vault, displayScale: 3, iconPictures: nil).displayPixelWidth(for: unsized))
    }
    /// HUNT-388, drawn: a table's picture inside text at `|100`, drawn by Live Preview's renderer at the default size and at
    /// 24 points, is drawn half as wide again zoomed, as the text is. Its width is read, the widest row of its color: the test
    /// window cuts the view at its first measured height.
    func testATablesPictureInsideTextIsDrawnLargerWhenTheNoteIsZoomed() async throws {
        let photo = try XCTUnwrap(writePhotos(prefix: "Zoomed", count: 1).first)
        let table = "| Photo |\n| --- |\n| a ![[\(photo.lastPathComponent)\\|100]] b |\n"
        func drawnPhotoWidth(textSize: Double) async throws -> Int {
            _ = show(RenderedMarkdownBlock(markdown: table, environment: environment(textSize: textSize)))
            let hostingView = try XCTUnwrap(window?.contentView)
            var width = 0, previousWidth = -1
            // Decoding the photo can wait for a core while other builds run.
            try await waitUntil("the photo is drawn at \(textSize) points, as wide twice in a row", timeoutSeconds: 60) {
                hostingView.layoutSubtreeIfNeeded()
                guard let representation = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else { return false }
                hostingView.cacheDisplay(in: hostingView.bounds, to: representation)
                previousWidth = width
                width = Self.widestPhotoColoredRow(in: representation)
                return width > 0 && width == previousWidth
            }
            window?.orderOut(nil)
            return width
        }
        let atDefault = try await drawnPhotoWidth(textSize: Double(NoteFontSize.defaultSize))
        let zoomed = try await drawnPhotoWidth(textSize: Double(NoteFontSize.defaultSize) * 1.5)
        XCTAssertEqual(Double(zoomed) / Double(atDefault), 1.5, accuracy: 0.05,
                       "The picture's width at 24 points over its width at 16: \(zoomed) / \(atDefault).")
    }

    /// The longest run of the photos' color (0.8, 0.3, 0.2) in a row of pixels, within a margin for scaling and JPEG.
    private static func widestPhotoColoredRow(in representation: NSBitmapImageRep) -> Int {
        var widest = 0
        for y in 0..<representation.pixelsHigh {
            var run = 0
            for x in 0..<representation.pixelsWide {
                guard let color = representation.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      abs(color.redComponent - 0.8) < 0.12, abs(color.greenComponent - 0.3) < 0.12, abs(color.blueComponent - 0.2) < 0.12 else {
                    run = 0
                    continue
                }
                run += 1
                widest = max(widest, run)
            }
        }
        return widest
    }

    /// HUNT-388: a picture inside text grows with the note's zoom, as its text does, with or without a width, and is
    /// decoded for the zoomed width.
    func testAPictureInsideTextIsDrawnAndDecodedZoomedWithTheNote() throws {
        let image = try XCTUnwrap(CGContext(data: nil, width: 120, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let sized = VaultImageAttachment(image: image, description: "badge", displaySize: EmbedDisplaySize(width: 24, height: nil), path: nil)
        let unsized = VaultImageAttachment(image: image, description: "chart", displaySize: nil, path: nil)
        let atDefault = TextEnvironmentValues(), zoomed = TextEnvironmentValues(attachmentScale: 1.5)
        XCTAssertEqual(sized.sizeThatFits(.unspecified, in: atDefault), CGSize(width: 24, height: 12))
        XCTAssertEqual(sized.sizeThatFits(.unspecified, in: zoomed), CGSize(width: 36, height: 18), "At 24 points a |24 picture is 36 wide.")
        XCTAssertEqual(unsized.sizeThatFits(.unspecified, in: zoomed), CGSize(width: 180, height: 90), "One without a width grows from its pixel size.")
        XCTAssertEqual(unsized.sizeThatFits(ProposedViewSize(width: 100, height: nil), in: zoomed).width, 100, "A narrower cell still fits it.")
        XCTAssertEqual(sized.sizeThatFits(.unspecified, in: TextEnvironmentValues(attachmentScale: 0)), CGSize(width: 24, height: 12),
                       "A scale that is not positive is no zoom.")

        let location = vault.appendingPathComponent("Photo.JPG")
        let sizedLocation = PreviewImageFragment.url(for: location, displaySize: EmbedDisplaySize(width: 250, height: nil), version: 0)
        XCTAssertEqual(VaultImageLoader(root: vault, displayScale: 2, zoomScale: 1.5, iconPictures: nil).displayPixelWidth(for: sizedLocation), 750)
    }

    /// Writes a grey picture of this shape and returns where it is.
    private func writePicture(named name: String, width: Int, height: Int) throws -> URL {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let location = vault.appendingPathComponent(name)
        try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())).write(to: location)
        return location
    }

    /// A tall screenshot has a longer side so that its width can be read; a panorama is as wide as the column whatever its
    /// pixels, and one decoded with a longer side took ten times the memory and widened its table's column.
    func testAPanoramaIsDecodedNoWiderThanAnyOtherPicture() async throws {
        let panorama = try writePicture(named: "Panorama.png", width: 6000, height: 600)
        let screenshot = try writePicture(named: "Page.png", width: 600, height: 6000)
        for kind in [ReadingThumbnailKind.block, .inline] {
            let wide = try await ReadingImageCache.shared.thumbnail(for: panorama, kind: kind)
            XCTAssertEqual(wide.image.width, kind.maximumDimension, "\(kind)")
            let tall = try await ReadingImageCache.shared.thumbnail(for: screenshot, kind: kind)
            XCTAssertGreaterThan(tall.image.width, 500, "\(kind)")
        }
    }

    /// The phone's grid shows the middle of a long picture in a small square: it is not decoded at the size of a page.
    func testATileOfTheGridHoldsALongPictureInFewPixels() async throws {
        let screenshot = try writePicture(named: "Chat.png", width: 900, height: 9000)
        // A tile of 116 points at three pixels a point (`PictureGridTile.displayPixelWidth`).
        let tile = try await ReadingImageCache.shared.thumbnail(for: screenshot, kind: .tile, displayPixelWidth: 696)
        XCTAssertGreaterThanOrEqual(tile.image.width, 348, "Sharp across its square.")
        XCTAssertLessThanOrEqual(tile.image.width * tile.image.height, 1200 * 1210)
    }

    /// HUNT-1230: a photo dragged out of a line of four leaves three in smaller tiles; they went gray and faded in again.
    /// The file is gone here, so only the picture decoded for the tiles before can be drawn.
    func testAPictureDecodedForTilesOfAnotherSizeShowsAtOnce() async throws {
        let photo = try XCTUnwrap(writePhotos(prefix: "Tile", count: 1).first)
        _ = try await ReadingImageCache.shared.thumbnail(for: photo, kind: .tile, displayPixelWidth: 100)
        try FileManager.default.removeItem(at: photo)
        let picture = PictureGridPicture(path: try VaultPath(photo.lastPathComponent), location: photo, version: 0)
        _ = show(PictureGridView(pictures: [.resolved(picture)]).frame(width: 300))
        let hostingView = try XCTUnwrap(window?.contentView)
        try await waitUntil("the photo is drawn across its tile") {
            hostingView.layoutSubtreeIfNeeded()
            guard let representation = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else { return false }
            hostingView.cacheDisplay(in: hostingView.bounds, to: representation)
            return Self.widestPhotoColoredRow(in: representation) >= 290
        }
    }

    /// Typing between two photos of a grid makes two grids of it: their tiles were gray until the index had answered again.
    func testTheTilesOfAGridMadeAnewStartWithThePhotosFoundBefore() async throws {
        let photo = try XCTUnwrap(writePhotos(prefix: "Again", count: 1).first)
        let picture = PictureGridPicture(path: try VaultPath(photo.lastPathComponent), location: photo, version: 0)
        let embed = EmbedReference(target: photo.lastPathComponent, isWiki: true, displaySize: nil, range: NSRange(location: 0, length: 0))
        let key = "\(vault.path)-Again"
        _ = show(PictureGridView(pictures: [.embed(embed, key: key, indexVersion: 1) { picture }]).frame(width: 300))
        try await waitUntil("the photo is read") { ReadingImageCache.shared.latestThumbnail(for: photo, kind: .tile) != nil }
        // The grid made anew is drawn at once, while its own lookup has no answer yet.
        let (answers, answer) = AsyncStream<Void>.makeStream()
        defer { answer.finish() }
        let anew = NSHostingView(rootView: PictureGridView(pictures: [.embed(embed, key: key, indexVersion: 1) {
            for await _ in answers {}
            return picture
        }]).frame(width: 300))
        anew.frame = NSRect(x: 0, y: 0, width: 300, height: 310)
        anew.layoutSubtreeIfNeeded()
        let representation = try XCTUnwrap(anew.bitmapImageRepForCachingDisplay(in: anew.bounds))
        anew.cacheDisplay(in: anew.bounds, to: representation)
        XCTAssertGreaterThanOrEqual(Self.widestPhotoColoredRow(in: representation), 290)
    }

    /// A note opened right with its vault asks for its photos before they are in the index; their tiles stayed empty until it was
    /// opened again. A photo already found is not looked up again for each change of the index.
    func testAPhotoOfTheGridNotFoundYetIsLookedUpAgainAsTheIndexChanges() async throws {
        let photo = try XCTUnwrap(writePhotos(prefix: "Late", count: 1).first)
        let picture = PictureGridPicture(path: try VaultPath(photo.lastPathComponent), location: photo, version: 0)
        let embed = EmbedReference(target: photo.lastPathComponent, isWiki: true, displaySize: nil, range: NSRange(location: 0, length: 0))
        var isInIndex = false, lookupCount = 0
        func source(indexVersion: Int) -> PictureGridTileSource {
            .embed(embed, key: "Late", indexVersion: indexVersion) {
                lookupCount += 1
                return isInIndex ? picture : nil
            }
        }
        let hostingView = NSHostingView(rootView: PictureGridView(pictures: [source(indexVersion: 1)]))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hostingView
        window.showInvisibly()
        self.window = window
        // Once as it appears, and once more as missing.
        try await waitUntil("the photo is missed") { lookupCount == 2 }
        isInIndex = true
        hostingView.rootView = PictureGridView(pictures: [source(indexVersion: 2)])
        try await waitUntil("the photo is read") { ReadingImageCache.shared.latestThumbnail(for: photo, kind: .tile) != nil }
        XCTAssertNotEqual(source(indexVersion: 1).lookupIdentity(isMissing: true), source(indexVersion: 2).lookupIdentity(isMissing: true))
        XCTAssertEqual(source(indexVersion: 1).lookupIdentity(isMissing: false), source(indexVersion: 2).lookupIdentity(isMissing: false),
                       "A photo that is there is not looked up again for each change of the index.")
    }

    /// `Press the ![[gear.svg]] button`: an icon of 24 points was drawn at the inline limit's 1,800 pixels and so filled the
    /// note's column. One without a width of its own still does, as in a browser.
    func testAnSVGInsideTextIsAsWideAsItsFileSays() async throws {
        let loader = VaultImageLoader(root: vault, displayScale: 2, iconPictures: nil)
        let environment = ColorEnvironmentValues(colorScheme: .light, colorSchemeContrast: .standard)
        func attachment(attributes: String, named name: String, displaySize: EmbedDisplaySize? = nil) async throws -> (first: AnyAttachment, again: AnyAttachment?) {
            let location = vault.appendingPathComponent(name)
            try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" \(attributes)><circle cx=\"12\" cy=\"12\" r=\"9\"/></svg>".utf8).write(to: location)
            let address = PreviewImageFragment.url(for: location, displaySize: displaySize, version: 0)
            let first = try await loader.attachment(for: address, text: name, environment: environment)
            return (first, loader.readyAttachment(for: address, text: name, environment: environment))
        }
        let icon = try await attachment(attributes: #"width="24" height="24" viewBox="0 0 24 24""#, named: "gear.svg")
        XCTAssertEqual(icon.first.sizeThatFits(.unspecified, in: TextEnvironmentValues()), CGSize(width: 24, height: 24))
        XCTAssertEqual(icon.again?.sizeThatFits(.unspecified, in: TextEnvironmentValues()), CGSize(width: 24, height: 24), "Shown again from the cache.")
        XCTAssertEqual(icon.first.sizeThatFits(.unspecified, in: TextEnvironmentValues(attachmentScale: 1.5)), CGSize(width: 36, height: 36))
        let drawnIcon = try XCTUnwrap(ReadingImageCache.shared.lastThumbnail(for: vault.appendingPathComponent("gear.svg"), kind: .inline))
        XCTAssertEqual(drawnIcon.image.width, 96, "Four pixels a point, not the 1,800 of the inline limit.")

        let sized = try await attachment(attributes: #"width="24" height="24""#, named: "sized.svg", displaySize: EmbedDisplaySize(width: 60, height: nil))
        XCTAssertEqual(sized.first.sizeThatFits(.unspecified, in: TextEnvironmentValues()).width, 60, "The note's width comes first.")
        let withoutWidth = try await attachment(attributes: #"viewBox="0 0 24 24""#, named: "without width.svg")
        XCTAssertEqual(withoutWidth.first.sizeThatFits(ProposedViewSize(width: 600, height: nil), in: TextEnvironmentValues()).width, 600)
    }
}
#endif
