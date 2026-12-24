/**
 * File: PDFSessionStickersTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A sticker placed on a PDF page as a picture like any other, and a page's picture made a sticker as the
 *              page shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
import ImageIO
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFSessionStickersTests: XCTestCase {
    private var openedHarness: MacPDFPageToolHarness?
    private var vault: TemporaryVault!

    override func setUp() async throws {
        try await super.setUp()
        openedHarness = try await MacPDFPageToolHarness.open(for: self, prefix: "PDFSessionStickers")
        vault = try TemporaryVault.make(prefix: "PDFSessionStickersVault", for: self)
    }

    /// The harness with a picture 100 points wide and 50 high, selected.
    private func fixtureWithPicture(_ imageData: Data? = nil) async throws -> (fixture: MacPDFPageToolHarness, selection: PDFPictureSelection) {
        let fixture = try XCTUnwrap(openedHarness)
        fixture.session.undoManager.beginUndoGrouping()
        let imageData = try imageData ?? MacPDFPictureDropTests.pngData()
        try await fixture.session.addPicture(imageData: imageData, placement: (0, CGPoint(x: 200, y: 300)), preferredWidth: 100)
        fixture.session.undoManager.endUndoGrouping()
        return (fixture, try XCTUnwrap(fixture.session.selectedPicture))
    }

    private func measure(_ draft: StickerDraft) throws -> PictureNaturalSize.Measure {
        try XCTUnwrap(PictureNaturalSize.measure(ofImageData: try draft.makePNG()))
    }

    /// Which way round a picture is.
    private enum Side: Equatable { case left, right, top, bottom }

    private static let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1), red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

    private static func context(width: Int, height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    /// A picture twice as wide as high, red on its left half and blue on the right.
    private func redAndBluePicture() throws -> Data {
        let context = try Self.context(width: 200, height: 100)
        context.setFillColor(Self.red)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        context.setFillColor(Self.blue)
        context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
        return try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage()))
    }

    /// The side of the sticker the red half is on; nil when the halves are not red and blue.
    private func redSide(of draft: StickerDraft?) throws -> Side? {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(try XCTUnwrap(draft).makePNG() as CFData, nil))
        let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let (width, height) = (picture.width, picture.height)
        let context = try Self.context(width: width, height: height)
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        /// Rows count from the top.
        func isRed(_ column: Int, _ row: Int) -> Bool? {
            let pixel = pixels + (row * width + column) * 4
            return pixel[0] > 200 && pixel[2] < 50 ? true : pixel[2] > 200 && pixel[0] < 50 ? false : nil
        }
        let corners = [isRed(width / 8, height / 8), isRed(width * 7 / 8, height / 8), isRed(width / 8, height * 7 / 8), isRed(width * 7 / 8, height * 7 / 8)]
        return switch corners {
        case [true, false, true, false]: .left
        case [false, true, false, true]: .right
        case [true, true, false, false]: .top
        case [false, false, true, true]: .bottom
        default: nil
        }
    }

    func testAStickerIsPlacedAtItsOwnSizeAsOneStepAndSelected() async throws {
        let fixture = try XCTUnwrap(openedHarness)
        fixture.session.undoManager.groupsByEvent = true
        fixture.session.visiblePageCenter = { [weak view = fixture.view] in view?.visiblePageCenter() }
        let pngData = try StickerPNG.data(ofPicture: try MacPDFPictureDropTests.pngData(), quarterTurnsClockwise: 0, widthInPoints: 80)
        let location = try vault.writeFile("Stickers/Star.png", data: pngData)
        await fixture.session.placePicture(fromFileAt: location)
        XCTAssertNil(fixture.session.errorMessage)
        let placed = try XCTUnwrap(fixture.session.pictures(on: fixture.page).first)
        XCTAssertEqual(placed.bounds.width, 80, accuracy: 0.5)
        XCTAssertEqual(placed.bounds.height, 40, accuracy: 0.5)
        XCTAssertEqual(fixture.session.selectedPicture?.pictureName, placed.name)
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Add Image")
        fixture.session.undoManager.undo()
        XCTAssertTrue(fixture.session.pictures(on: fixture.page).isEmpty)
    }

    func testAFileThatIsNoPictureSaysWhyAndPlacesNothing() async throws {
        let fixture = try XCTUnwrap(openedHarness)
        await fixture.session.placePicture(fromFileAt: try vault.writeFile("Stickers/Broken.png", text: "text"))
        XCTAssertNotNil(fixture.session.errorMessage)
        XCTAssertTrue(fixture.session.pictures(on: fixture.page).isEmpty)
    }

    func testAPDFThatForbidsChangesTakesNoStickerAndSaysSo() async throws {
        let location = vault.location(of: "Restricted.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 300, height: 400)
        let permissions: CGPDFAccessPermissions = [.allowsLowQualityPrinting, .allowsHighQualityPrinting, .allowsContentCopying]
        let protection: [CFString: Any] = [kCGPDFContextOwnerPassword: "owner", kCGPDFContextUserPassword: "",
                                           kCGPDFContextAccessPermissions: permissions.rawValue]
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, protection as CFDictionary))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let session = try await PDFSession.open(location)
        XCTAssertTrue(session.isProtected)
        await session.placePicture(fromFileAt: try vault.writeFile("Stickers/Star.png", data: try redAndBluePicture()))
        XCTAssertFalse(try XCTUnwrap(session.errorMessage).isEmpty)
        XCTAssertTrue(session.pictures(on: try XCTUnwrap(session.document.page(at: 0))).isEmpty)
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    func testRotateRightTurnsTheStickerTheSameWay() async throws {
        let (fixture, selection) = try await fixtureWithPicture(try redAndBluePicture())
        XCTAssertEqual(try redSide(of: fixture.session.stickerDraft(of: selection)), .left)
        for expectedSide in [Side.top, .right, .bottom, .left] {
            try fixture.step { try fixture.session.rotatePictureRight(selection) }
            XCTAssertEqual(try redSide(of: fixture.session.stickerDraft(of: selection)), expectedSide)
        }
    }

    func testAPictureOfAPageTurnedLaterIsTurnedWithItAndOnePlacedOnATurnedPageIsUpright() async throws {
        let (fixture, selection) = try await fixtureWithPicture(try redAndBluePicture())
        for (pageRotation, expectedSide) in [(90, Side.top), (180, .right), (270, .bottom)] {
            fixture.page.rotation = pageRotation
            XCTAssertEqual(try redSide(of: fixture.session.stickerDraft(of: selection)), expectedSide, "The page turned by \(pageRotation)")
            let (_, placedNow) = try await fixtureWithPicture(try redAndBluePicture())
            XCTAssertNotEqual(placedNow.pictureName, selection.pictureName)
            XCTAssertEqual(try redSide(of: fixture.session.stickerDraft(of: placedNow)), .left, "Placed on a page turned by \(pageRotation)")
        }
    }

    func testAPagesPictureIsAStickerOfTheSizeItIsShownAt() async throws {
        let (fixture, selection) = try await fixtureWithPicture()
        let upright = try measure(try XCTUnwrap(fixture.session.stickerDraft(of: selection)))
        XCTAssertEqual(upright.shownPixelSize, CGSize(width: 200, height: 100))
        XCTAssertEqual(upright.widthInPoints, 100, accuracy: 0.2)

        try fixture.step { try fixture.session.rotatePictureRight(selection) }
        let turned = try measure(try XCTUnwrap(fixture.session.stickerDraft(of: selection)))
        XCTAssertEqual(turned.shownPixelSize, CGSize(width: 100, height: 200), "The sticker is turned as the page shows the picture.")
        XCTAssertEqual(turned.widthInPoints, 50, accuracy: 0.2)

        try fixture.step { try fixture.session.removePicture(selection) }
        XCTAssertNil(fixture.session.stickerDraft(of: selection), "The picture is gone.")
    }

    func testAPictureOnATurnedPageIsAStickerAsItIsRead() async throws {
        let fixture = try XCTUnwrap(openedHarness)
        fixture.page.rotation = 90
        let (_, selection) = try await fixtureWithPicture()
        let sticker = try measure(try XCTUnwrap(fixture.session.stickerDraft(of: selection)))
        XCTAssertEqual(sticker.shownPixelSize, CGSize(width: 200, height: 100), "Placed upright on the turned page, it is upright as a sticker.")
        XCTAssertEqual(sticker.widthInPoints, 100, accuracy: 0.2)
    }

    func testTheRightClickMenuOffersSaveAsStickerOnlyWithAVaultsStickers() async throws {
        let (fixture, _) = try await fixtureWithPicture()
        fixture.choose(.pictures)
        func titles() throws -> [String] {
            let menu = try XCTUnwrap(fixture.tools?.menu(for: try fixture.event(.rightMouseDown, at: CGPoint(x: 210, y: 290))))
            return menu.items.filter { item in !item.isSeparatorItem }.map(\.title)
        }
        XCTAssertFalse(try titles().contains("Save as Sticker…"))
        let preferences = StickerPreferences(defaults: try IsolatedDeviceState.make(prefix: "PDFSessionStickers", for: self).preferences)
        fixture.interaction.stickers = StickerCollection(store: VaultStore(root: vault.root), preferences: preferences, showProblem: { _ in }) { _ in }
        XCTAssertEqual(Array(try titles().suffix(2)), ["Save as Sticker…", "Delete Image"])
    }
}
#endif
