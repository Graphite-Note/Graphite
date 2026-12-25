/**
 * File: PDFHighlightLinkTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Links to one highlight of a PDF in a workspace: copying one, following it to the highlight, embedding the
 *              part of the page around it, and printing that part with its note.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import XCTest
import PDFKit
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFHighlightLinkTests: XCTestCase {
    private var vault: TemporaryVault!
    private var lecture: VaultPath!
    private var notes: VaultPath!
    private let pictures = PDFRegionPictures()

    override func setUp() async throws {
        lecture = try VaultPath("Lecture 1.pdf")
        notes = try VaultPath("Notes.md")
        vault = try TemporaryVault.make(prefix: "PDFHighlightLinks", files: ["Notes.md": "# Notes\n"], for: self)
        try vault.writeFile(lecture.rawValue, data: try XCTUnwrap(HighlightedLecturePDF.data()))
    }

    private func makeWorkspace() async throws -> WorkspaceModel {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        return workspace
    }

    /// The link to the lecture's highlight as Copy Link to Highlight writes it.
    private func highlightLink(in workspace: WorkspaceModel) async throws -> String {
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: lecture.rawValue)))
        let page = try XCTUnwrap(document.page(at: HighlightedLecturePDF.highlightedPageIndex))
        let highlight = try XCTUnwrap(page.annotations.first)
        let linkedText = try XCTUnwrap(PDFLinkedText(mark: highlight, on: page, in: document))
        return await workspace.pdfTextLink(to: lecture, linkedText, showsText: true, for: notes)
    }

    /// The target inside `[[target|label]]`.
    private func target(of link: String) throws -> String {
        try XCTUnwrap(link.dropFirst(2).split(separator: "|").first.map(String.init))
    }

    // MARK: Following

    private func followedSession(_ target: String, in workspace: WorkspaceModel) async throws -> (session: PDFSession, viewer: PDFSessionViewer) {
        await workspace.follow(target, from: notes)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: lecture), workspace.errorMessage ?? "The PDF opened.")
        let document = workspace.document(for: tab)
        return (try XCTUnwrap(document.pdfSession), document.pdfViewer)
    }

    func testACopiedHighlightLinkShowsItsTextAndOpensItsPage() async throws {
        let workspace = try await makeWorkspace()
        let link = try await highlightLink(in: workspace)
        XCTAssertTrue(link.hasPrefix("[[Lecture 1.pdf#page=2&offset="), link)
        XCTAssertTrue(link.hasSuffix("|\(HighlightedLecturePDF.highlightedText)]]"), link)

        let opened = try await followedSession(try target(of: link), in: workspace)
        XCTAssertEqual(opened.session.currentPageIndex, HighlightedLecturePDF.highlightedPageIndex)
        XCTAssertNotNil(opened.viewer.linkedPlaceRequest, "The place waits for the PDF's view.")
        XCTAssertFalse(opened.session.hasUnsavedChanges, "Neither copying nor following a link changes the PDF.")
    }

    /// Dragged out of the PDF or added from its menu (issue #403): the embed names the part of the page, and no text.
    func testALiveViewIsAnEmbedOfThatPartOfThePage() async throws {
        let workspace = try await makeWorkspace()
        let place = try XCTUnwrap(PDFLinkPlace(pageNumber: 2, region: CGRect(x: 72, y: 520, width: 228, height: 20)))
        let embed = await workspace.pdfLiveViewEmbed(of: lecture, place, for: notes)
        XCTAssertEqual(embed, "![[Lecture 1.pdf#page=2&offset=72,560,0&rect=72,520,300,540|Lecture 1, p.2]]")
        let written = PDFLinkPlace.links(in: embed)
        XCTAssertEqual(written.map(\.place), [place])
    }

    func testALinkWhosePlaceIsNotOnThePageOpensThePage() async throws {
        let workspace = try await makeWorkspace()
        let opened = try await followedSession("Lecture 1.pdf#page=3&rect=900,900,950,950&annotation=9999R", in: workspace)
        XCTAssertEqual(opened.session.currentPageIndex, 2)
        XCTAssertNil(opened.viewer.linkedPlaceRequest)
    }

    /// The part of a page shown in a note, clicked: the path ended at the `#` of the folder, and a note named C was made.
    func testAPDFInAFolderWithANumberSignOpensFromItsEmbedAndMakesNoNote() async throws {
        let sheet = try VaultPath("C# notes/Sheet #2.pdf")
        try vault.writeFile(sheet.rawValue, data: try XCTUnwrap(HighlightedLecturePDF.data()))
        let workspace = try await makeWorkspace()
        await workspace.follow(WikiLinkResolver.markdownTarget(for: sheet, fragment: "page=2&rect=30,270,300,320"), from: notes, isWiki: false)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: sheet), workspace.errorMessage ?? "The PDF opened.")
        XCTAssertEqual(workspace.document(for: tab).pdfSession?.currentPageIndex, 1)
        XCTAssertNotNil(workspace.document(for: tab).pdfViewer.linkedPlaceRequest)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "C.md").path))
    }

    /// On the iPad and the iPhone the view scrolled as far as the damaged number said, to another page.
    func testAPointAboveOrBelowThePageOpensThePage() async throws {
        let workspace = try await makeWorkspace()
        for damagedOffset in ["0,5000,0", "0,-5000,0"] {
            let opened = try await followedSession("Lecture 1.pdf#page=2&offset=\(damagedOffset)", in: workspace)
            XCTAssertEqual(opened.session.currentPageIndex, 1)
            XCTAssertNil(opened.viewer.linkedPlaceRequest, damagedOffset)
        }
        let page = PDFPage()
        page.setBounds(CGRect(x: 100, y: 50, width: 400, height: 600), for: .cropBox)
        XCTAssertEqual(PDFLinkedPlace.point(CGPoint(x: 0, y: 665), on: page), CGPoint(x: 100, y: 650), "A little above the first line.")
        XCTAssertEqual(PDFLinkedPlace.point(CGPoint(x: 120, y: 300), on: page), CGPoint(x: 120, y: 300))
        XCTAssertNil(PDFLinkedPlace.point(CGPoint(x: 120, y: 700), on: page))
        page.rotation = 90
        XCTAssertEqual(PDFLinkedPlace.point(CGPoint(x: 90, y: 900), on: page), CGPoint(x: 100, y: 650))
        XCTAssertNil(PDFLinkedPlace.point(CGPoint(x: 600, y: 300), on: page))
    }

    /// A link opened in a new window, and a bookmark to a place, came to the page's top: the window opens the file by
    /// this way of its own, which read the page alone.
    func testAPlaceOpenedInANewWindowIsShownThere() async throws {
        let workspace = try await makeWorkspace()
        let openedTabID = await workspace.open(lecture, atFragment: "page=2&rect=30,270,300,320")
        let document = workspace.document(for: try XCTUnwrap(openedTabID))
        XCTAssertEqual(document.pdfSession?.currentPageIndex, 1)
        XCTAssertNotNil(document.pdfViewer.linkedPlaceRequest, "The place waits for the PDF's view.")
    }

    #if os(macOS)
    func testTheFollowedHighlightIsInViewAndMarkedForAMoment() async throws {
        let workspace = try await makeWorkspace()
        // The lowest line of the page, which the view does not reach from the page's top.
        let lowRegion = try XCTUnwrap(PDFLinkPlace(pageNumber: 2, region: CGRect(x: 40, y: 56, width: 200, height: 18)))
        let opened = try await followedSession("Lecture 1.pdf#" + lowRegion.fragment, in: workspace)

        let view = GraphiteMacPDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 260))
        view.document = opened.session.document
        view.autoScales = true
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = view
        opened.session.use(opened.viewer)
        view.go(to: try XCTUnwrap(opened.session.document.page(at: 1)))
        view.layoutSubtreeIfNeeded()
        let clock = ManualClock()
        view.linkedPlacePresenter = PDFLinkedPlacePresenter(view: view, clock: clock)
        opened.viewer.view = view
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        for _ in 0..<5 { await Task.yield() }

        XCTAssertNil(opened.viewer.linkedPlaceRequest)
        let page = try XCTUnwrap(opened.session.document.page(at: 1))
        let shownFrame = view.convert(try XCTUnwrap(lowRegion.region), from: page)
        XCTAssertTrue(view.bounds.contains(shownFrame), "\(shownFrame) is inside \(view.bounds).")
        let mark = try XCTUnwrap(view.linkedPlacePresenter?.markViews.first)
        let markFrame = view.convert(mark.bounds, from: mark)
        XCTAssertTrue(markFrame.insetBy(dx: -1, dy: -1).contains(shownFrame), "\(markFrame) covers \(shownFrame).")
        XCTAssertNil(mark.hitTest(NSPoint(x: mark.frame.midX, y: mark.frame.midY)), "Clicks reach the page under it.")
        XCTAssertEqual(page.annotations.count, 1, "The mark is a view, not an annotation.")

        try await waitUntil("the mark waits out its time") { clock.pendingSleepCount == 1 }
        clock.advance(by: .seconds(PDFLinkedPlacePresenter.markDuration))
        try await waitUntil("the mark is gone") { view.linkedPlacePresenter?.markViews.isEmpty == true }
        XCTAssertNil(mark.superview)
    }

    /// A PDF already on screen in another tab shows the place in the view it has.
    func testALinkToAPDFOpenInAnotherTabShowsThePlaceThere() async throws {
        let workspace = try await makeWorkspace()
        let pdfTab = try await followedSession("Lecture 1.pdf", in: workspace)
        let view = GraphiteMacPDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 260))
        view.document = pdfTab.session.document
        view.autoScales = true
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = view
        pdfTab.session.use(pdfTab.viewer)
        view.layoutSubtreeIfNeeded()
        view.linkedPlacePresenter = PDFLinkedPlacePresenter(view: view, clock: ManualClock())
        pdfTab.viewer.view = view
        await workspace.open(notes, placement: .newTab)
        XCTAssertNotNil(workspace.markdownSession, "The note is in front.")

        let lowRegion = try XCTUnwrap(PDFLinkPlace(pageNumber: 2, region: CGRect(x: 40, y: 56, width: 200, height: 18)))
        let followed = try await followedSession("Lecture 1.pdf#" + lowRegion.fragment, in: workspace)
        XCTAssertTrue(followed.session === pdfTab.session, "The PDF is not opened a second time.")
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        for _ in 0..<5 { await Task.yield() }
        XCTAssertNil(followed.viewer.linkedPlaceRequest)
        let page = try XCTUnwrap(pdfTab.session.document.page(at: 1))
        let shownFrame = view.convert(try XCTUnwrap(lowRegion.region), from: page)
        XCTAssertTrue(view.bounds.contains(shownFrame), "\(shownFrame) is inside \(view.bounds).")
        XCTAssertEqual(view.linkedPlacePresenter?.markViews.isEmpty, false, "The place is marked.")
    }

    /// The part of a page in an open note follows what Graphite saves to the PDF, as beside the PDF in a split.
    func testAnEmbeddedPartFollowsWhatGraphiteSavesToThePDF() async throws {
        let workspace = try await makeWorkspace()
        workspace.monitor?.stop() // Only what Graphite counts itself: macOS may report the PDF made for the test this late.
        let location = vault.location(of: lecture.rawValue)
        let embed = PDFEmbed(path: lecture, location: location, options: PDFEmbedOptions(fragment: "page=2&rect=30,270,300,320"), fileVersion: 0,
                             openInPane: { _ in }, follow: { _ in })
            .environment(\.embeddedFileChanges, workspace.embeddedFileChanges)
        let hostingView = NSHostingView(rootView: embed.frame(width: 500, height: 300))
        hostingView.frame = CGRect(x: 0, y: 0, width: 500, height: 300)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.close() }
        func shownYellow() -> Double {
            guard let bitmap = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else { return -1 }
            hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
            return bitmap.cgImage.map(yellowFraction) ?? -1
        }
        try await waitUntil("the highlight is shown in the note") { shownYellow() > 0.01 }

        let session = try await workspace.openPDFSession(at: location, password: nil)
        let page = try XCTUnwrap(session.document.page(at: HighlightedLecturePDF.highlightedPageIndex))
        try session.removeMarkup(try XCTUnwrap(page.annotations.first), on: page)
        try await session.save()
        try await waitUntil("the part is drawn again without the highlight") { shownYellow() == 0 }
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(of: lecture), 0, "A whole PDF in a note does not check its file again.")
    }
    #endif

    // MARK: Embedding

    private func drawnPicture(_ fragment: String) async throws -> PDFRegionPicture? {
        await pictures.picture(of: try XCTUnwrap(PDFLinkPlace(fragment: fragment)), inFileAt: vault.location(of: lecture.rawValue))
    }

    func testAnEmbeddedHighlightLinkShowsThePartOfThePageAroundIt() async throws {
        let workspace = try await makeWorkspace()
        let link = try await highlightLink(in: workspace)
        let fragment = try XCTUnwrap(try target(of: link).split(separator: "#").last.map(String.init))
        let shownPicture = try await drawnPicture(fragment)
        let picture = try XCTUnwrap(shownPicture)
        XCTAssertLessThan(picture.size.height, 100, "Not the whole page.")
        XCTAssertEqual(picture.shownPageWidth, HighlightedLecturePDF.pageSize.width)
        XCTAssertTrue(picture.text.contains(HighlightedLecturePDF.highlightedText), picture.text)
        XCTAssertGreaterThan(yellowFraction(of: picture.image), 0.1, "The highlight is drawn.")
        attach(picture.image, named: "Embedded highlight")
    }

    func testAPlaceNoLongerThereHasNoPicture() async throws {
        let missingPage = try await drawnPicture("page=9&rect=10,10,50,50")
        XCTAssertNil(missingPage)
        let missingAnnotation = try await drawnPicture("page=2&annotation=9999R")
        XCTAssertNil(missingAnnotation, "The embed shows the PDF at its page then.")
    }

    func testThePictureIsDrawnAgainWhenTheFileChanges() async throws {
        let fragment = "page=2&rect=30,270,300,320"
        let firstPicture = try await drawnPicture(fragment)
        XCTAssertGreaterThan(yellowFraction(of: try XCTUnwrap(firstPicture).image), 0.05)
        let document = try XCTUnwrap(HighlightedLecturePDF.document())
        let page = try XCTUnwrap(document.page(at: 1))
        page.removeAnnotation(try XCTUnwrap(page.annotations.first))
        let location = try vault.writeFile(lecture.rawValue, data: try XCTUnwrap(document.dataRepresentation()))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: location.path)
        let secondPicture = try await drawnPicture(fragment)
        XCTAssertEqual(yellowFraction(of: try XCTUnwrap(secondPicture).image), 0)
    }

    func testAPartIsShownAtItsPagesScaleAndAtLeastAtItsOwnSize() {
        let layout = PDFRegionPictureLayout(partSize: CGSize(width: 200, height: 50), pageWidth: 600)
        XCTAssertEqual(layout.shownSize(columnWidth: 900), CGSize(width: 300, height: 75), "The page at the column's width.")
        XCTAssertEqual(layout.shownSize(columnWidth: 320), CGSize(width: 200, height: 50), "A phone's column would shrink the text.")
        XCTAssertEqual(layout.shownSize(columnWidth: 100), CGSize(width: 100, height: 25), "Never wider than the column.")
    }

    // MARK: Printing

    func testANotesPDFPrintsThePartOfThePageAndHidesNoOtherTextInIt() async throws {
        let workspace = try await makeWorkspace()
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("print.sqlite"))
        _ = try await index.reconcile(root: vault.root)
        let link = "[[\(try target(of: try await highlightLink(in: workspace)))]]"
        let source = NotePDFSource(text: "Before.\n\n!\(link)\n\nAfter.\n", path: notes,
                                   vault: try XCTUnwrap(ReadingVault(vault.root, index, store: VaultStore(root: vault.root))),
                                   readingConfiguration: ReadingConfiguration(), title: "Notes",
                                   appearance: NotePDFAppearance(typography: .standard, codeColorTheme: .obsidian, accent: .blue))
        let printed = try await NotePDFRenderer(source: source, options: NotePDFOptions()).render { _ in }
        let document = try XCTUnwrap(PDFDocument(data: printed.data))
        XCTAssertEqual(document.pageCount, 1, "The whole page of the lecture would not fit under the text.")
        let page = try XCTUnwrap(document.page(at: 0))
        let text = page.string ?? ""
        XCTAssertTrue(text.contains("After."), text)
        XCTAssertFalse(text.contains("another remark"), "None of the lecture's other text is hidden in the note's PDF: \(text)")
        let textBefore = try XCTUnwrap(HighlightedLecturePDF.bounds(of: "Before.", on: page))
        let textAfter = try XCTUnwrap(HighlightedLecturePDF.bounds(of: "After.", on: page))
        // The lecture's page is one and a half times as tall as it is wide; the part of it is a few lines.
        XCTAssertLessThan(textBefore.minY - textAfter.minY, 200)
        let picture = try XCTUnwrap(PDFPagePictures.picture(of: page))
        XCTAssertGreaterThan(yellowFraction(of: picture), 0.001, "The highlight is printed.")
        attach(picture, named: "Printed highlight")
    }

    /// In a callout or an embedded note the whole page was printed, with everything else on it.
    func testAPartOfAPageInACalloutIsPrintedAsThePart() async throws {
        let place = try XCTUnwrap(PDFLinkPlace(fragment: "page=2&rect=30,270,300,320"))
        let embed = RenderedBlock.pdf(id: 1, path: lecture, location: vault.location(of: lecture.rawValue), options: PDFEmbedOptions(fragment: place.fragment))
        let callout = RenderedBlock.callout(id: 0, type: "quote", title: "", folding: .notFoldable, body: [embed])
        let layoutWidth: CGFloat = 800
        let embeds = await PrintedNestedEmbeds.inside(callout, layoutWidth: layoutWidth)
        let key = PrintedNestedEmbeds.key(forPDFAt: vault.location(of: lecture.rawValue), options: PDFEmbedOptions(fragment: place.fragment))
        let picture = try XCTUnwrap(embeds.pictures[key])
        XCTAssertGreaterThan(picture.aspectRatio, 2, "The few lines of the part, not the page, which is taller than wide.")
        let shownPart = try await drawnPicture(place.fragment)
        let part = try XCTUnwrap(shownPart)
        XCTAssertEqual(try XCTUnwrap(embeds.partSizes[key]).width, Double(part.size.width * layoutWidth / part.shownPageWidth), accuracy: 0.01)
    }

    // MARK: Helpers

    /// The share of pixels with much red and green and little blue.
    private func yellowFraction(of image: CGImage) -> Double {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard didDraw, !pixels.isEmpty else { return 0 }
        let yellowCount = stride(from: 0, to: pixels.count, by: 4).count { offset in pixels[offset] > 180 && pixels[offset + 1] > 150 && pixels[offset + 2] < 170 }
        return Double(yellowCount) / Double(image.width * image.height)
    }

    private func attach(_ image: CGImage, named name: String) {
        #if canImport(UIKit)
        let attachment = XCTAttachment(image: UIImage(cgImage: image))
        #else
        let attachment = XCTAttachment(image: NSImage(cgImage: image, size: .zero))
        #endif
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
