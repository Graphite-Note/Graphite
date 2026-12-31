/**
 * File: PictureViewerPullHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Pulling a picture down to close the viewer over a note of a hundred small pictures: right after a swipe,
 *              far from the picture the note showed, and let go too early.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit
import XCTest
import GraphiteCore
@testable import GraphiteUI

/// A note of small pictures and nothing between them, with the viewer open over it, driven by made finger touches.
@MainActor
final class PictureViewerPullHostedTests: XCTestCase {
    private static let pictureCount = 100
    private var window: UIWindow?

    override func setUp() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// HUNT-2111: the finger landed while the page was still settling, which the pager took for a new swipe, so the pull
    /// down was ignored.
    func testAPullDownRightAfterASwipeClosesOnThePictureSwipedTo() async throws {
        let stage = try await openViewer(at: 3)
        await swipeToNextPicture(on: stage)
        XCTAssertTrue(stage.pager.isDecelerating, "The page is still settling when the finger lands again")
        await stage.touches.begin(at: [stage.middle], thenSlideBy: CGVector(dx: 6, dy: 320))
        XCTAssertEqual(stage.gallery.currentIndex, 4, "The page swiped to is the one pulled")
        XCTAssertTrue(stage.pager.isHidden, "The picture follows the finger")
        stage.touches.end()
        try await waitUntil("the viewer closes", timeoutSeconds: 5) { stage.closing.isClosed }
        XCTAssertEqual(stage.gallery.currentIndex, 4)
    }

    /// A finger that catches a settling page and goes on sideways still turns pages.
    func testSwipesInQuickSuccessionKeepTurningPages() async throws {
        let stage = try await openViewer(at: 3)
        for _ in 0..<3 {
            await swipeToNextPicture(on: stage)
            try await expectThroughout(seconds: 0.15, "the page is on its way")
        }
        try await waitUntil("the pages come to rest", timeoutSeconds: 5) { !stage.pager.isDecelerating && !stage.pager.isDragging }
        XCTAssertGreaterThanOrEqual(stage.gallery.currentIndex, 5)
        XCTAssertFalse(stage.pager.isHidden)
        XCTAssertFalse(stage.closing.isClosed)
    }

    /// The note scrolls a screen at a time to a picture far from the one it showed, which must not be seen.
    func testTheNoteShowsThroughOnlyOnceItStandsAtThePulledPicture() async throws {
        let stage = try await openViewer(at: 0)
        // The finger rests on the screen already, so the pull begins while the note has its first steps to go.
        stage.touches.begin(at: [stage.middle])
        await stage.touches.hold(seconds: 0.05)
        stage.viewer.turnPage(by: 80)
        var opacityAtThePicture: CGFloat = 1
        for step in 1...60 {
            stage.touches.moveTo([CGPoint(x: stage.middle.x, y: stage.middle.y + min(CGFloat(step) * 12, 300))])
            try await expectThroughout(seconds: 0.016, "one frame passes")
            if stage.anchor(at: 80) == nil {
                XCTAssertEqual(stage.backdrop.alpha, 1, "The note is still on its way at step \(step)")
            } else {
                opacityAtThePicture = stage.backdrop.alpha
            }
        }
        XCTAssertLessThan(opacityAtThePicture, 0.5, "Once there, the note shows")
        stage.touches.end()
        try await waitUntil("the viewer closes", timeoutSeconds: 5) { stage.closing.isClosed }
    }

    /// The picture is seen once while it is pulled: its place in the note is empty until it is back.
    func testThePulledPictureLeavesItsPlaceInTheNoteEmptyUntilItIsBack() async throws {
        let stage = try await openViewer(at: 5)
        XCTAssertTrue(try stage.isDrawnInNote(at: 5))
        await stage.touches.begin(at: [stage.middle], thenSlideBy: CGVector(dx: 0, dy: 60))
        try await waitUntil("the picture leaves its place", timeoutSeconds: 5) { try !stage.isDrawnInNote(at: 5) }
        XCTAssertTrue(try stage.isDrawnInNote(at: 6), "The others stay")
        await stage.touches.hold(seconds: 0.3)
        stage.touches.end()
        try await waitUntil("a short pull puts the picture back", timeoutSeconds: 5) { !stage.pager.isHidden }
        XCTAssertFalse(stage.closing.isClosed)
        XCTAssertEqual(stage.backdrop.alpha, 1)
        try await waitUntil("the note draws it again", timeoutSeconds: 5) { try stage.isDrawnInNote(at: 5) }

        await stage.touches.begin(at: [stage.middle], thenSlideBy: CGVector(dx: 0, dy: 320))
        stage.touches.end()
        try await waitUntil("the viewer closes", timeoutSeconds: 5) { stage.closing.isClosed }
        try await waitUntil("the note draws it once more", timeoutSeconds: 5) { try stage.isDrawnInNote(at: 5) }
    }

    /// HUNT-2110: the square tiles of a line of pictures gave the viewer no place to go back to, so the note scrolled up
    /// and down looking for one while the picture hung over it.
    func testAPictureOfAGridGoesBackIntoItsSquareAndTheNoteStaysStill() async throws {
        let stage = try await openViewer(at: 4, arrangement: .gridFirst)
        let offset = stage.noteScrollView.contentOffset.y
        await stage.touches.begin(at: [stage.middle], thenSlideBy: CGVector(dx: 60, dy: 280))
        XCTAssertNotNil(stage.anchor(at: 4), "The viewer knows the square")
        stage.touches.end()
        var offsets: Set<CGFloat> = []
        try await waitUntil("the viewer closes", timeoutSeconds: 5) {
            offsets.insert(stage.noteScrollView.contentOffset.y)
            return stage.closing.isClosed
        }
        XCTAssertEqual(offsets, [offset])
        try await waitUntil("the square shows its picture again", timeoutSeconds: 5) { try stage.isDrawnInNote(at: 4) }
    }

    /// Swiped to a picture the note draws without a place of its own, the note does not end up elsewhere.
    func testANoteWithoutAPlaceForThePictureStaysWhereItWas() async throws {
        let stage = try await openViewer(at: 0, arrangement: .pictureWithoutPlace(at: 50))
        let offset = stage.noteScrollView.contentOffset.y
        stage.viewer.turnPage(by: 50)
        stage.viewer.closeToNote()
        try await waitUntil("the viewer closes", timeoutSeconds: 5) { stage.closing.isClosed }
        XCTAssertEqual(stage.noteScrollView.contentOffset.y, offset, accuracy: 0.5)
    }

    /// HUNT-2113: swiped to quickly, a page whose picture is not read yet was filled with the picture the viewer was opened on, which
    /// a pull then carried into the note.
    func testAPageStillReadingItsPictureDoesNotShowTheOneOpened() async throws {
        let stage = try await openViewer(at: 0)
        stage.viewer.turnPage(by: 40)
        let page = try XCTUnwrap(stage.pager.subviews.compactMap { view in view as? ZoomingImageScrollView }.first { page in
            abs(page.frame.minX - CGFloat(40) * stage.pager.bounds.width) < 1
        })
        XCTAssertNil(page.image)
        try await waitUntil("it shows its own picture once read", timeoutSeconds: 5) { page.image != nil }
    }

    /// A picture read while its page is pulled is taken at once, before the page's next layout: at its size on the page.
    func testAPictureJustReadIsMeasuredAsThePageFitsIt() {
        let page = ZoomingImageScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        page.enlargesToFit = true
        page.image = Self.blueImage(side: 1_000)
        XCTAssertEqual(page.shownImageFrame(in: page).width, 352, accuracy: 0.5)
    }

    /// The viewer makes its pages anew once the note's pictures are found, which decoded the picture tapped a second time.
    func testAPageMadeAnewWaitsForTheDecodingUnderWay() async throws {
        let fileLocation = URL(fileURLWithPath: "/picture.png")
        let content = ZoomedPictureContent(image: try XCTUnwrap(Self.blueImage(side: 8).cgImage), isDrawing: false)
        var decodings: [CheckedContinuation<ZoomedPictureContent, any Error>] = []
        let images = PictureGalleryImages(decode: { _ in try await withCheckedThrowingContinuation { decoding in decodings.append(decoding) } })
        var pagesShown: [String] = []
        images.load(fileLocation) { _ in pagesShown.append("the page before") }
        try await waitUntil("the picture is being decoded") { decodings.count == 1 }
        images.load(fileLocation) { picture in pagesShown.append(picture == nil ? "a failure" : "the page made anew") }
        try await expectThroughout(seconds: 0.1, "the file is decoded once") { decodings.count == 1 }
        decodings.removeFirst().resume(returning: content)
        try await waitUntil("the picture is shown") { !pagesShown.isEmpty }
        XCTAssertEqual(pagesShown, ["the page made anew"])
        XCTAssertNotNil(images.picture(at: fileLocation))
    }

    // MARK: Helpers

    /// Whether the viewer asked to be taken away.
    private final class Closing { var isClosed = false }

    @MainActor
    private struct Stage {
        let gallery: PictureGallery
        let viewer: PictureGalleryView
        let pager: UIScrollView
        let note: UIView
        let noteScrollView: UIScrollView
        let touches: SynthesizedTouches
        let closing: Closing

        var middle: CGPoint { CGPoint(x: viewer.bounds.midX, y: viewer.bounds.midY) }
        /// The black behind the pages, the viewer's first view.
        var backdrop: UIView { viewer.subviews[0] }

        /// The place of a picture in the note, while it is on screen.
        func anchor(at index: Int) -> PictureAnchorView? {
            PictureAnchorView.shownAnchors(under: note, excluding: nil).first { anchor in
                anchor.path == gallery.pictures[index].path && note.bounds.intersects(anchor.convert(anchor.bounds, to: note))
            }
        }

        /// Whether the note draws the picture in its place: the pictures are blue, the note white.
        func isDrawnInNote(at index: Int) throws -> Bool {
            let anchor = try XCTUnwrap(anchor(at: index), "Picture \(index) is on screen")
            let place = anchor.convert(CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: note)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            let pixel = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
                note.drawHierarchy(in: note.bounds.offsetBy(dx: -place.x, dy: -place.y), afterScreenUpdates: true)
            }
            let bytes = try XCTUnwrap(pixel.cgImage?.dataProvider?.data as Data?)
            // Blue has one channel at its full value and two at nothing; white has all.
            return bytes.prefix(3).contains { channel in channel < 100 }
        }
    }

    /// The viewer open and at rest on a picture of the note, which shows it.
    private func openViewer(at index: Int, arrangement: NoteOfPictures.Arrangement = .rows) async throws -> Stage {
        let folder = try TemporaryVault.make(prefix: "PicturePull", for: self).root
        let pictures = try (0..<Self.pictureCount).map { number in
            let path = try VaultPath("picture \(number).png")
            let fileLocation = try path.url(in: folder)
            try Self.blueImage(side: 8).pngData()?.write(to: fileLocation)
            return PictureGallery.Picture(path: path, fileLocation: fileLocation, noteLocation: nil)
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let shownImage = try XCTUnwrap(Self.blueImage(side: 8).cgImage)
        let note = UIHostingController(rootView: NoteOfPictures(pictures: pictures, image: shownImage, arrangement: arrangement))
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        controller.addChild(note)
        note.view.frame = controller.view.bounds
        controller.view.addSubview(note.view)
        note.didMove(toParent: controller)
        var scrollView: UIScrollView?
        try await waitUntil("the note is laid out") {
            scrollView = Self.scrollView(under: note.view)
            return (scrollView?.contentSize.height ?? 0) > note.view.bounds.height
        }
        let noteScrollView = try XCTUnwrap(scrollView)
        try await expectThroughout(seconds: 0.5, "the squares read their pictures")

        let gallery = PictureGallery(opening: pictures[index])
        gallery.takeNotePictures(pictures)
        let closing = Closing()
        let viewer = PictureGalleryView(gallery: gallery) { closing.isClosed = true }
        viewer.frame = controller.view.bounds
        controller.view.addSubview(viewer)
        let pager = try XCTUnwrap(viewer.subviews.compactMap { view in view as? UIScrollView }.first)
        try await waitUntil("the viewer is open", timeoutSeconds: 5) { !pager.isHidden }
        return Stage(gallery: gallery, viewer: viewer, pager: pager, note: note.view, noteScrollView: noteScrollView, touches: SynthesizedTouches(window: window), closing: closing)
    }

    /// A quick swipe to the left, returned from while the page still moves.
    private func swipeToNextPicture(on stage: Stage) async {
        await stage.touches.begin(at: [CGPoint(x: stage.viewer.bounds.width * 0.85, y: stage.middle.y)],
                                  thenSlideBy: CGVector(dx: -stage.viewer.bounds.width * 0.65, dy: 0), steps: 8)
        stage.touches.end()
    }

    private static func scrollView(under view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { subview in scrollView(under: subview) }.first
    }

    private static func blueImage(side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor(red: 0, green: 0, blue: 1, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }
}

/// A hundred small pictures of different sizes, three to a row, and no text.
private struct NoteOfPictures: View {
    enum Arrangement: Equatable {
        /// Three to a row, each a picture of its own.
        case rows
        /// The first thirty as the squares of one line of pictures, the others in rows.
        case gridFirst
        /// Rows, with one picture drawn without telling where.
        case pictureWithoutPlace(at: Int)
    }

    let pictures: [PictureGallery.Picture]
    let image: CGImage
    let arrangement: Arrangement

    private var gridCount: Int { arrangement == .gridFirst ? 30 : 0 }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if gridCount > 0 {
                    PictureGridView(pictures: pictures.prefix(gridCount).compactMap { picture in
                        picture.path.map { path in .resolved(PictureGridPicture(path: path, location: picture.fileLocation, version: 0)) }
                    })
                }
                ForEach(Array(stride(from: gridCount, to: pictures.count, by: 3)), id: \.self) { rowStart in
                    HStack(spacing: 8) {
                        ForEach(rowStart..<min(rowStart + 3, pictures.count), id: \.self) { index in
                            let side = CGFloat(44 + (index * 17) % 60)
                            Image(decorative: image, scale: 1).resizable()
                                .pictureAnchor(path: arrangement == .pictureWithoutPlace(at: index) ? nil : pictures[index].path, shownImage: image)
                                .frame(width: side, height: side)
                        }
                    }
                }
            }
        }
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }
}

private extension SynthesizedTouches {
    /// A finger landing at `points` and moving on by `distance` a moment later, still down at the end. One that moved as
    /// it landed would have no speed, which a real finger always has.
    func begin(at points: [CGPoint], thenSlideBy distance: CGVector, steps: Int = 16) async {
        begin(at: points)
        await hold(seconds: 0.05)
        await slide(to: points.map { point in CGPoint(x: point.x + distance.dx, y: point.y + distance.dy) }, steps: steps)
    }
}
#endif
