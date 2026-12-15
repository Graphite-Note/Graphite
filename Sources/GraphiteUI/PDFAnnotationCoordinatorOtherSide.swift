/**
 * File: PDFAnnotationCoordinatorOtherSide.swift
 * ---------------------------------------------
 * Layer: UI
 * Description: A PDF's annotation coordinator as one side of its session: the canvases the session's undo reaches,
 *              ink written here applied as this side's, and the page's ink read again after the other side of a split
 *              changed it, as a PDF shown on both sides is one session.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 15/12/2026
 */

#if canImport(UIKit)
import PDFKit
import PencilKit
import GraphiteApple

/// The other side's changes of ink not yet read here.
struct OtherSideInkReading {
    /// The pages whose ink the other side changed since the last read.
    var changedPages = Set<ObjectIdentifier>()
    /// The read waiting for a pause in the other side's changes.
    var read: Task<Void, Never>?
}

/// The canvases the session's history reaches: undo and redo apply a step of ink through the canvas editing its page.
extension PDFAnnotationCoordinator: PDFInkCanvasProvider {
    func editingCanvas(for page: PDFPage) -> PDFPageCanvasView? {
        guard let canvas = canvasesByPage[ObjectIdentifier(page)], canvas.page === page, canvas.hasRestoredStoredInk,
              !canvas.isRestoringStoredInk, canvas.delegate != nil else { return nil }
        return canvas
    }

    func isDisplaying(_ page: PDFPage) -> Bool {
        displayedPages.contains(ObjectIdentifier(page))
    }
}

/// A PDF on both sides of a split is one `PDFSession` and one document, shown by two PDFKit views, each with Pencil
/// canvases of its own over the pages it shows. A canvas holds its page's ink as a drawing and a tracker of the strokes'
/// annotations; ink the other side wrote, erased, undid or moved is in the page's annotations but not in this side's
/// drawing. So the session tells every other view of each change of a page's ink (`PDFSession.applyInk`), and this
/// view's canvas of that page reads the page's ink again once the changes pause: the other side's deferred record is
/// written first, the ink is decoded away from the main actor, and the canvas takes the drawing and tracker whole, so it
/// edits the page with every stroke of both sides and none comes back or is lost.
extension PDFAnnotationCoordinator {
    /// How long after the other side's last change of a page's ink this side reads it again: once per pause in
    /// writing rather than at every stroke, as each read writes the other side's record and decodes the page.
    static let otherSideInkReadDelay = Duration.milliseconds(250)

    /// Applies an edit of ink a canvas here made. The side written on becomes the side in use, whose canvases undo and
    /// redo the step it records; the other side is told of the change.
    func applyOwnInk(_ edit: PDFEdit) throws {
        session.use(viewer)
        try session.applyInk(edit, from: self)
    }

    /// Starts reading again the ink the other views of the session change, as the view is attached.
    func followInkOfOtherSides() {
        session.inkSides.register(self) { [weak self] page in self?.inkChangedElsewhere(on: page) }
    }

    /// Stops reading the other side's ink while the view is kept for its hidden tab, off screen: a kept view told of
    /// each change read the page again at every pause in the other side's writing (HUNT-427). The page's edit counts are
    /// kept, so that a page changed meanwhile is read again when the view shows again (`followInkAgainAfterParking`);
    /// a page still waiting to be read keeps none, so it is read then too.
    func stopFollowingInkWhileParked() {
        session.inkSides.unregister(self)
        otherSideInk.read?.cancel()
        let pagesWaitingToBeRead = otherSideInk.changedPages
        otherSideInk = OtherSideInkReading()
        editCountsWhenParked = canvasesByPage.filter { pageIdentifier, _ in !pagesWaitingToBeRead.contains(pageIdentifier) }
            .compactMapValues { canvas in canvas.page.map { page in session.editCount(of: page) } }
    }

    /// The kept view shows again: it follows the other views again, reads the pages whose ink changed while it was kept,
    /// and its canvases say again, on the next turn, whether they show their page's ink.
    func followInkAgainAfterParking() {
        followInkOfOtherSides()
        let editCounts = editCountsWhenParked
        editCountsWhenParked = [:]
        for (pageIdentifier, canvas) in canvasesByPage {
            guard let page = canvas.page else { continue }
            canvas.inkAnnotationsState = nil
            if editCounts[pageIdentifier] != session.editCount(of: page) { inkChangedElsewhere(on: page) }
        }
        // Shown again in the middle of SwiftUI's update of the view.
        Task { @MainActor [weak self] in
            guard let self, !self.isDetached, !self.isParked else { return }
            for canvas in self.canvasesByPage.values { self.configure(canvas) }
        }
    }

    /// Stops following the other views and lets go of its side's history, as the view is detached. The session's
    /// history outlives this view; a later view of the session applies it.
    func stopBeingASideOfTheSession() {
        session.inkSides.unregister(self)
        otherSideInk.read?.cancel()
        otherSideInk = OtherSideInkReading()
        if viewer.inkCanvasProvider === self { viewer.inkCanvasProvider = nil }
    }

    /// The other view of the session changed the page's ink.
    func inkChangedElsewhere(on page: PDFPage) {
        guard !isDetached, canvasesByPage[ObjectIdentifier(page)] != nil else { return }
        otherSideInk.changedPages.insert(ObjectIdentifier(page))
        otherSideInk.read?.cancel()
        otherSideInk.read = Task { @MainActor [weak self, clock = session.clock] in
            do { try await clock.sleep(for: Self.otherSideInkReadDelay) } catch { return } // Cancelled: a later change reads it.
            await self?.readInkChangedElsewhere()
        }
    }

    /// Reads again the ink of every page the other side changed that a canvas here holds.
    func readInkChangedElsewhere() async {
        let pageIdentifiers = otherSideInk.changedPages
        otherSideInk.changedPages.removeAll()
        // The other side's strokes are in the page's annotations; their editable record waits until now. Archived on the
        // main actor, it held up the stroke that so often begins right after a pause (HUNT-427).
        await session.writePendingInkRecordsInBackground()
        guard !isDetached, !isParked else {
            // Kept for its hidden tab meanwhile: the pages are read when it shows again.
            for pageIdentifier in pageIdentifiers { editCountsWhenParked.removeValue(forKey: pageIdentifier) }
            return
        }
        for pageIdentifier in pageIdentifiers {
            guard let canvas = canvasesByPage[pageIdentifier] else { continue }
            await readInkAgain(on: canvas)
        }
    }

    /// Gives the canvas the page's ink as stored now, decoded away from the main actor. A stroke under way here, or ink
    /// changed again while decoding, reads it again after the next pause.
    private func readInkAgain(on canvas: PDFPageCanvasView) async {
        guard let page = canvas.page else { return }
        guard !Self.waitsForAStroke(canvas), canvas.hasRestoredStoredInk, !canvas.isRestoringStoredInk else {
            // A canvas still reading its first ink reads it as it is now; a stroke here waits for its arrival.
            if Self.waitsForAStroke(canvas) { inkChangedElsewhere(on: page) }
            return
        }
        // This side's own strokes not yet recorded are recorded first, so they are in the ink read again.
        recordUnrecordedInk(of: canvas)
        let storedInk = PDFInkGroups.storedInk(on: page)
        let editCountWhenRead = session.editCount(of: page)
        canvas.storedInkRestoreCount += 1
        let restoreNumber = canvas.storedInkRestoreCount
        storedInkDecodeCount += 1
        let restored = await Self.decodedInBackground(storedInk)
        guard !isDetached, canvasesByPage[ObjectIdentifier(page)] === canvas, canvas.page === page,
              canvas.storedInkRestoreCount == restoreNumber else { return }
        guard session.editCount(of: page) == editCountWhenRead, !Self.waitsForAStroke(canvas) else {
            inkChangedElsewhere(on: page)
            return
        }
        let tracker = restored?.tracker ?? PDFPageInkTracker(group: storedInk.newGroup())
        let drawing = restored?.drawing ?? PKDrawing()
        canvas.inkTracker = tracker
        canvas.recordedDrawing = drawing
        // The other side's pause often changed nothing this canvas shows, as when only the editable record was
        // written; given anyway, PencilKit drew the whole page again and its ink blinked.
        if canvas.drawing != drawing {
            canvas.coverUntilRendered()
            canvas.showWithoutRecording(drawing)
        }
        canvas.mayHoldUnrecordedInk = false
        // The annotations of a group the canvas did not hold before are hidden under it now.
        canvas.inkAnnotationsState = nil
        configure(canvas)
    }
}
#endif
