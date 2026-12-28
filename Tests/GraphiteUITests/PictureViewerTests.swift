/**
 * File: PictureViewerTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The phone's picture viewer: pulling a picture down to close it, where pictures are fitted, how far
 *              the note scrolls to show one, and the pictures swiped through.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

/// A picture pulled down follows the finger, shrinks and lets the note show; a release closes it
/// when the picture was heading far enough down, so a flick counts as much as a long pull.
final class PictureDismissDragTests: XCTestCase {
    private let drag = PictureDismissDrag(containerSize: CGSize(width: 400, height: 800))

    func testOnlyAPullMoreDownThanSidewaysStartsClosing() {
        XCTAssertTrue(PictureDismissDrag.beginsDismissal(velocity: CGVector(dx: 50, dy: 300)))
        XCTAssertFalse(PictureDismissDrag.beginsDismissal(velocity: CGVector(dx: 300, dy: 50)), "A sideways swipe turns the page")
        XCTAssertFalse(PictureDismissDrag.beginsDismissal(velocity: CGVector(dx: 0, dy: -300)), "A pull up does not close")
    }

    func testThePictureFollowsDownAndSidewaysButOnlyARubberBandUp() {
        XCTAssertEqual(drag.pictureOffset(translation: CGPoint(x: 30, y: 200)), CGPoint(x: 30, y: 200))
        let pulledUp = drag.pictureOffset(translation: CGPoint(x: 0, y: -400)).y
        XCTAssertLessThan(pulledUp, 0)
        XCTAssertGreaterThan(pulledUp, -PictureDismissDrag.upwardCeiling, "Never further up than the band's ceiling")
        XCTAssertGreaterThan(drag.pictureOffset(translation: CGPoint(x: 0, y: -20)).y, -20, "Up, it follows less than the finger")
    }

    func testTheBackdropFadesAndThePictureShrinksWithTheDistance() {
        XCTAssertEqual(drag.backdropOpacity(translation: .zero), 1)
        XCTAssertEqual(drag.pictureScale(translation: .zero), 1)
        let halfway = CGPoint(x: 0, y: 180)
        XCTAssertEqual(drag.backdropOpacity(translation: halfway), 0.5, accuracy: 0.001)
        XCTAssertEqual(drag.pictureScale(translation: halfway), 1 - (1 - PictureDismissDrag.smallestScale) / 2, accuracy: 0.001)
        XCTAssertEqual(drag.backdropOpacity(translation: CGPoint(x: 0, y: 2_000)), 0)
        XCTAssertEqual(drag.pictureScale(translation: CGPoint(x: 0, y: 2_000)), PictureDismissDrag.smallestScale, accuracy: 0.001)
        XCTAssertEqual(drag.backdropOpacity(translation: CGPoint(x: 0, y: -100)), 1, "A pull up keeps the backdrop")
    }

    func testAFlickClosesAsSurelyAsALongPullAndAFlickBackKeepsItOpen() {
        XCTAssertEqual(drag.closeDistance, 96)
        XCTAssertTrue(drag.closesOnRelease(translation: CGPoint(x: 0, y: 20), velocity: CGVector(dx: 0, dy: 900)), "A short flick down closes")
        XCTAssertFalse(drag.closesOnRelease(translation: CGPoint(x: 0, y: 60), velocity: CGVector(dx: 0, dy: 120)),
                       "A slow drift at the end of a short pull stays")
        XCTAssertTrue(drag.closesOnRelease(translation: CGPoint(x: 0, y: 200), velocity: .zero), "A long pull let go at rest closes")
        XCTAssertFalse(drag.closesOnRelease(translation: CGPoint(x: 0, y: 60), velocity: .zero), "A short pull let go at rest stays")
        XCTAssertFalse(drag.closesOnRelease(translation: CGPoint(x: 0, y: 200), velocity: CGVector(dx: 0, dy: -1_500)), "Flicked back up, it stays")
    }

    func testAPictureTakenWhileItsPageSettlesReachesItsPlaceByTheCloseDistance() {
        XCTAssertEqual(drag.settlingShare(translation: .zero), 1, "Nothing jumps as the finger takes it")
        XCTAssertEqual(drag.settlingShare(translation: CGPoint(x: 0, y: 48)), 0.5, accuracy: 0.001)
        XCTAssertEqual(drag.settlingShare(translation: CGPoint(x: 0, y: 300)), 0)
        XCTAssertEqual(drag.settlingShare(translation: CGPoint(x: 0, y: -50)), 1)
    }

    func testTheHapticPointIsTheCloseDistance() {
        XCTAssertFalse(drag.isPastCloseDistance(translation: CGPoint(x: 0, y: 95)))
        XCTAssertTrue(drag.isPastCloseDistance(translation: CGPoint(x: 0, y: 97)))
    }
}

/// Where the viewer fits a picture, and how far the note scrolls to show one.
final class PictureViewerGeometryTests: XCTestCase {
    func testAPictureIsFittedInsideTheMarginsAndCentred() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)
        let wide = PictureViewerGeometry.fittedFrame(imageSize: CGSize(width: 2_000, height: 1_000), in: bounds)
        XCTAssertEqual(wide, CGRect(x: 24, y: 400 - 88, width: 352, height: 176))
        let small = PictureViewerGeometry.fittedFrame(imageSize: CGSize(width: 10, height: 20), in: bounds)
        XCTAssertEqual(small.width, 352, accuracy: 0.001, "A small picture is enlarged to fit, as the zoom always showed it")
        XCTAssertEqual(small.midX, 200, accuracy: 0.001)
    }

    private func offset(showing frame: CGRect, from currentOffset: CGFloat) -> CGFloat {
        PictureViewerGeometry.smallestScrollOffset(showing: frame, currentOffset: currentOffset, visibleTop: 100, visibleBottom: 700,
                                                   minimumOffset: -84, maximumOffset: 5_000)
    }

    func testAPictureAlreadyShownDoesNotScrollTheNote() {
        XCTAssertEqual(offset(showing: CGRect(x: 0, y: 1_200, width: 300, height: 200), from: 1_000), 1_000)
    }

    func testAPictureBelowComesUpOnlyToTheBottomEdge() {
        XCTAssertEqual(offset(showing: CGRect(x: 0, y: 2_000, width: 300, height: 200), from: 1_000), 1_500)
    }

    func testAPictureAboveOrTallerThanTheScreenComesToTheTopEdge() {
        XCTAssertEqual(offset(showing: CGRect(x: 0, y: 400, width: 300, height: 200), from: 1_000), 300)
        XCTAssertEqual(offset(showing: CGRect(x: 0, y: 1_500, width: 300, height: 900), from: 1_000), 1_400)
    }

    func testTheOffsetStaysWithinTheNote() {
        XCTAssertEqual(offset(showing: CGRect(x: 0, y: 0, width: 300, height: 200), from: 400), -84)
        XCTAssertEqual(offset(showing: CGRect(x: 0, y: 9_000, width: 300, height: 200), from: 400), 5_000)
    }
}

/// The pictures the viewer swipes through, which grow from the one tapped to the note's own.
@MainActor
final class PictureGalleryTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/Vault", isDirectory: true)

    private func picture(_ name: String, at noteLocation: Int? = nil) -> PictureGallery.Picture {
        PictureGallery.Picture(path: try? VaultPath(name), fileLocation: root.appendingPathComponent(name), noteLocation: noteLocation)
    }

    func testTheNotesPicturesComeInWithTheTappedOneStillShown() {
        let gallery = PictureGallery(opening: picture("c.png"))
        XCTAssertNil(gallery.positionText)
        gallery.takeNotePictures([picture("a.png", at: 1), picture("b.png", at: 10), picture("a.png", at: 20), picture("c.png", at: 30)])
        XCTAssertEqual(gallery.pictures.map(\.fileLocation.lastPathComponent), ["a.png", "b.png", "c.png"])
        XCTAssertEqual(gallery.currentIndex, 2)
        XCTAssertEqual(gallery.current.noteLocation, 30)
        XCTAssertEqual(gallery.positionText, "3 of 3")
    }

    func testAPictureTheNoteDoesNotEmbedStaysAlone() {
        let gallery = PictureGallery(opening: picture("from-another-note.png"))
        gallery.takeNotePictures([picture("a.png", at: 1), picture("b.png", at: 10)])
        XCTAssertEqual(gallery.pictures.count, 1)
        XCTAssertTrue(gallery.shows(root.appendingPathComponent("from-another-note.png")))
    }

    func testTurningThePageTellsTheWindowWhichPictureShows() throws {
        let gallery = PictureGallery(opening: picture("a.png"))
        gallery.takeNotePictures([picture("a.png", at: 1), picture("b.png", at: 10)])
        var shownPaths: [VaultPath] = []
        gallery.currentPictureDidChange = { path in shownPaths.append(path) }
        gallery.show(index: 1)
        gallery.show(index: 1)
        gallery.show(index: 5)
        XCTAssertEqual(shownPaths, [try VaultPath("b.png")])
        XCTAssertEqual(gallery.positionText, "2 of 2")
    }

    func testTheNotesTextIsReadForItsPicturesInOrder() async throws {
        let gallery = PictureGallery(opening: picture("b.png"))
        let text = "![[a.png]] and ![[missing.png]]\n\n![[b.png]]"
        await gallery.loadNotePictures(noteText: text, root: root) { embed in
            embed.target == "missing.png" ? nil : try? VaultPath(embed.target)
        }
        XCTAssertEqual(gallery.pictures.map(\.fileLocation.lastPathComponent), ["a.png", "b.png"])
        XCTAssertEqual(gallery.currentIndex, 1)
        XCTAssertEqual(gallery.current.noteLocation, (text as NSString).range(of: "![[b.png]]").location)
    }
}

/// The zoomed picture and the note's pictures are one value: a picture opened from a canvas or a
/// file after a note's picture was closed never shows that note's pictures, nor unfolds or scrolls it.
@MainActor
final class ViewedPictureTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/Vault", isDirectory: true)

    private func noteGallery(opening name: String) -> PictureGallery {
        PictureGallery(opening: PictureGallery.Picture(path: try? VaultPath(name), fileLocation: root.appendingPathComponent(name), noteLocation: 4))
    }

    func testClosingTheZoomDropsTheNotesPictures() throws {
        let workspace = WorkspaceModel()
        let path = try VaultPath("X.png")
        workspace.viewedPicture = ViewedPicture(path: path, gallery: noteGallery(opening: "X.png"))
        XCTAssertNotNil(workspace.viewedImageGallery)
        workspace.viewedImage = nil
        XCTAssertNil(workspace.viewedPicture)
        XCTAssertNil(workspace.viewedImageGallery)
    }

    func testAPictureOpenedWithoutANoteShowsAlone() throws {
        let workspace = WorkspaceModel()
        let path = try VaultPath("X.png")
        workspace.viewedPicture = ViewedPicture(path: path, gallery: noteGallery(opening: "X.png"))
        // A canvas opens the same picture while the note's zoom is still recorded.
        workspace.viewedImage = path
        XCTAssertEqual(workspace.viewedImage, path)
        XCTAssertNil(workspace.viewedImageGallery, "The canvas's picture does not swipe through the note's pictures")
    }

    func testTurningThePageKeepsTheNotesPictures() throws {
        let workspace = WorkspaceModel()
        let gallery = noteGallery(opening: "X.png")
        workspace.viewedPicture = ViewedPicture(path: try VaultPath("X.png"), gallery: gallery)
        workspace.viewedPicture?.turn(to: try VaultPath("Y.png"))
        XCTAssertEqual(workspace.viewedImage, try VaultPath("Y.png"))
        XCTAssertTrue(workspace.viewedImageGallery === gallery)
    }
}
