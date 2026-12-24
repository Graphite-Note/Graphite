/**
 * File: SameFileOnBothSidesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A note or PDF on both sides of a split: one open document, each side at a place of its own, and which
 *              tab opening a file goes to.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

#if os(macOS)
import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The same file on both sides of a split (Docs/Same-file-on-both-sides-todo.md): two pages of one PDF side by side.
@MainActor
final class SameFileOnBothSidesTests: XCTestCase {
    private var lecture: VaultPath!
    private var notes: VaultPath!
    private var picture: VaultPath!
    private var vault: URL!

    private func makeWorkspace(lecturePageCount: Int = 12) async throws -> WorkspaceModel {
        lecture = try VaultPath("Lecture.pdf")
        notes = try VaultPath("Notes.md")
        picture = try VaultPath("Picture.png")
        let device = try IsolatedWorkspaceDevice.make(for: self)
        vault = try TemporaryVault.make(prefix: "SameFileOnBothSides", files: ["Notes.md": "# Notes\n\nFirst line.\n"], for: self).root
        try writePDF(pageCount: lecturePageCount, to: vault.appendingPathComponent(lecture.rawValue))
        try writePicture(to: vault.appendingPathComponent(picture.rawValue))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return workspace
    }

    private func writePDF(pageCount: Int, to location: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for pageIndex in 0..<pageCount {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 40 + pageIndex, y: 40, width: 20, height: 20))
            context.endPDFPage()
        }
        context.closePDF()
    }

    private func writePicture(to location: URL) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    /// The tab an open went to; XCTUnwrap's autoclosure cannot await.
    private func opened(_ tabID: UUID?, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
        try XCTUnwrap(tabID, "The file opened in a tab.", file: file, line: line)
    }

    /// The tab of each side that shows `path`, left first.
    private func tabsShowing(_ path: VaultPath, in workspace: WorkspaceModel) -> [UUID] {
        workspace.layout.groups.compactMap { group in workspace.layout.tabID(showing: path, inGroup: group.id) }
    }

    /// Split Right on a PDF shows it on the new side: the same session, each side its own viewer.
    func testSplitRightShowsThePDFOnTheNewSideAsOneSession() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(lecture)
        workspace.splitRight()

        let tabs = tabsShowing(lecture, in: workspace)
        XCTAssertEqual(tabs.count, 2, "Both sides show the PDF.")
        await workspace.loadDocumentIfNeeded(for: tabs[1])
        let left = workspace.document(for: tabs[0])
        let right = workspace.document(for: tabs[1])
        let session = try XCTUnwrap(left.pdfSession)
        XCTAssertTrue(right.pdfSession === session, "The second side shares the open PDF instead of reading the file again.")
        XCTAssertEqual(workspace.openPDFSessions.count, 1)
        XCTAssertFalse(left.pdfViewer === right.pdfViewer)
    }

    /// A split restored at launch with the PDF on both sides loads both tabs at once: each read the file before the
    /// other had a session, so each side had a session of its own, saving over the other's and sharing no edits.
    func testBothSidesLoadingThePDFAtOnceShareOneSession() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(lecture)
        workspace.splitRight()
        let tabs = tabsShowing(lecture, in: workspace)
        XCTAssertEqual(tabs.count, 2, "Both sides show the PDF.")
        // As at launch: the layout is there, and neither tab has opened its file yet.
        workspace.removeTabDocuments(tabs)

        async let leftLoaded: Void = workspace.loadDocumentIfNeeded(for: tabs[0])
        async let rightLoaded: Void = workspace.loadDocumentIfNeeded(for: tabs[1])
        _ = await (leftLoaded, rightLoaded)

        let session = try XCTUnwrap(workspace.document(for: tabs[0]).pdfSession)
        XCTAssertTrue(workspace.document(for: tabs[1]).pdfSession === session, "Both sides show one session of the PDF.")
        XCTAssertEqual(workspace.openPDFSessions.count, 1)
        XCTAssertFalse(workspace.document(for: tabs[0]).pdfViewer === workspace.document(for: tabs[1]).pdfViewer)
    }

    /// Pages turned, added, moved or removed on one side are laid out on the other too. PDFKit tells only the view given
    /// the document last, so the other side kept every page where it was and drew an old page in a new one's place.
    func testPageChangesAreLaidOutOnBothSides() async throws {
        let workspace = try await makeWorkspace(lecturePageCount: 5)
        await workspace.open(lecture)
        workspace.splitRight()
        let tabs = tabsShowing(lecture, in: workspace)
        await workspace.loadDocumentIfNeeded(for: tabs[1])
        let left = workspace.document(for: tabs[0])
        let right = workspace.document(for: tabs[1])
        let session = try XCTUnwrap(left.pdfSession)
        session.go(to: 0, in: left.pdfViewer)
        session.go(to: 3, in: right.pdfViewer)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let leftView = PDFView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        let rightView = PDFView(frame: NSRect(x: 400, y: 0, width: 400, height: 600))
        for view in [leftView, rightView] {
            view.autoScales = false
            view.scaleFactor = 0.5
            window.contentView?.addSubview(view)
            view.document = session.document
        }
        left.pdfViewer.view = leftView
        right.pdfViewer.view = rightView
        /// Each page's size as `view` lays it out, and the height of all of them.
        func layout(of view: PDFView) -> (pageSizes: [CGSize], height: CGFloat) {
            view.layoutSubtreeIfNeeded()
            let pageSizes = (0..<session.document.pageCount).compactMap(session.document.page(at:)).map { page in
                view.convert(page.bounds(for: view.displayBox), from: page).size
            }
            return (pageSizes, view.documentView?.frame.height ?? 0)
        }
        let heightBefore = layout(of: leftView).height

        try session.rotatePages([2], clockwise: true)
        try session.duplicatePages([2])
        let leftLayout = layout(of: leftView)
        let rightLayout = layout(of: rightView)
        XCTAssertEqual(leftLayout.pageSizes, rightLayout.pageSizes, "Both sides lay out the six pages alike.")
        XCTAssertEqual(leftLayout.height, rightLayout.height, accuracy: 0.5)
        XCTAssertGreaterThan(leftLayout.height, heightBefore, "The left side shows the page added on the right.")
        XCTAssertGreaterThan(leftLayout.pageSizes[3].width, leftLayout.pageSizes[3].height, "The added copy of the turned page lies on its side.")

        try await session.deletePages(at: [3, 4])
        XCTAssertEqual(layout(of: leftView).height, layout(of: rightView).height, accuracy: 0.5, "Both sides lay out the four pages left.")
    }

    /// A page deleted, moved or added on one side leaves the other side's pages: PDFKit kept one view's page views on
    /// the pages as they were, which drew a deleted page and pages in their old order, until the view was given the
    /// document again. Each side also stays at the page it showed.
    func testBothSidesDrawThePagesAfterPagesAreDeletedMovedOrAdded() async throws {
        let workspace = try await makeWorkspace(lecturePageCount: 6)
        await workspace.open(lecture)
        workspace.splitRight()
        let tabs = tabsShowing(lecture, in: workspace)
        await workspace.loadDocumentIfNeeded(for: tabs[1])
        let left = workspace.document(for: tabs[0])
        let right = workspace.document(for: tabs[1])
        let session = try XCTUnwrap(left.pdfSession)
        session.go(to: 0, in: left.pdfViewer)
        session.go(to: 4, in: right.pdfViewer)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let leftView = PDFView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        let rightView = PDFView(frame: NSRect(x: 400, y: 0, width: 400, height: 600))
        for view in [leftView, rightView] {
            view.autoScales = false
            view.scaleFactor = 0.5
            window.contentView?.addSubview(view)
            view.document = session.document
        }
        left.pdfViewer.view = leftView
        right.pdfViewer.view = rightView
        let pages = (0..<6).compactMap(session.document.page(at:))
        rightView.go(to: pages[4])
        /// The pages `view` draws, top to bottom: PDFKit's page views (made for the pages on screen and near it), read by
        /// key as they are not public.
        func pagesDrawn(by view: PDFView) -> [PDFPage] {
            // PDFKit makes its page views as it lays the document out; laying it out again keeps the ones it has.
            view.layoutDocumentView()
            view.layoutSubtreeIfNeeded()
            return (view.documentView?.subviews ?? []).sorted { $0.frame.minY < $1.frame.minY }.compactMap { pageView in
                pageView.responds(to: NSSelectorFromString("page")) ? pageView.value(forKey: "page") as? PDFPage : nil
            }
        }
        /// Whether `view` draws pages of the PDF as it is now, one after the other in its order.
        func drawsThePagesInOrder(_ view: PDFView) -> Bool {
            let pageIndices = pagesDrawn(by: view).map(session.document.index(for:))
            guard let firstPageIndex = pageIndices.first, firstPageIndex != NSNotFound else { return false }
            return pageIndices == Array(firstPageIndex..<firstPageIndex + pageIndices.count)
        }
        XCTAssertFalse(pagesDrawn(by: leftView).isEmpty, "PDFKit's page views name the pages they draw.")
        XCTAssertEqual(rightView.currentPage, pages[4])

        try await session.deletePages(at: [0])
        XCTAssertTrue(drawsThePagesInOrder(leftView), "The left side no longer draws the page deleted.")
        XCTAssertTrue(drawsThePagesInOrder(rightView))
        XCTAssertEqual(rightView.currentPage, pages[4], "The right side stays at the page it showed.")
        try session.movePage(from: 0, to: 2)
        XCTAssertTrue(drawsThePagesInOrder(leftView), "The left side draws the pages in their new order.")
        XCTAssertTrue(drawsThePagesInOrder(rightView))
        try session.duplicatePages([1])
        XCTAssertTrue(drawsThePagesInOrder(leftView), "The left side draws the page added.")
        XCTAssertTrue(drawsThePagesInOrder(rightView))
        XCTAssertTrue(session.undoManager.canUndo)
        session.undoManager.undo()
        XCTAssertTrue(drawsThePagesInOrder(leftView), "Undo shows on both sides.")
        XCTAssertTrue(drawsThePagesInOrder(rightView))
    }

    /// Each side keeps its own page: going to a page on one side leaves the other where it was, and what each side
    /// remembers is its own place.
    func testEachSideKeepsItsOwnPage() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(lecture)
        workspace.splitRight()
        let tabs = tabsShowing(lecture, in: workspace)
        await workspace.loadDocumentIfNeeded(for: tabs[1])
        let left = workspace.document(for: tabs[0])
        let right = workspace.document(for: tabs[1])
        let session = try XCTUnwrap(left.pdfSession)

        session.go(to: 2, in: left.pdfViewer)
        session.go(to: 9, in: right.pdfViewer)
        XCTAssertEqual(left.pdfViewer.pageIndex, 2)
        XCTAssertEqual(right.pdfViewer.pageIndex, 9)
        XCTAssertEqual(left.pdfPageIndex, 2)
        XCTAssertEqual(right.pdfPageIndex, 9)
        XCTAssertEqual(session.currentPageIndex, 9, "The side used last is the session's page.")
        session.use(left.pdfViewer)
        XCTAssertEqual(session.currentPageIndex, 2)
        XCTAssertEqual(left.pdfPlaceToRemember?.pageIndex, 2)
        XCTAssertEqual(right.pdfPlaceToRemember?.pageIndex, 9)
        // Remembered for the next opening, the PDF keeps the place of the side used last, whichever order the tabs are in.
        workspace.rememberPlacesOfOpenDocuments()
        XCTAssertEqual(workspace.rememberedPlace(ofPDFAt: lecture, pageCount: 12)?.pageIndex, 2)
        session.use(right.pdfViewer)
        workspace.rememberPlaces(of: [right, left])
        XCTAssertEqual(workspace.rememberedPlace(ofPDFAt: lecture, pageCount: 12)?.pageIndex, 9)
        session.use(left.pdfViewer)

        // PDFKit's own page, as each view reports it, goes to that view's side.
        let leftView = PDFView()
        let rightView = PDFView()
        left.pdfViewer.view = leftView
        right.pdfViewer.view = rightView
        session.setCurrentPageIndex(5, shownBy: rightView)
        XCTAssertEqual(right.pdfViewer.pageIndex, 5)
        XCTAssertEqual(left.pdfViewer.pageIndex, 2)
    }

    /// Opening the PDF to the right at a page, as a link with `#page=10` opened beside it, shows that page there and
    /// leaves the first side where it was.
    func testOpeningToTheRightAtAPageLeavesTheFirstSideWhereItIs() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(lecture))
        let left = workspace.document(for: leftTab)
        let session = try XCTUnwrap(left.pdfSession)
        session.go(to: 3, in: left.pdfViewer)

        let rightTab = try opened(await workspace.open(lecture, placement: .otherGroup, pdfPageIndex: 9))
        XCTAssertNotEqual(rightTab, leftTab)
        let right = workspace.document(for: rightTab)
        XCTAssertTrue(right.pdfSession === session)
        XCTAssertEqual(right.pdfViewer.pageIndex, 9)
        XCTAssertEqual(left.pdfViewer.pageIndex, 3)

        // Asked for on the right again, from the left, it goes to the right side's tab, at the page asked for.
        workspace.activateTab(leftTab)
        let rightAgain = await workspace.open(lecture, placement: .otherGroup, pdfPageIndex: 6)
        XCTAssertEqual(rightAgain, rightTab)
        XCTAssertEqual(right.pdfViewer.pageIndex, 6)
        XCTAssertEqual(left.pdfViewer.pageIndex, 3)
        XCTAssertEqual(tabsShowing(lecture, in: workspace).count, 2)
    }

    /// HUNT-579: a bookmark of a PDF's page, which Obsidian makes of a dragged `[[Lecture.pdf#page=10]]`, opens that page.
    func testABookmarkOfAPageOpensThePDFAtThatPage() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(Bookmark.file(lecture, subpath: "#page=10"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection, lecture)
        XCTAssertEqual(workspace.activeDocument.pdfPageIndex, 9)
        XCTAssertNil(workspace.activeDocument.headingScrollRequest, "The page is no heading.")
        await workspace.open(Bookmark.file(lecture, subpath: "#page=3"))
        XCTAssertEqual(workspace.activeDocument.pdfPageIndex, 2, "The same PDF, already open, goes to the other page.")
    }

    /// A link's tap, and a choice into a tab that shows another file, still go to the side that shows the file; an empty
    /// tab takes it.
    func testALinkGoesToTheSideThatShowsTheFileAndAnEmptyTabTakesIt() async throws {
        let workspace = try await makeWorkspace()
        let notesTab = try opened(await workspace.open(notes))
        let lectureTab = try opened(await workspace.open(lecture, placement: .otherGroup))
        workspace.activateTab(notesTab)

        let linked = await workspace.open(lecture, placement: .currentTab, takesFocus: false)
        XCTAssertEqual(linked, lectureTab, "A link shows the PDF where it is open.")
        XCTAssertEqual(workspace.layout.tab(withID: notesTab)?.path, notes, "The note stays.")
        workspace.activateTab(notesTab)
        let chosen = await workspace.open(lecture)
        XCTAssertEqual(chosen, lectureTab, "Chosen from a tab that shows a note, it goes to the side that has it.")

        workspace.activateTab(notesTab)
        workspace.openNewTab()
        let emptyTab = workspace.layout.activeTab.id
        let opened = await workspace.open(lecture)
        XCTAssertEqual(opened, emptyTab, "An empty tab takes the PDF.")
        XCTAssertEqual(tabsShowing(lecture, in: workspace).count, 2)
        XCTAssertTrue(workspace.document(for: emptyTab).pdfSession === workspace.document(for: lectureTab).pdfSession)
    }

    /// Back and Forward in a tab show its own earlier file there, though the other side shows that file too.
    func testGoingBackShowsTheTabsEarlierFileThoughTheOtherSideShowsIt() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(notes))
        await workspace.open(lecture, placement: .currentTab)
        XCTAssertEqual(workspace.layout.tab(withID: leftTab)?.path, lecture)
        let rightTab = try opened(await workspace.open(notes, placement: .otherGroup))
        workspace.activateTab(leftTab)

        await workspace.goBack()
        XCTAssertEqual(workspace.layout.tab(withID: leftTab)?.path, notes, "Back shows the note in the tab it was in.")
        XCTAssertEqual(workspace.layout.tab(withID: rightTab)?.path, notes)
        XCTAssertEqual(tabsShowing(notes, in: workspace), [leftTab, rightTab])
        await workspace.goForward()
        XCTAssertEqual(workspace.layout.tab(withID: leftTab)?.path, lecture)
    }

    /// HUNT-569: a PDF replaced in its tab by a note is shown again as it was, and a link to one of its pages then opened
    /// it where it was left instead of at that page.
    func testALinkToAPageOfThePDFTheTabShowedBeforeOpensThatPage() async throws {
        let workspace = try await makeWorkspace()
        let tab = try opened(await workspace.open(lecture))
        let document = workspace.document(for: tab)
        let session = try XCTUnwrap(document.pdfSession)
        session.go(to: 3, in: document.pdfViewer)
        await workspace.open(notes, placement: .currentTab)
        XCTAssertNil(document.pdfSession)

        await workspace.open(lecture, placement: .currentTab, pdfPageIndex: 8)
        XCTAssertTrue(document.pdfSession === session, "The PDF is shown again, not read again.")
        XCTAssertEqual(document.pdfPageIndex, 8)
        XCTAssertNil(document.pdfViewer.keptPlace, "At the top of the page asked for.")
    }

    /// HUNT-569: Back to a PDF from another PDF opened in the same tab showed it at the other one's page.
    func testBackFromAnotherPDFShowsThePDFAtItsOwnPlaceAndZoom() async throws {
        let workspace = try await makeWorkspace()
        let exercises = try VaultPath("Exercises.pdf")
        try writePDF(pageCount: 4, to: vault.appendingPathComponent(exercises.rawValue))
        let tab = try opened(await workspace.open(lecture))
        let document = workspace.document(for: tab)
        let viewer = document.pdfViewer
        let session = try XCTUnwrap(document.pdfSession)
        // The tab's view, as its pane makes it (`GraphitePDFView.makeCoordinator`).
        session.use(viewer)
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.document = session.document
        view.autoScales = false
        view.scaleFactor = 0.42
        viewer.view = view
        viewer.livePlace = { PDFPagePlace(pageIndex: 7, fractionFromTop: 0.5) }

        await workspace.open(exercises, placement: .currentTab)
        let otherSession = try XCTUnwrap(document.pdfSession)
        XCTAssertFalse(otherSession === session)
        otherSession.go(to: 2, in: viewer)
        XCTAssertTrue(viewer.shownSession === otherSession)

        await workspace.goBack()
        XCTAssertTrue(document.pdfSession === session, "The PDF is shown again, not read again.")
        XCTAssertTrue(viewer.shownSession === session)
        XCTAssertEqual(document.pdfPageIndex, 7)
        XCTAssertEqual(viewer.keptPlace, PDFPagePlace(pageIndex: 7, fractionFromTop: 0.5))
        XCTAssertEqual(viewer.keptZoom, PDFViewZoom(scaleFactor: 0.42, fitsWidth: false))

        // A link to one of its pages, from the other PDF, goes there.
        await workspace.goForward()
        try XCTUnwrap(document.pdfSession).go(to: 2, in: viewer)
        await workspace.open(lecture, placement: .currentTab, pdfPageIndex: 9)
        XCTAssertTrue(document.pdfSession === session)
        XCTAssertEqual(document.pdfPageIndex, 9)
        XCTAssertNil(viewer.keptPlace)
    }

    /// HUNT-569: the Mac's view of a PDF goes as its tab is hidden, and the next one fitted the width again. A view that
    /// goes after another PDF opened in its tab leaves that PDF's place alone.
    func testAMacPDFViewLeavesItsZoomToTheNextOneAndNothingToAnotherPDF() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(lecture)
        let viewer = workspace.activeDocument.pdfViewer
        let session = try XCTUnwrap(workspace.pdfSession)
        session.use(viewer)
        let view = GraphiteMacPDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.document = session.document
        view.autoScales = false
        view.scaleFactor = 0.42
        viewer.view = view
        let coordinator = GraphitePDFView.Coordinator(viewer: viewer)
        coordinator.session = session

        GraphitePDFView.dismantleNSView(view, coordinator: coordinator)
        XCTAssertEqual(viewer.takeKeptZoom(), PDFViewZoom(scaleFactor: 0.42, fitsWidth: false))

        let otherLocation = vault.appendingPathComponent("Exercises.pdf")
        try writePDF(pageCount: 4, to: otherLocation)
        let otherSession = try await PDFSession.open(otherLocation)
        otherSession.prepare(viewer, at: PDFPagePlace(pageIndex: 2, fractionFromTop: 0.25))
        GraphitePDFView.dismantleNSView(view, coordinator: coordinator)
        XCTAssertEqual(viewer.keptPlace, PDFPagePlace(pageIndex: 2, fractionFromTop: 0.25))
        XCTAssertNil(viewer.keptZoom)
    }

    /// Each time the PDF was read again, as after a change in another window, its pages stood a point higher.
    func testAPDFShownAgainAtItsPlaceStaysThere() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(lecture)
        let view = GraphiteMacPDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        view.document = try XCTUnwrap(workspace.pdfSession).document
        let zoom = PDFViewZoom(scaleFactor: 0.8, fitsWidth: false)
        view.comeBack(to: PDFPagePlace(pageIndex: 7, fractionFromTop: 0.25), orTopOfPage: nil, zoom: zoom)
        view.layout()
        for _ in 0..<10 {
            view.comeBack(to: try XCTUnwrap(view.pagePlace), orTopOfPage: nil, zoom: zoom)
            view.layout()
        }
        let place = try XCTUnwrap(view.pagePlace)
        XCTAssertEqual(place.pageIndex, 7)
        XCTAssertEqual(place.fractionFromTop, 0.25, accuracy: 0.002, "A point is 0.0016 of the page.")
    }

    /// A note on both sides is one text: typing on one side shows on the other.
    func testANoteOnBothSidesIsOneText() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(notes)
        workspace.splitRight()
        let tabs = tabsShowing(notes, in: workspace)
        XCTAssertEqual(tabs.count, 2)
        await workspace.loadDocumentIfNeeded(for: tabs[1])
        let left = try XCTUnwrap(workspace.document(for: tabs[0]).markdownSession)
        let right = try XCTUnwrap(workspace.document(for: tabs[1]).markdownSession)

        left.text += "Typed on the left.\n"
        XCTAssertEqual(right.text, left.text)
        right.text += "Typed on the right.\n"
        XCTAssertEqual(left.text, right.text)
        try await workspace.saveOpenDocuments()
        let saved = try String(contentsOf: vault.appendingPathComponent(notes.rawValue), encoding: .utf8)
        XCTAssertTrue(saved.hasSuffix("Typed on the left.\nTyped on the right.\n"), saved)
    }

    /// Each side has a cursor of its own. A picture pasted on one went to the other's cursor, whichever was found first, and
    /// one chosen as the cover was refused as if the note were closed.
    func testAPicturePutInOnOneSideGoesToThatSidesPlace() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(notes)
        workspace.splitRight()
        for (tabID, name) in zip(tabsShowing(notes, in: workspace), ["Left", "Right"]) {
            await workspace.loadDocumentIfNeeded(for: tabID)
            let side = try XCTUnwrap(workspace.document(for: tabID).markdownSession)
            let endOfTitle = NSMaxRange((side.text as NSString).range(of: "# Notes"))

            await workspace.insertEmbed("![[\(name).png]]", of: picture, into: side, at: NSRange(location: endOfTitle, length: 0), chosenIn: side.text)

            XCTAssertTrue(side.text.contains("# Notes\n![[\(name).png]]"), side.text)
            workspace.usePicture(picture, for: side)
            XCTAssertNil(workspace.errorMessage)
        }
        workspace.focusGroup(workspace.layout.groups[0].id)
        XCTAssertTrue(workspace.openMarkdownSession(at: notes) === workspace.markdownSession, "What names no side goes to the one in front.")
        workspace.focusGroup(workspace.layout.groups[1].id)
        XCTAssertTrue(workspace.openMarkdownSession(at: notes) === workspace.markdownSession)
    }

    /// A note has one place to open at: that of the side worked in last, and not of whichever side was found last.
    func testANoteOnBothSidesIsRememberedAtThePlaceOfTheSideInFront() async throws {
        let workspace = try await makeWorkspace()
        await workspace.open(notes)
        workspace.splitRight()
        for (index, tabID) in tabsShowing(notes, in: workspace).enumerated() {
            await workspace.loadDocumentIfNeeded(for: tabID)
            workspace.document(for: tabID).markdownSession?.selection = NSRange(location: index + 1, length: 0)
        }
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        for (index, group) in workspace.layout.groups.enumerated() {
            workspace.focusGroup(group.id)
            workspace.rememberPlacesOfOpenDocuments()

            let place = workspace.processServices.documentPlaceStore.memory(forVault: vaultIdentifier).place(of: notes)
            guard case .note(let notePlace) = place else { return XCTFail("The note's place is remembered.") }
            XCTAssertEqual(notePlace.selectionLocation, index + 1)
        }
    }

    /// A picture keeps one tab per window: asked for on the other side, it goes to the side that shows it, and Split
    /// Right from it opens an empty side.
    func testAFileOfAnotherKindKeepsOneTab() async throws {
        let workspace = try await makeWorkspace()
        let pictureTab = try opened(await workspace.open(picture))
        workspace.splitRight()
        XCTAssertNil(workspace.layout.activeTab.path, "The new side is empty.")
        let otherSide = await workspace.open(picture, placement: .currentTab)
        XCTAssertEqual(otherSide, pictureTab)
        XCTAssertEqual(workspace.layout.tabIDs(showing: picture), [pictureTab])
    }

    /// The PDF changed by another app is read again once, and both sides show the new session, each at its page.
    func testAPDFChangedElsewhereIsReadAgainOnBothSides() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(lecture))
        let rightTab = try opened(await workspace.open(lecture, placement: .otherGroup, pdfPageIndex: 7))
        let left = workspace.document(for: leftTab)
        let right = workspace.document(for: rightTab)
        let firstSession = try XCTUnwrap(left.pdfSession)
        firstSession.go(to: 2, in: left.pdfViewer)

        try writePDF(pageCount: 14, to: vault.appendingPathComponent(lecture.rawValue))
        await workspace.checkOpenDocumentsForExternalChanges(limitedTo: [lecture])

        let reloaded = try XCTUnwrap(left.pdfSession)
        XCTAssertFalse(reloaded === firstSession)
        XCTAssertTrue(right.pdfSession === reloaded, "Both sides show the PDF read again, one session.")
        XCTAssertEqual(reloaded.pageCount, 14)
        XCTAssertEqual(left.pdfViewer.pageIndex, 2)
        XCTAssertEqual(right.pdfViewer.pageIndex, 7)
    }

    /// Closing one side's tab leaves the PDF open on the other, which still saves its edits.
    func testClosingOneSideLeavesThePDFOnTheOther() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(lecture))
        let rightTab = try opened(await workspace.open(lecture, placement: .otherGroup))
        let session = try XCTUnwrap(workspace.document(for: rightTab).pdfSession)
        try session.apply(.rotate(page: 0, clockwise: true))

        await workspace.closeTab(rightTab)
        XCTAssertTrue(workspace.document(for: leftTab).pdfSession === session)
        try await workspace.saveOpenDocuments()
        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(PDFDocument(url: vault.appendingPathComponent(lecture.rawValue))?.page(at: 0)?.rotation, 90)
    }

    /// A tab moved to the side that already shows its file takes the place of that side's tab of it.
    func testMovingATabToTheSideThatShowsItsFileLeavesOneTabThere() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(notes))
        await workspace.open(lecture, placement: .newTab)
        _ = try opened(await workspace.open(notes, placement: .otherGroup))
        workspace.moveTabToOtherGroup(leftTab)
        XCTAssertEqual(workspace.layout.tabIDs(showing: notes), [leftTab])
        XCTAssertEqual(workspace.layout.activeTab.id, leftTab)
    }

    /// A card dropped on one of the other side in the tab overview does the same, and the tab in use stays so.
    func testACardDroppedOnTheSideThatShowsItsFileLeavesOneTabThere() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(notes))
        let lectureTab = try opened(await workspace.open(lecture, placement: .newTab))
        let rightTab = try opened(await workspace.open(notes, placement: .otherGroup))
        let pictureTab = try opened(await workspace.open(picture, placement: .newTab))
        workspace.activateTab(lectureTab)
        workspace.tabOverviewActions(dismiss: {}).moveTab(leftTab, pictureTab)
        XCTAssertEqual(workspace.layout.tabIDs(showing: notes), [leftTab])
        XCTAssertNil(workspace.layout.tab(withID: rightTab))
        XCTAssertEqual(workspace.layout.activeTab.id, lectureTab)
        XCTAssertEqual(workspace.layout.groups.last?.activeTabID, pictureTab, "The other side still shows its picture.")
    }

    /// The pinned tab a moved one takes the place of was closed, and its pin with it.
    func testATabThatTakesThePlaceOfAPinnedOneIsPinned() async throws {
        let workspace = try await makeWorkspace()
        let leftTab = try opened(await workspace.open(notes))
        _ = try opened(await workspace.open(lecture, placement: .newTab))
        let rightTab = try opened(await workspace.open(notes, placement: .otherGroup))
        workspace.togglePin(rightTab)
        workspace.moveTabToOtherGroup(leftTab)
        XCTAssertEqual(workspace.layout.tabIDs(showing: notes), [leftTab])
        XCTAssertEqual(workspace.layout.tab(withID: leftTab)?.isPinned, true)
    }
}
#endif
