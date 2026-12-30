/**
 * File: PDFChangedOnAnotherDeviceTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A PDF open here and written on another device: the open PDF takes the pages the other device changed and
 *              keeps the others, their ink and the zoom; a PDF read again whole keeps the zoom.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

#if os(macOS)
import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// Reported 2026-12-16 with one PDF open on the iPad and on the Mac: each save of the device written on made the other
/// read the whole PDF again, so ink on a page nobody touched blinked and a page zoomed out past its width zoomed back in.
@MainActor
final class PDFChangedOnAnotherDeviceTests: XCTestCase {
    private var vault: URL!
    private var otherDevice: URL!
    private var lecture: VaultPath!

    override func setUp() async throws {
        lecture = try VaultPath("Lecture.pdf")
        vault = try TemporaryVault.make(prefix: "PDFChangedOnAnotherDevice", for: self).root
        otherDevice = try TemporaryVault.make(prefix: "PDFChangedOnAnotherDeviceOther", for: self).root
        try writePDF(pageCount: 4, to: vault.appendingPathComponent(lecture.rawValue))
    }

    private func writePDF(pageCount: Int, to location: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for pageIndex in 0..<pageCount {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 40 + 10 * pageIndex, y: 40, width: 20, height: 20))
            context.endPDFPage()
        }
        context.closePDF()
    }

    private func openedWorkspace() async throws -> WorkspaceModel {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(lecture)
        return workspace
    }

    private func stroke(_ name: String, y: CGFloat = 300) -> PortableInkStroke {
        PortableInkStroke(name: name, segments: [[CGPoint(x: 100, y: y), CGPoint(x: 300, y: y + 20)]], width: 3, red: 0, green: 0, blue: 1,
                          alpha: 1, outline: nil)
    }

    private func ink(_ strokes: [PortableInkStroke], onPage pageIndex: Int) -> PDFEdit {
        .updateInk(PDFInkUpdate(pageIndex: pageIndex, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: strokes, editableRecord: nil))
    }

    private func highlight() -> PDFMarkup {
        PDFMarkup(name: UUID().uuidString, kind: .highlight, color: .yellow, lineBounds: [CGRect(x: 40, y: 300, width: 100, height: 14)])
    }

    /// The other device: it reads the file as the vault has it, makes `edits`, saves, and its version reaches the vault,
    /// as iCloud brings it.
    private func writeOnTheOtherDevice(_ edits: [PDFEdit]) async throws {
        let vaultFile = vault.appendingPathComponent(lecture.rawValue)
        let copy = otherDevice.appendingPathComponent(UUID().uuidString + ".pdf")
        try FileManager.default.copyItem(at: vaultFile, to: copy)
        let session = try await PDFSession.open(copy)
        for edit in edits { try session.apply(edit) }
        try await session.save()
        _ = try FileManager.default.replaceItemAt(vaultFile, withItemAt: copy)
    }

    private func names(onPage page: PDFPage?) -> Set<String> {
        Set(page?.annotations.compactMap(\.persistentName) ?? [])
    }

    // MARK: Pages taken one by one

    func testInkWrittenOnAnotherDeviceReplacesOnlyThePageItChanged() async throws {
        let workspace = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        try session.apply(ink([stroke("first")], onPage: 0))
        try await session.save()
        let pagesBefore = (0..<4).compactMap { pageIndex in session.document.page(at: pageIndex) }

        try await writeOnTheOtherDevice([ink([stroke("from the iPad")], onPage: 1)])
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(workspace.pdfSession === session, "The open PDF stays; it is not read again whole.")
        XCTAssertTrue(session.document.page(at: 0) === pagesBefore[0], "The page with ink nobody touched is not replaced, so nothing redraws it.")
        XCTAssertTrue(session.document.page(at: 2) === pagesBefore[2])
        XCTAssertTrue(session.document.page(at: 3) === pagesBefore[3])
        let changedPage = try XCTUnwrap(session.document.page(at: 1))
        XCTAssertFalse(changedPage === pagesBefore[1], "The page written on the other device is taken from its version.")
        XCTAssertTrue(changedPage.document === session.document)
        XCTAssertEqual(session.document.index(for: changedPage), 1)
        XCTAssertEqual(names(onPage: changedPage), ["from the iPad"])
        XCTAssertEqual(names(onPage: session.document.page(at: 0)), ["first"])
        XCTAssertEqual(session.pageCount, 4)
        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertFalse(session.hasExternalConflict)
        let hasChangedSinceTaken = try await session.hasChangedExternally()
        XCTAssertFalse(hasChangedSinceTaken, "The session now edits on the other device's version.")
    }

    /// Text being typed in a box or a note counted as nothing unsaved: the page typed on was replaced, and the text had
    /// nowhere to go (HUNT-491).
    func testTypingUnderWayWhenAnotherDeviceSavesIsKeptAsAConflict() async throws {
        let workspace = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        let pageBefore = try XCTUnwrap(session.document.page(at: 1))
        var hasTyped = true
        let typedBox = highlight()
        session.registerPendingInkRecordWriter(for: self) {
            guard hasTyped else { return }
            hasTyped = false
            do { try session.apply(.addMarkup(page: 1, markup: typedBox)) } catch { XCTFail("\(error)") }
        }
        defer { session.unregisterPendingInkRecordWriter(for: self) }

        try await writeOnTheOtherDevice([ink([stroke("from the iPad")], onPage: 1)])
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(session.document.page(at: 1) === pageBefore, "The page typed on stays.")
        XCTAssertTrue(names(onPage: pageBefore).contains(typedBox.name))
        XCTAssertTrue(session.hasUnsavedChanges)
        XCTAssertTrue(session.hasExternalConflict)
    }

    func testEditsMadeHereAfterTheOtherDevicesInkAreSavedWithIt() async throws {
        let workspace = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        try await writeOnTheOtherDevice([ink([stroke("from the iPad")], onPage: 2)])
        await workspace.checkOpenDocumentsForExternalChanges()
        XCTAssertTrue(workspace.pdfSession === session)

        try session.apply(ink([stroke("on the Mac")], onPage: 0))
        try session.apply(.addMarkup(page: 2, markup: highlight()))
        try await session.save()

        let saved = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent(lecture.rawValue)))
        XCTAssertEqual(names(onPage: saved.page(at: 0)), ["on the Mac"])
        XCTAssertTrue(names(onPage: saved.page(at: 2)).contains("from the iPad"), "The other device's stroke is kept by the next save here.")
        XCTAssertEqual(saved.page(at: 2)?.annotations.filter { annotation in PDFMarkupKind(annotationType: annotation.type) != nil }.count, 1)
    }

    func testAFileWrittenAgainWithNothingChangedReplacesNoPage() async throws {
        let workspace = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        try session.apply(ink([stroke("first")], onPage: 0))
        try await session.save()
        let pageListVersion = session.pageListVersion
        let pagesBefore = (0..<4).compactMap { pageIndex in session.document.page(at: pageIndex) }

        // The other device saves a change and takes it back: the file is written again, with the same pages.
        try await writeOnTheOtherDevice([.rotate(page: 3, clockwise: true), .rotate(page: 3, clockwise: false)])
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(workspace.pdfSession === session)
        XCTAssertEqual((0..<4).compactMap { pageIndex in session.document.page(at: pageIndex) }, pagesBefore)
        XCTAssertEqual(session.pageListVersion, pageListVersion, "No page list redraws.")
        let hasChangedSinceTaken = try await session.hasChangedExternally()
        XCTAssertFalse(hasChangedSinceTaken)
    }

    func testThePageListAndThumbnailsFollowAReplacedPageAndThePagesTextStays() async throws {
        let workspace = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        let pageListVersion = session.pageListVersion
        let pageTextVersion = session.pageTextVersion

        try await writeOnTheOtherDevice([.addMarkup(page: 1, markup: highlight())])
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(workspace.pdfSession === session)
        XCTAssertGreaterThan(session.pageListVersion, pageListVersion, "Page lists read the page at its index again.")
        XCTAssertEqual(session.pageTextVersion, pageTextVersion, "The pages' text did not change.")
    }

    // MARK: Changed in another window

    /// Two windows of the app on one device, each with the PDF in its tab.
    private func sessionsOfTwoWindows() async throws -> (windows: [WorkspaceModel], first: PDFSession, second: PDFSession) {
        let services = try IsolatedWorkspaceDevice.make(for: self).makeServices()
        var windows: [WorkspaceModel] = []
        for _ in 0..<2 {
            let window = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
            try await window.openFolderAsVault(vault)
            await window.open(lecture)
            windows.append(window)
        }
        return (windows, try XCTUnwrap(windows[0].pdfSession), try XCTUnwrap(windows[1].pdfSession))
    }

    private func savedNames(onPage pageIndex: Int) throws -> Set<String> {
        names(onPage: try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent(lecture.rawValue))).page(at: pageIndex))
    }

    /// The second window asked about "another version", though only Graphite had written the PDF (HUNT-1841).
    func testEditsOfTwoWindowsOnDifferentPagesAreBothSavedWithoutAQuestion() async throws {
        let (windows, first, second) = try await sessionsOfTwoWindows()
        try first.apply(ink([stroke("first window")], onPage: 0))
        try second.apply(ink([stroke("second window")], onPage: 2))
        try await first.save()
        await windows[1].checkOpenDocumentsForExternalChanges()

        XCTAssertFalse(second.hasExternalConflict)
        XCTAssertNil(second.errorMessage)
        XCTAssertEqual(names(onPage: second.document.page(at: 0)), ["first window"])
        XCTAssertEqual(names(onPage: second.document.page(at: 2)), ["second window"])
        try await waitUntil("both windows' ink to be in the file") {
            try self.savedNames(onPage: 0) == ["first window"] && self.savedNames(onPage: 2) == ["second window"]
        }

        await windows[0].checkOpenDocumentsForExternalChanges()
        XCTAssertFalse(first.hasExternalConflict)
        XCTAssertEqual(names(onPage: first.document.page(at: 2)), ["second window"])
    }

    /// The save that finds the other window's version before the vault reports it is refused, and made again over it.
    func testASaveRefusedForAnotherWindowsVersionIsMadeAgainOverIt() async throws {
        let (windows, first, second) = try await sessionsOfTwoWindows()
        try first.apply(ink([stroke("first window")], onPage: 0))
        try second.apply(ink([stroke("second window")], onPage: 2))
        try await first.save()
        do { try await second.save() } catch GraphiteError.conflict {} // Refused, or taken in already: the vault may have reported it.

        try await waitUntil("both windows' ink to be in the file") {
            try self.savedNames(onPage: 0) == ["first window"] && self.savedNames(onPage: 2) == ["second window"]
        }
        XCTAssertFalse(second.hasExternalConflict)
        XCTAssertNil(second.errorMessage)
        withExtendedLifetime(windows) {} // Open until here, as the person has them.
    }

    func testAPageChangedInBothWindowsIsAskedAboutAndNothingIsLost() async throws {
        let (windows, first, second) = try await sessionsOfTwoWindows()
        try first.apply(ink([stroke("first window")], onPage: 1))
        try second.apply(ink([stroke("second window")], onPage: 1))
        try await first.save()
        await windows[1].checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(second.hasExternalConflict)
        XCTAssertTrue(second.hasUnsavedChanges)
        XCTAssertEqual(names(onPage: second.document.page(at: 1)), ["second window"])
        XCTAssertEqual(try savedNames(onPage: 1), ["first window"])
        XCTAssertTrue(second.errorMessage?.contains("in another window or app") == true, "What changed the file is not always an app (HUNT-1867).")
    }

    func testAnotherDevicesVersionIsAskedAboutBesideUnsavedEditsOfAnotherPage() async throws {
        let (windows, _, second) = try await sessionsOfTwoWindows()
        try second.apply(ink([stroke("second window")], onPage: 2))
        try await writeOnTheOtherDevice([ink([stroke("from the iPad")], onPage: 0)])
        await windows[1].checkOpenDocumentsForExternalChanges()
        XCTAssertTrue(second.hasExternalConflict)
        XCTAssertTrue(second.hasUnsavedChanges)
    }

    /// A sync put back a version this window had saved over: it was taken for another window's save, and its page took the
    /// place of the one with the ink written since.
    func testAnOlderVersionSavedHereAndPutBackByASyncIsAskedAbout() async throws {
        let (windows, _, second) = try await sessionsOfTwoWindows()
        try second.apply(ink([stroke("saved first")], onPage: 1))
        try await second.save()
        let vaultFile = vault.appendingPathComponent(lecture.rawValue)
        let olderVersion = try Data(contentsOf: vaultFile)
        try second.apply(ink([stroke("saved later", y: 400)], onPage: 1))
        try await second.save()
        try second.apply(ink([stroke("not saved")], onPage: 2))
        try olderVersion.write(to: vaultFile, options: .atomic)
        await windows[1].checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(second.hasExternalConflict)
        XCTAssertTrue(second.hasUnsavedChanges)
        XCTAssertEqual(names(onPage: second.document.page(at: 1)), ["saved first", "saved later"])
        XCTAssertEqual(names(onPage: second.document.page(at: 2)), ["not saved"])
    }

    /// Several saves of the other window while this one has not looked are one version made from the one shown here.
    func testTwoSavesOfAnotherWindowAreTakenBesideUnsavedEditsOfAnotherPage() async throws {
        let (windows, first, second) = try await sessionsOfTwoWindows()
        try second.apply(ink([stroke("second window")], onPage: 2))
        try first.apply(ink([stroke("saved first")], onPage: 0))
        try await first.save()
        try first.apply(ink([stroke("saved later", y: 400)], onPage: 0))
        try await first.save()
        await windows[1].checkOpenDocumentsForExternalChanges()

        XCTAssertFalse(second.hasExternalConflict)
        XCTAssertEqual(names(onPage: second.document.page(at: 0)), ["saved first", "saved later"])
        XCTAssertEqual(names(onPage: second.document.page(at: 2)), ["second window"])
    }

    // MARK: Read again whole

    func testAPageAddedOnAnotherDeviceReadsThePDFAgainAtTheSameZoom() async throws {
        let workspace = try await openedWorkspace()
        let session = try XCTUnwrap(workspace.pdfSession)
        // The tab's view, as its pane makes it (`GraphitePDFView.makeCoordinator`).
        let viewer = workspace.activeDocument.pdfViewer
        session.use(viewer)
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.document = session.document
        view.autoScales = false
        view.scaleFactor = 0.42
        viewer.view = view

        try await writeOnTheOtherDevice([.duplicate(page: 1)])
        await workspace.checkOpenDocumentsForExternalChanges()

        let reloaded = try XCTUnwrap(workspace.pdfSession)
        XCTAssertFalse(reloaded === session, "Pages added are read again whole.")
        XCTAssertEqual(reloaded.pageCount, 5)
        XCTAssertEqual(viewer.keptZoom, PDFViewZoom(scaleFactor: 0.42, fitsWidth: false), "The next view comes back zoomed out as it was.")
    }

    func testTheMacViewComesBackAtTheZoomItWasGiven() throws {
        let document = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent(lecture.rawValue)))
        let view = GraphiteMacPDFView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.document = document
        view.autoScales = true
        view.comeBack(to: nil, orTopOfPage: 0, zoom: PDFViewZoom(scaleFactor: 0.42, fitsWidth: false))
        view.layout()
        XCTAssertFalse(view.autoScales)
        XCTAssertEqual(view.scaleFactor, 0.42, accuracy: 0.001)
        XCTAssertNil(view.pendingZoom, "Once.")
    }

    // MARK: Comparing files

    /// Two devices each saving through Graphite: the pages one did not touch compare equal though the other wrote the
    /// whole file again.
    func testFilesSavedOnTwoDevicesDifferOnlyOnThePagesWrittenOn() async throws {
        let first = otherDevice.appendingPathComponent("First.pdf")
        let second = otherDevice.appendingPathComponent("Second.pdf")
        try FileManager.default.copyItem(at: vault.appendingPathComponent(lecture.rawValue), to: first)
        let firstSession = try await PDFSession.open(first)
        try firstSession.apply(ink([stroke("one"), stroke("two", y: 400)], onPage: 0))
        try firstSession.apply(.addMarkup(page: 1, markup: highlight()))
        try await firstSession.save()
        try FileManager.default.copyItem(at: first, to: second)
        let secondSession = try await PDFSession.open(second)
        try secondSession.apply(ink([stroke("three")], onPage: 3))
        try await secondSession.save()

        XCTAssertEqual(PDFFileComparison.change(from: first, to: second), .annotations(onPages: [3]))
        XCTAssertEqual(PDFFileComparison.change(from: second, to: second), .annotations(onPages: []))
    }

    func testPagesTurnedMovedOrBookmarkedAreNotTakenPageByPage() async throws {
        for edits: [PDFEdit] in [[.rotate(page: 1, clockwise: true)], [.move(from: 0, to: 2)], [.bookmark(page: 2, label: "Page 3")], [.delete(pages: [3])]] {
            let original = otherDevice.appendingPathComponent(UUID().uuidString + ".pdf")
            let changed = otherDevice.appendingPathComponent(UUID().uuidString + ".pdf")
            try FileManager.default.copyItem(at: vault.appendingPathComponent(lecture.rawValue), to: original)
            try FileManager.default.copyItem(at: original, to: changed)
            let session = try await PDFSession.open(changed)
            for edit in edits { try session.apply(edit) }
            try await session.save()
            XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages, "\(edits)")
        }
    }

    func testALinkAddedIsNotTakenPageByPage() throws {
        let original = vault.appendingPathComponent(lecture.rawValue)
        let changed = otherDevice.appendingPathComponent("Linked.pdf")
        let document = try XCTUnwrap(PDFDocument(url: original))
        let link = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 20), forType: .link, withProperties: nil)
        link.destination = PDFDestination(page: try XCTUnwrap(document.page(at: 3)), at: .zero)
        document.page(at: 0)?.addAnnotation(link)
        XCTAssertTrue(document.write(to: changed))
        XCTAssertEqual(PDFFileComparison.change(from: original, to: changed), .pages)
    }

    // MARK: Replacing pages

    func testOutlineEntriesAndLinksFollowAReplacedPage() throws {
        let document = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent(lecture.rawValue)))
        let replacedPage = try XCTUnwrap(document.page(at: 1))
        let outline = PDFOutline()
        let entry = PDFOutline()
        entry.label = "Second page"
        entry.destination = PDFDestination(page: replacedPage, at: CGPoint(x: 0, y: 500))
        outline.insertChild(entry, at: 0)
        document.outlineRoot = outline
        let linkToReplacedPage = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 20), forType: .link, withProperties: nil)
        linkToReplacedPage.destination = PDFDestination(page: replacedPage, at: .zero)
        document.page(at: 0)?.addAnnotation(linkToReplacedPage)

        let otherVersion = try XCTUnwrap(PDFDocument(url: vault.appendingPathComponent(lecture.rawValue)))
        let replacement = try XCTUnwrap(otherVersion.page(at: 1))
        let incomingLink = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 20), forType: .link, withProperties: nil)
        incomingLink.destination = PDFDestination(page: try XCTUnwrap(otherVersion.page(at: 3)), at: .zero)
        replacement.addAnnotation(incomingLink)

        PDFPageManager.replacePages([1: replacement], in: document)

        XCTAssertTrue(document.page(at: 1) === replacement)
        XCTAssertEqual(document.pageCount, 4)
        XCTAssertTrue(entry.destination?.page === replacement, "The table of contents opens the page that took its place.")
        XCTAssertEqual(entry.destination?.point.y ?? 0, 500, accuracy: 0.5)
        XCTAssertTrue(linkToReplacedPage.destination?.page === replacement)
        XCTAssertTrue(incomingLink.destination?.page === document.page(at: 3), "A link on the page taken points into this document.")
    }
}
#endif
