/**
 * File: ImageZoomOverlayMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Zooming into a picture on the Mac: the picture fits the window, magnifies, and closes on a click while fitted;
 *              stepping past a picture still being read.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import Synchronization
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The Mac's zoomed picture (`MagnifyingImageScrollView`), which the zoom over a note and the
/// image tab show.
@MainActor
final class ImageZoomOverlayMacTests: XCTestCase {
    private func picture(width: Int, height: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    /// A picture larger than the view is fitted inside it, with a margin, and can be magnified
    /// up to eight times that; one smaller than the view is shown at its own size.
    func testAPictureFitsTheViewAndMagnifiesFromThere() throws {
        let scrollView = MagnifyingImageScrollView(frame: NSRect(x: 0, y: 0, width: 848, height: 548))
        scrollView.image = try picture(width: 1600, height: 1000)
        scrollView.layoutSubtreeIfNeeded()
        XCTAssertEqual(scrollView.fittedMagnification, 0.5, accuracy: 0.001, "(848 - 2 × 24) / 1600 and (548 - 2 × 24) / 1000")
        XCTAssertEqual(scrollView.magnification, 0.5, accuracy: 0.001)
        XCTAssertTrue(scrollView.isFitted)
        XCTAssertEqual(scrollView.maxMagnification, 4, accuracy: 0.001)

        let small = MagnifyingImageScrollView(frame: NSRect(x: 0, y: 0, width: 848, height: 548))
        small.image = try picture(width: 200, height: 100)
        small.layoutSubtreeIfNeeded()
        XCTAssertEqual(small.fittedMagnification, 1, accuracy: 0.001, "A small picture is not enlarged to fit.")
    }

    /// The zoom over a note enlarges a small picture to the window. One more than four times smaller than the window ended
    /// the app: AppKit refuses a smallest magnification above the largest, which is 4 before any is set.
    func testASmallPictureIsEnlargedToTheWindowAlsoAfterALargeOne() throws {
        let scrollView = MagnifyingImageScrollView(frame: NSRect(x: 0, y: 0, width: 848, height: 548))
        scrollView.enlargesToFit = true
        for (side, fittedMagnification) in [(32, 15.625), (2000, 0.25), (20, 25), (2000, 0.25)] as [(Int, CGFloat)] {
            scrollView.image = try picture(width: side, height: side)
            scrollView.layoutSubtreeIfNeeded()
            XCTAssertEqual(scrollView.magnification, fittedMagnification, accuracy: 0.001, "\(side) pixels")
            XCTAssertEqual(scrollView.maxMagnification, fittedMagnification * MagnifyingImageScrollView.maximumZoomFactor, accuracy: 0.001)
        }
    }

    /// A click on the fitted picture closes the zoom; once magnified, a click does not.
    func testAClickClosesOnlyWhileThePictureIsFitted() throws {
        let scrollView = MagnifyingImageScrollView(frame: NSRect(x: 0, y: 0, width: 848, height: 548))
        scrollView.image = try picture(width: 1600, height: 1000)
        scrollView.layoutSubtreeIfNeeded()
        var closeCount = 0
        scrollView.singleClickWhileFitted = { closeCount += 1 }
        scrollView.clickedOnce()
        XCTAssertEqual(closeCount, 1)
        scrollView.magnification = 2
        scrollView.clickedOnce()
        XCTAssertEqual(closeCount, 1)
    }

    // MARK: Stepping past a picture still being read

    /// A picture whose reader waits until it is let through, as a large one takes long to read: a presenter of the file is
    /// asked before another one reads it, and answers when the test says.
    private final class HeldPicture: NSObject, NSFilePresenter, Sendable {
        let location: URL
        var presentedItemURL: URL? { location }
        let presentedItemOperationQueue = OperationQueue()
        private let waitingReaders = Mutex<[@Sendable () -> Void]>([])

        var isBeingRead: Bool { waitingReaders.withLock { readers in !readers.isEmpty } }

        init(at location: URL) {
            self.location = location
            super.init()
            NSFileCoordinator.addFilePresenter(self)
        }

        func relinquishPresentedItem(toReader reader: @escaping @Sendable ((@Sendable () -> Void)?) -> Void) {
            waitingReaders.withLock { readers in readers.append { reader(nil) } }
        }

        func letThrough() {
            NSFileCoordinator.removeFilePresenter(self)
            let readers = waitingReaders.withLock { readers in
                defer { readers = [] }
                return readers
            }
            for reader in readers { reader() }
        }
    }

    private func svg(side: Int) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(side)\" height=\"\(side)\"><rect width=\"\(side)\" height=\"\(side)\" fill=\"red\"/></svg>"
    }

    /// The zoom of a note's two pictures, as the window shows it.
    private struct ZoomedNotePictures: View {
        let gallery: PictureGallery
        var body: some View {
            ImageZoomOverlay(location: gallery.current.fileLocation, title: gallery.current.fileLocation.lastPathComponent, gallery: gallery, close: {})
        }
    }

    /// The picture stepped past took the place of the one stepped to when its reading ended later: a spinner that never ended.
    func testAPictureSteppedPastThatIsReadLaterDoesNotTakeThePlaceOfTheOneShown() async throws {
        HostedAccessibility.turnOn(for: self)
        let vault = try TemporaryVault.make(prefix: "ImageZoomOverlayMacTests", for: self)
        // A drawing, whose reading goes on to its end when nothing asks for it any more; that of another SVG gives up.
        let drawing = VectorDrawing(size: CGSize(width: 80, height: 80), background: .white, shapes: [])
        let drawingFile = try SVGDrawingFile.encode(drawing, payload: DrawingPayload(width: 80, height: 80, background: .white, strokes: Data("strokes".utf8)))
        let steppedPast = HeldPicture(at: try vault.writeFile("Large.svg", data: drawingFile))
        let others = try ["One.svg", "Two.svg"].map { name in HeldPicture(at: try vault.writeFile(name, text: svg(side: 10))) }
        // Also after a failure: a reading still held would keep its place among the pictures read at a time.
        defer { for picture in [steppedPast] + others { picture.letThrough() } }
        let steppedTo = try vault.writeFile("Small.svg", text: svg(side: 40))
        let pictures = [steppedPast.location, steppedTo].map { location in PictureGallery.Picture(path: nil, fileLocation: location, noteLocation: nil) }
        let gallery = PictureGallery(opening: pictures[0])
        gallery.takeNotePictures(pictures)
        let hostingView = NSHostingView(rootView: ZoomedNotePictures(gallery: gallery).frame(width: 800, height: 600))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = hostingView
        window.showInvisibly()
        func showsSmallPicture() -> Bool { HostedAccessibility.elements(in: hostingView).contains { element in element.label == "Small.svg" } }

        try await waitUntil("the first picture is being read", timeoutSeconds: 10) { steppedPast.isBeingRead }
        XCTAssertTrue(gallery.step(by: 1))
        try await waitUntil("the second picture shows", timeoutSeconds: 10) { showsSmallPicture() }
        steppedPast.letThrough()
        // Two pictures are read at a time: once two others are, the first one's reading has ended.
        let readings = others.map { other in Task { try await ImageFileService().displayImage(at: other.location, maximumPixelDimension: 100) } }
        try await waitUntil("the first picture's reading has ended", timeoutSeconds: 10) { others.allSatisfy { other in other.isBeingRead } }
        for other in others { other.letThrough() }
        for reading in readings { _ = try await reading.value }

        XCTAssertTrue(showsSmallPicture())
    }
}
#endif
