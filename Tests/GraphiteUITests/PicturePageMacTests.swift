/**
 * File: PicturePageMacTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Pictures with see-through parts on the Mac: black lines are seen in the zoom of a light note, and a Graphite
 *              drawing without paper is on white in a dark note, in the zoom and in its own tab.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PicturePageMacTests: XCTestCase {
    /// A black square in the middle fifth of a see-through picture.
    private static let diagram = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"100\"><rect x=\"40\" y=\"40\" width=\"20\" height=\"20\"/></svg>"

    /// The same square as a Graphite drawing without paper.
    private func drawingWithoutPaper() throws -> Data {
        let square = VectorShape(subpaths: [[CGPoint(x: 40, y: 40), CGPoint(x: 60, y: 40), CGPoint(x: 60, y: 60), CGPoint(x: 40, y: 60)]],
                                 color: VectorInkColor(red: 0, green: 0, blue: 0, alpha: 1))
        let drawing = VectorDrawing(size: CGSize(width: 100, height: 100), background: .transparent, shapes: [square])
        return try SVGDrawingFile.encode(drawing, payload: DrawingPayload(width: 100, height: 100, background: .transparent, strokes: Data("strokes".utf8)))
    }

    /// How bright `view` is drawn in the picture's middle and beside it, 0 black and 1 white, once its picture is read.
    private func brightness(of view: some View, isDark: Bool) async throws -> (ink: Double, page: Double) {
        let side = 300
        let hostingView = NSHostingView(rootView: view.frame(width: CGFloat(side), height: CGFloat(side)).background(isDark ? Color.black : Color.white))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: side, height: side), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        defer { window.close() }
        window.contentView = hostingView
        window.showInvisibly()
        func picture(in view: NSView) -> MagnifyingImageScrollView? {
            (view as? MagnifyingImageScrollView) ?? view.subviews.lazy.compactMap { subview in picture(in: subview) }.first
        }
        try await waitUntil("the picture shows", timeoutSeconds: 10) { picture(in: hostingView)?.image != nil }
        window.layoutIfNeeded()
        window.displayIfNeeded()
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let shown = try XCTUnwrap(picture(in: hostingView))
        try XCTUnwrap(hostingView.layer).render(in: context)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        func red(atX column: Int, row: Int) -> Double { Double(pixels[(row * side + column) * 4]) / 255 }
        // The picture is in the middle; a quarter of it from its left edge there is no ink.
        let shownWidth = CGFloat(try XCTUnwrap(shown.image).width) * shown.magnification
        return (red(atX: side / 2, row: side / 2), red(atX: side / 2 - Int(shownWidth / 4), row: side / 2))
    }

    /// A diagram with black lines and no background was black on the zoom's black backdrop.
    func testADiagramWithoutBackgroundIsZoomedOnWhiteOverALightNote() async throws {
        let vault = try TemporaryVault.make(prefix: "PicturePageMacTests", for: self)
        let diagram = try vault.writeFile("Diagram.svg", text: Self.diagram)
        let light = try await brightness(of: ImageZoomOverlay(location: diagram, title: "Diagram.svg", close: {}), isDark: false)
        XCTAssertEqual(light.ink, 0, accuracy: 0.05)
        XCTAssertEqual(light.page, 1, accuracy: 0.05)
        let dark = try await brightness(of: ImageZoomOverlay(location: diagram, title: "Diagram.svg", close: {}), isDark: true)
        XCTAssertEqual(dark.page, 0, accuracy: 0.1, "One drawn in white for a dark note is seen there.")
    }

    func testADrawingWithoutPaperIsOnWhiteInADarkWindowsZoomAndTab() async throws {
        let vault = try TemporaryVault.make(prefix: "PicturePageMacTests", for: self)
        let drawing = try vault.writeFile("Drawing.svg", data: try drawingWithoutPaper())
        let zoomed = try await brightness(of: ImageZoomOverlay(location: drawing, title: "Drawing.svg", close: {}), isDark: true)
        XCTAssertEqual(zoomed.ink, 0, accuracy: 0.05)
        XCTAssertEqual(zoomed.page, 1, accuracy: 0.05)
        let tab = try await brightness(of: ImagePane(location: drawing, path: try VaultPath("Drawing.svg"), drawingVersion: 0, editDrawing: {}), isDark: true)
        XCTAssertEqual(tab.ink, 0, accuracy: 0.05)
        XCTAssertEqual(tab.page, 1, accuracy: 0.05)
    }

    /// The Mac cannot edit a drawing, and drew one without paper black on a dark note.
    func testADrawingThatCannotBeEditedIsOnWhiteInADarkNote() async throws {
        let vault = try TemporaryVault.make(prefix: "PicturePageMacTests", for: self)
        let thumbnail = try await ReadingImageCache().thumbnail(for: try vault.writeFile("Drawing.svg", data: try drawingWithoutPaper()), kind: .block)
        XCTAssertTrue(thumbnail.isEditableDrawing)
        for (isDark, isDrawing, alpha) in [(true, true, 255), (true, false, 0), (false, true, 0)] as [(Bool, Bool, UInt8)] {
            let view = EmbeddedImageView(image: thumbnail.image, aspectRatio: 1, displayWidth: 100, isDrawing: isDrawing, edit: nil, view: nil)
            XCTAssertEqual(try opacityBesideInk(of: view, isDark: isDark), alpha, "dark \(isDark), drawing \(isDrawing)")
        }
    }

    /// How opaque `view`, 100 points wide, is beside the ink of its picture.
    private func opacityBesideInk(of view: some View, isDark: Bool) throws -> UInt8 {
        let renderer = ImageRenderer(content: view.frame(width: 100).environment(\.colorScheme, isDark ? .dark : .light))
        renderer.scale = 1
        let context = try XCTUnwrap(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(try XCTUnwrap(renderer.cgImage), in: CGRect(x: 0, y: 0, width: 100, height: 100))
        return try XCTUnwrap(context.data).load(fromByteOffset: (50 * 100 + 20) * 4 + 3, as: UInt8.self)
    }

    /// A drawing in a sentence or a table stayed black on a dark note, and so did one in the grid: neither was asked whether it is a drawing.
    func testADrawingInsideTextAndInTheGridIsOnWhiteInADarkNote() async throws {
        let vault = try TemporaryVault.make(prefix: "PicturePageMacTests", for: self)
        let drawing = try vault.writeFile("Drawing.svg", data: try drawingWithoutPaper())
        let diagram = try vault.writeFile("Diagram.svg", text: Self.diagram)
        let cache = ReadingImageCache()
        for kind in [ReadingThumbnailKind.inline, .tile] {
            let thumbnail = try await cache.thumbnail(for: drawing, kind: kind)
            XCTAssertTrue(thumbnail.isEditableDrawing, "\(kind)")
            let ofDiagram = try await cache.thumbnail(for: diagram, kind: kind)
            XCTAssertFalse(ofDiagram.isEditableDrawing, "\(kind)")
        }
        let inline = try await cache.thumbnail(for: drawing, kind: .inline)
        for (isDark, isDrawing, alpha) in [(true, inline.isEditableDrawing, 255), (true, false, 0), (false, true, 0)] as [(Bool, Bool, UInt8)] {
            let view = InlinePictureView(image: inline.image, description: "Drawing", path: nil, isDrawing: isDrawing)
            XCTAssertEqual(try opacityBesideInk(of: view, isDark: isDark), alpha, "dark \(isDark), drawing \(isDrawing)")
        }
    }
}
#endif
