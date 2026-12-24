/**
 * File: PDFSessionArrivedVersion.swift
 * ------------------------------------
 * Layer: UI
 * Description: Another device's version of an open PDF, held back while ink is in hand (a stroke, a pass of the eraser, a
 *              drag of the lasso's selection), and the ink drawn meanwhile put on the page that takes its page's place.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import Foundation
import PDFKit
import PencilKit
import GraphiteCore
import GraphiteApple

/// A version of the open file another device wrote, read and compared with the one on screen.
struct PDFArrivedVersion {
    let session: PDFSession
    let change: PDFFileChange
    /// Shows `session` in the open one's place, when more changed than the open one can take.
    let showWhole: () -> Void
}

/// What a view's canvas shows and the PDF's history does not have yet, when another device's version of the PDF is taken.
struct PDFInkNotYetRecorded {
    let page: PDFPage
    let change: PencilDrawingChange
    /// The size of the drawing's space over the page, in points.
    let overlaySize: CGSize
    /// Records the change on its own page, which stayed. False when the canvas was let go of meanwhile and cannot.
    let recordOnItsPage: () -> Bool
}

/// A view of the PDF that ink is drawn in.
@MainActor
protocol PDFInkView: AnyObject {
    /// Whether a stroke, a pass of the eraser or a drag of the lasso's selection is under way, or a stroke that ended is
    /// still to arrive in its canvas.
    var hasInkInHand: Bool { get }
    /// The ink its canvases show that is not recorded, counted as recorded from here on.
    func takeInkNotYetRecorded() -> [PDFInkNotYetRecorded]
}

/// The views of a PDF that ink is drawn in, and the version of another device that waits for them.
@MainActor
final class PDFVersionWaitingForInk {
    private(set) var version: PDFArrivedVersion?
    private var inkViews: [ObjectIdentifier: () -> (any PDFInkView)?] = [:]

    func register(_ inkView: any PDFInkView) {
        inkViews[ObjectIdentifier(inkView)] = { [weak inkView] in inkView }
    }

    func unregister(_ inkView: any PDFInkView) {
        inkViews[ObjectIdentifier(inkView)] = nil
    }

    fileprivate var hasInkInHand: Bool { inkViews.values.contains { inkView in inkView()?.hasInkInHand == true } }

    fileprivate func takeInkNotYetRecorded() -> [PDFInkNotYetRecorded] {
        inkViews.values.flatMap { inkView in inkView()?.takeInkNotYetRecorded() ?? [] }
    }

    fileprivate func hold(_ version: PDFArrivedVersion?) { self.version = version }
}

extension PDFSession {
    /// Takes another device's version of the PDF, or holds it back while ink is in hand: a page replaced under a stroke took
    /// the stroke with it. A newer version takes the place of one held. The views say when their ink may have ended
    /// (`takeVersionWaitingForInk`), and once a second.
    func take(_ arrived: PDFArrivedVersion) {
        guard !versionWaitingForInk.hasInkInHand else {
            versionWaitingForInk.hold(arrived)
            return
        }
        versionWaitingForInk.hold(nil)
        // Ink drawn while the version waited goes on the pages taken. Where they cannot be, it is recorded as an edit here,
        // and both versions are kept.
        let inkNotYetRecorded = canTakePages(of: arrived.session, change: arrived.change) ? versionWaitingForInk.takeInkNotYetRecorded() : []
        // Strokes, typing or page changes made meanwhile are kept, and shown as a conflict with the other version, as when
        // they were made before the change.
        if !keepsOwnEditsAsConflict(), !takePagesChanged(in: arrived.session, change: arrived.change) { arrived.showWhole() }
        for ink in inkNotYetRecorded {
            if ink.page.document === document, ink.recordOnItsPage() { continue }
            do { try joinInk(ink) } catch { reportFailedChange(error) }
        }
    }

    /// Takes the version held back, if one is and no ink is in hand any more.
    func takeVersionWaitingForInk() {
        if let version = versionWaitingForInk.version { take(version) }
    }

    /// Before a save, which else records the ink that waits with the version as an edit of the page as it was, and finds the
    /// file changed: the ink goes on the pages taken and is written with them, also as Graphite leaves the screen or a tab
    /// closes. A version that would take the session's place whole is left waiting, as the session is being saved.
    func takeWaitingPagesBeforeSaving() {
        guard let version = versionWaitingForInk.version, canTakePages(of: version.session, change: version.change) else { return }
        take(version)
    }

    /// Puts ink drawn on a page as it was on the page that took its place, as one step of the history.
    private func joinInk(_ ink: PDFInkNotYetRecorded) throws {
        guard let page = pageNow(for: ink.page) else { return }
        // The ink drawn here is then a group of its own, as on a canvas.
        var (tracker, storedDrawing) = (try? Self.editableInk(on: page)) // Stored ink that cannot be read stays as it is.
            ?? (PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page)), PKDrawing())
        let drawing = ink.change.joining(storedDrawing)
        let coordinates = try PageCoordinates(cropBox: page.bounds(for: .cropBox), overlaySize: ink.overlaySize)
        try apply(.updateInk(tracker.update(for: drawing, pageIndex: document.index(for: page), coordinates: coordinates)))
        guard let change = PencilDrawingChange(from: storedDrawing, to: drawing) else { return }
        registerInkChange(change, on: page, overlaySize: ink.overlaySize)
    }
}

extension WorkspaceModel {
    /// Ink and markup written on another device: the session on screen takes the pages that changed. More than that, and the
    /// session read takes its place. Both once no ink is in hand on it.
    func takeVersion(_ reloadedSession: PDFSession, change: PDFFileChange, of pdfSession: PDFSession) {
        pdfSession.take(PDFArrivedVersion(session: reloadedSession, change: change) { [weak self, weak pdfSession] in
            // Other files may have opened in its tabs while the version waited; a PDF on both sides may be left on one.
            guard let self, let pdfSession, !documents(holding: pdfSession).isEmpty else { return }
            // The reader stays on the page it was reading, at the same place on it, on each side that shows it.
            reloadedSession.currentPageIndex = min(pdfSession.currentPageIndex, max(reloadedSession.pageCount - 1, 0))
            let placeOnPage = pdfSession.placeToRemember()
            reloadedSession.keptPlace = placeOnPage.pageIndex < reloadedSession.pageCount ? placeOnPage : nil
            // The file may have moved since its new version was read: saved at the old place, it would be there again.
            reloadedSession.followFile(to: pdfSession.location)
            reloadedSession.writingGuides.place = pdfSession.writingGuides.place
            replace(pdfSession, with: reloadedSession)
        })
    }
}
