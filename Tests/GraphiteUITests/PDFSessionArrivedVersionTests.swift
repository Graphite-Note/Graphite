/**
 * File: PDFSessionArrivedVersionTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Another device's version of an open PDF arriving while ink is in hand: it waits for the ink's end, then the
 *              ink goes on the page taken, beside the other device's; ink that never ends holds nothing back for good.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */

#if os(macOS)
import XCTest
import PDFKit
import PencilKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// A page replaced under a stroke took the stroke with it. The iPad's canvases are checked in
/// `PDFChangedOnAnotherDeviceHostedTests`; here a stand-in for them says when ink is in hand.
@MainActor
final class PDFSessionArrivedVersionTests: XCTestCase {
    private final class StandInInkView: PDFInkView {
        var hasInkInHand = false
        var inkNotYetRecorded: [PDFInkNotYetRecorded] = []

        func takeInkNotYetRecorded() -> [PDFInkNotYetRecorded] {
            defer { inkNotYetRecorded = [] }
            return inkNotYetRecorded
        }
    }

    private var location: URL!
    private var session: PDFSession!
    private var inkView: StandInInkView!
    private var showsWhole = false

    override func setUp() async throws {
        location = try TemporaryVault.make(prefix: "PDFSessionArrivedVersion", for: self).root.appendingPathComponent("Lecture.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        session = try await PDFSession.open(location)
        inkView = StandInInkView()
        session.versionWaitingForInk.register(inkView)
        showsWhole = false
    }

    private func stroke(y: CGFloat) -> PKStroke {
        let points = (0..<12).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 60 + CGFloat(pointIndex) * 10, y: y), timeOffset: Double(pointIndex) / 120,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: y)))
    }

    private func ink(_ strokes: [PKStroke], onPage pageIndex: Int, of session: PDFSession) throws -> PDFEdit {
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        let cropBox = page.bounds(for: .cropBox)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page))
        return .updateInk(tracker.update(for: PKDrawing(strokes: strokes), pageIndex: pageIndex,
                                         coordinates: try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size)))
    }

    /// The file as another device writes `edit` into it, read and compared as when iCloud brings it.
    private func arrival(of edit: (PDFSession) throws -> PDFEdit) async throws -> PDFArrivedVersion {
        let otherDevice = try await PDFSession.open(location)
        try otherDevice.apply(edit(otherDevice))
        try await otherDevice.save()
        let otherVersion = try await PDFSession.open(location)
        return PDFArrivedVersion(session: otherVersion, change: await session.change(toReadingOf: otherVersion)) { [weak self] in self?.showsWhole = true }
    }

    private func drawnMeanwhile(_ drawnStroke: PKStroke, onPage pageIndex: Int, recordOnItsPage: @escaping () -> Bool = { true }) throws -> PDFInkNotYetRecorded {
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        let change = try XCTUnwrap(PencilDrawingChange(from: PKDrawing(), to: PKDrawing(strokes: [drawnStroke])))
        return PDFInkNotYetRecorded(page: page, change: change, overlaySize: page.bounds(for: .cropBox).size, recordOnItsPage: recordOnItsPage)
    }

    private func heights(onPage pageIndex: Int, of session: PDFSession) throws -> [CGFloat] {
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        return try PDFSession.editableInk(on: page).drawing.strokes.map { stroke in stroke.renderBounds.midY.rounded() }
    }

    func testAVersionWaitsForTheStrokeUnderWayAndTheStrokeGoesOnThePageTaken() async throws {
        let pageBefore = try XCTUnwrap(session.document.page(at: 0))
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        XCTAssertTrue(session.document.page(at: 0) === pageBefore, "The page being drawn on stays under the stroke.")
        session.takeVersionWaitingForInk()
        XCTAssertTrue(session.document.page(at: 0) === pageBefore, "The stroke is still under way.")

        inkView.inkNotYetRecorded = [try drawnMeanwhile(stroke(y: 400), onPage: 0)]
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()

        XCTAssertNil(session.versionWaitingForInk.version)
        XCTAssertFalse(session.document.page(at: 0) === pageBefore)
        XCTAssertEqual(try heights(onPage: 0, of: session), [200, 400], "The other device's stroke, then the one drawn here.")
        XCTAssertFalse(session.hasExternalConflict)
        XCTAssertTrue(session.hasUnsavedChanges)
        try await session.save()
        let reopened = try await PDFSession.open(location)
        XCTAssertEqual(try heights(onPage: 0, of: reopened), [200, 400])

        session.undoManager.undo()
        XCTAssertEqual(try heights(onPage: 0, of: session), [200], "Undo takes back the stroke drawn here alone.")
    }

    func testInkDrawnMeanwhileOnAPageThatStaysIsRecordedThere() async throws {
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        var recordCount = 0
        inkView.inkNotYetRecorded = [try drawnMeanwhile(stroke(y: 400), onPage: 1) { recordCount += 1; return true }]
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()
        XCTAssertEqual(recordCount, 1)
        XCTAssertEqual(try heights(onPage: 0, of: session), [200])
        XCTAssertEqual(try heights(onPage: 1, of: session), [], "Its view records it; it is not written twice.")
    }

    /// Showing the pages again can let go of a canvas of a page that stays, which then records nothing.
    func testInkOfACanvasLetGoOfMeanwhileGoesOnItsPage() async throws {
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        inkView.inkNotYetRecorded = [try drawnMeanwhile(stroke(y: 400), onPage: 1) { false }]
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()
        XCTAssertEqual(try heights(onPage: 0, of: session), [200])
        XCTAssertEqual(try heights(onPage: 1, of: session), [400])
        session.undoManager.undo()
        XCTAssertEqual(try heights(onPage: 1, of: session), [])
    }

    /// Another application removed one of the page's strokes and kept the record of all: the record cannot be read, and the
    /// stroke drawn here was dropped with an error.
    func testInkDrawnMeanwhileIsKeptWhereTheOtherDevicesInkCannotBeRead() async throws {
        inkView.hasInkInHand = true
        let arrived = try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) }
        let arrivedPage = try XCTUnwrap(arrived.session.document.page(at: 0))
        let unreadable = Data("No drawing".utf8).base64EncodedString()
        for annotation in arrivedPage.annotations where annotation.value(forAnnotationKey: PDFPageManager.drawingKey) != nil {
            annotation.setValue(unreadable, forAnnotationKey: PDFPageManager.drawingKey)
        }
        XCTAssertThrowsError(try PDFSession.editableInk(on: arrivedPage))
        session.take(arrived)
        inkView.inkNotYetRecorded = [try drawnMeanwhile(stroke(y: 400), onPage: 0)]
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()
        XCTAssertNil(session.errorMessage)
        let page = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(page.annotations.filter { annotation in annotation.type == "Ink" }.count, 2, "The other device's stroke and the one drawn here.")
    }

    /// Graphite leaving the screen, or the tab closing, before the version is taken: the ink was in no file, or the save
    /// made the two versions a conflict.
    func testASaveWritesTheInkThatWaitsWithTheVersion() async throws {
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        inkView.inkNotYetRecorded = [try drawnMeanwhile(stroke(y: 400), onPage: 0)]
        inkView.hasInkInHand = false

        try await session.save()

        XCTAssertNil(session.versionWaitingForInk.version)
        XCTAssertFalse(session.hasExternalConflict)
        XCTAssertFalse(session.hasUnsavedChanges)
        let reopened = try await PDFSession.open(location)
        XCTAssertEqual(try heights(onPage: 0, of: reopened), [200, 400])
    }

    /// A save is no moment to put another session in the place of the one being saved.
    func testASaveLeavesAVersionShownWholeWaiting() async throws {
        inkView.hasInkInHand = true
        let arrived = try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) }
        session.take(PDFArrivedVersion(session: arrived.session, change: .pages, showWhole: arrived.showWhole))
        inkView.hasInkInHand = false
        try await session.save()
        XCTAssertFalse(showsWhole)
        XCTAssertNotNil(session.versionWaitingForInk.version)
    }

    /// The version waited for one tab of the PDF: with that tab on another file by then, the other side never got it.
    func testAVersionShownWholeReachesTheSideStillOnThePDF() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(location.deletingLastPathComponent())
        let lecture = try VaultPath("Lecture.pdf")
        await workspace.open(lecture)
        workspace.splitRight()
        let tabs = workspace.layout.groups.compactMap { group in workspace.layout.tabID(showing: lecture, inGroup: group.id) }
        XCTAssertEqual(tabs.count, 2)
        await workspace.loadDocumentIfNeeded(for: tabs[1])
        for tabLeft in tabs {
            let shown = try XCTUnwrap(workspace.document(for: tabLeft).pdfSession)
            let handOnThePage = StandInInkView()
            handOnThePage.hasInkInHand = true
            shown.versionWaitingForInk.register(handOnThePage)
            let reloaded = try await PDFSession.open(location)
            workspace.takeVersion(reloaded, change: .pages, of: shown)
            let otherTab = try XCTUnwrap(tabs.first { tab in tab != tabLeft })
            let sessionOfOtherTab = workspace.document(for: otherTab).pdfSession
            workspace.document(for: otherTab).pdfSession = nil
            handOnThePage.hasInkInHand = false
            shown.takeVersionWaitingForInk()
            XCTAssertTrue(workspace.document(for: tabLeft).pdfSession === reloaded)
            XCTAssertNotNil(sessionOfOtherTab)
            workspace.document(for: otherTab).pdfSession = reloaded
        }
    }

    func testTheNewestVersionIsTheOneTaken() async throws {
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 300)], onPage: 1, of: otherDevice) })
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()
        XCTAssertEqual(try heights(onPage: 0, of: session), [200])
        XCTAssertEqual(try heights(onPage: 1, of: session), [300])
    }

    /// The version held back was taken out of the file again, as when the other device undoes its change: the page showed it
    /// all the same once the ink had ended, and the next save asked about two versions.
    func testAVersionTakenBackMeanwhileIsNotShown() async throws {
        let original = try Data(contentsOf: location)
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        try original.write(to: location, options: .atomic)
        let hasChanged = try await session.hasChangedExternally()
        XCTAssertFalse(hasChanged)
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()
        XCTAssertEqual(try heights(onPage: 0, of: session), [])
    }

    func testAViewThatWentAwayHoldsNothingBack() async throws {
        inkView.hasInkInHand = true
        session.take(try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) })
        XCTAssertNotNil(session.versionWaitingForInk.version)
        inkView = nil
        session.takeVersionWaitingForInk()
        XCTAssertEqual(try heights(onPage: 0, of: session), [200])
    }

    /// A version with another page count is shown whole, which the ink would not survive: it waits as well, and ink then
    /// recorded here makes the two a conflict, both kept.
    func testAVersionShownWholeWaitsTooAndInkDrawnMeanwhileKeepsBoth() async throws {
        inkView.hasInkInHand = true
        let arrived = try await arrival { otherDevice in try self.ink([self.stroke(y: 200)], onPage: 0, of: otherDevice) }
        let whole = PDFArrivedVersion(session: arrived.session, change: .pages, showWhole: arrived.showWhole)
        session.take(whole)
        XCTAssertFalse(showsWhole)
        inkView.hasInkInHand = false
        session.takeVersionWaitingForInk()
        XCTAssertTrue(showsWhole)

        showsWhole = false
        inkView.inkNotYetRecorded = [try drawnMeanwhile(stroke(y: 400), onPage: 1)]
        try session.apply(ink([stroke(y: 400)], onPage: 1, of: session))
        session.take(whole)
        XCTAssertFalse(showsWhole)
        XCTAssertTrue(session.hasExternalConflict)
        XCTAssertEqual(inkView.inkNotYetRecorded.count, 1, "Left to its view, which records it on its own page.")
    }
}
#endif
