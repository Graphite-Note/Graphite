/**
 * File: MacPDFPageListTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The page list beside a PDF on the Mac: the pictures it shows after a page is moved from its menu, by a
 *              drag within the list or by Undo, also after a page was dragged over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
import PDFKit
import UniformTypeIdentifiers
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPDFPageListTests: XCTestCase {
    private static let listSize = CGSize(width: 210, height: 800)
    private static let pageColors: [(name: String, color: NSColor)] = [("red", .red), ("green", .green), ("blue", .blue)]

    private final class PromisedPage: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
        private static let pageType = NSPasteboard.PasteboardType(UTType.graphitePDFPage.identifier)
        private var encoded = Data()

        convenience init(encoded: Data) {
            self.init()
            self.encoded = encoded
            fileType = UTType.data.identifier
            delegate = self
        }

        override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
            super.writableTypes(for: pasteboard) + [Self.pageType]
        }

        override func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
            type == Self.pageType ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
        }

        override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
            type == Self.pageType ? encoded : super.pasteboardPropertyList(forType: type)
        }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "Page" }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo location: URL) async throws {}
    }

    private struct ShownList {
        let session: PDFSession
        let commands: PDFPageCommands
        let window: NSWindow
        let list: NSView
        let pdfView: PDFView
        /// The pasteboard the list reads a drag from.
        let pasteboard: NSPasteboard
    }

    /// A PDF of three pages, red, green and blue, with its page list beside it as in the pane.
    private func showList() async throws -> ShownList {
        let location = try TemporaryVault.make(prefix: "MacPDFPageList", for: self).root.appendingPathComponent("Colors.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 300, height: 400)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for page in Self.pageColors {
            context.beginPDFPage(nil)
            context.setFillColor(page.color.cgColor)
            context.fill(mediaBox)
            context.endPDFPage()
        }
        context.closePDF()
        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false

        let pdfView = GraphiteMacPDFView(frame: CGRect(x: Self.listSize.width, y: 0, width: 500, height: Self.listSize.height))
        pdfView.document = session.document
        pdfView.autoScales = true
        session.pdfView = pdfView
        let commands = PDFPageCommands(session: session)
        let renderer = PDFThumbnailRenderer()
        renderer.prepare(for: session)
        let pasteboard = NSPasteboard.withUniqueName()
        let list = NSHostingView(rootView: PDFPagesSidebar(session: session, commands: commands, renderer: renderer)
            .environment(\.pageListDragPasteboard, pasteboard.name).frame(width: Self.listSize.width))
        list.frame = CGRect(origin: .zero, size: Self.listSize)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 710, height: Self.listSize.height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 710, height: Self.listSize.height))
        content.addSubview(list)
        content.addSubview(pdfView)
        window.contentView = content
        window.showInvisibly()
        addTeardownBlock { @MainActor in
            window.close()
            renderer.removeThumbnails()
            pasteboard.releaseGlobally()
        }
        return ShownList(session: session, commands: commands, window: window, list: list, pdfView: pdfView, pasteboard: pasteboard)
    }

    /// The colors of the pages' pictures down the middle of the list, one name for each picture.
    private func colorsShown(in list: NSView) throws -> [String] {
        list.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(list.bitmapImageRepForCachingDisplay(in: list.bounds))
        list.cacheDisplay(in: list.bounds, to: bitmap)
        var names: [String] = []
        var previous: String?
        for row in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            // Beside the middle, clear of the page numbers.
            guard let color = bitmap.colorAt(x: bitmap.pixelsWide / 2 - bitmap.pixelsWide / 8, y: row)?.usingColorSpace(.sRGB) else { continue }
            let (red, green, blue) = (color.redComponent, color.greenComponent, color.blueComponent)
            let name: String? = if red > 0.8, green < 0.4, blue < 0.4 { "red" } else if green > 0.8, red < 0.6, blue < 0.4 { "green" }
                else if blue > 0.8, red < 0.4, green < 0.4 { "blue" } else { nil }
            if let name, name != previous { names.append(name) }
            previous = name
        }
        return names
    }

    private func expectColors(_ expected: [String], in shown: ShownList, _ moment: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        var seen: [String] = []
        let deadline = ContinuousClock.now + .seconds(6)
        try await waitUntil("the list shows its pages or has had its time", file: file, line: line) {
            seen = try colorsShown(in: shown.list)
            return seen == expected || ContinuousClock.now > deadline
        }
        XCTAssertEqual(seen, expected, moment, file: file, line: line)
    }

    private func step(in session: PDFSession, _ change: () -> Void) {
        session.undoManager.beginUndoGrouping()
        change()
        session.undoManager.endUndoGrouping()
    }

    func testThePagesPicturesFollowMoveUpAndUndo() async throws {
        let shown = try await showList()
        try await expectColors(["red", "green", "blue"], in: shown, "as opened")

        step(in: shown.session) { shown.commands.move(page: 2, to: 1) }
        try await expectColors(["red", "blue", "green"], in: shown, "the last page moved up")

        step(in: shown.session) { shown.commands.move(page: 1, to: 0) }
        try await expectColors(["blue", "red", "green"], in: shown, "moved up again")

        shown.session.undoManager.undo()
        try await expectColors(["red", "blue", "green"], in: shown, "one move undone")
    }

    /// HUNT-2102.
    func testAPageDraggedWithinTheListMovesAndItsPictureWithIt() async throws {
        let shown = try await showList()
        shown.session.undoManager.groupsByEvent = true
        try await expectColors(["red", "green", "blue"], in: shown, "as opened")

        let outcome = try drag(page: 2, in: shown).move(through: Self.fromTheLastPictureToTheFirst)
        XCTAssertTrue(outcome.wasTaken, "The list takes its own page.")
        try await expectColors(["blue", "red", "green"], in: shown, "the last page dragged to the top")
    }

    /// HUNT-2103: the exception a drag over the list ended with left the list as it was, whatever changed after it.
    func testMoveUpShowsInTheListAfterAPageWasDraggedOverIt() async throws {
        let shown = try await showList()
        try await expectColors(["red", "green", "blue"], in: shown, "as opened")

        let offTheList = NSPoint(x: 600, y: 400)
        let outcome = try drag(page: 2, in: shown).move(through: Self.fromTheLastPictureToTheFirst + [offTheList])
        XCTAssertFalse(outcome.wasTaken, "The page is let go beside the list.")
        step(in: shown.session) { shown.commands.move(page: 2, to: 1) }
        try await expectColors(["red", "blue", "green"], in: shown, "the last page moved up")
    }

    private static let fromTheLastPictureToTheFirst = stride(from: 200.0, through: 700.0, by: 50).map { y in NSPoint(x: 105, y: y) }

    /// A drag of a page of the list, with what SwiftUI's `draggable` writes: the page, and the promise of a file.
    private func drag(page pageIndex: Int, in shown: ShownList) throws -> PasteboardDrag {
        shown.pasteboard.clearContents()
        let page = PDFPageDragItem(sessionIdentifier: shown.session.identifier, pageIndex: pageIndex)
        XCTAssertTrue(shown.pasteboard.writeObjects([PromisedPage(encoded: try JSONEncoder().encode(page))]))
        let destination = try XCTUnwrap(descendants(of: shown.list).last { view in !view.registeredDraggedTypes.isEmpty }, "The list takes drops.")
        return PasteboardDrag(pasteboard: shown.pasteboard, window: shown.window, destination: destination)
    }

    private func descendants(of view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants(of:)) }
}
#endif
