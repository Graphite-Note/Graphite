/**
 * File: HiddenPDFViews.swift
 * --------------------------
 * Layer: UI
 * Description: The PDF view of a hidden tab, kept with its canvases, zoom and place, so showing the tab again shows the
 *              page at once instead of building the view, decoding every page's ink and fitting the zoom again.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 18/12/2026
 */

import SwiftUI

#if canImport(UIKit)
import UIKit

/// The PDF views a window keeps while their tabs are hidden: at most one, the PDF most recently left, as the window
/// keeps at most one hidden PDF session open (PDF-13). Showing a tab again built a new view: the document laid out
/// again, every page shown drawn again, each page's ink decoded again into a new canvas, and the zoom fitted again
/// before the place was restored, which was recorded on 2026-11-04 as a blank page for seconds and the wrong zoom
/// first (HUNT-308). A view kept here comes back as it was left.
///
/// A kept view goes when its session is no longer any tab's (`keepOnly`), when another view is kept, at a memory
/// warning, and when its session's view is built again (`PDFSession.viewGeneration`). A tab closed, or a hidden tab's PDF
/// let go, runs `keepOnly` before SwiftUI takes the tab's view down, and taking it down asks to keep it: a session that
/// was a tab's at one `keepOnly` and is no tab's at a later one is not kept again. Kept anyway, a closed PDF stayed in
/// memory with its canvases, every annotation and a second copy of its file until another PDF was left: 70 MB for a
/// dense page in the simulator (Docs/Memory-and-speed-iPad-todo.md, section 1).
@MainActor
final class HiddenPDFViews {
    /// A view kept for its session, with the coordinator of its canvases.
    struct KeptView {
        let view: GraphitePDFDisplayView
        let coordinator: PDFAnnotationCoordinator
    }

    /// How many views are kept: the PDF most recently left.
    static let maximumKeptViewCount = 1

    private var keptViews: [KeptView] = []
    /// Kept views whose coordinator SwiftUI was given for a view being made, until that view takes them back
    /// (`takeView`). Keeping another tab's view in the same update evicted the oldest kept view, this one, and
    /// detached its coordinator after SwiftUI had it: the new view then ran on a detached coordinator, whose saves
    /// skipped the ink's records and whose canvases stayed at their zoom.
    private var handedOutViews: [KeptView] = []
    /// The sessions the window's tabs held at the last `keepOnly`, and those a tab held once and none holds any more,
    /// whose views are never kept. Weak: a session let go leaves nothing here.
    private var openSessions: [WeakSession] = []
    private var closedSessions: [WeakSession] = []
    private let notificationCenter: NotificationCenter
    private var memoryWarningObserver: (any NSObjectProtocol)?
    /// For tests: how many views were kept and how many shown again.
    private(set) var keptViewCount = 0
    private(set) var shownAgainCount = 0

    init(notificationCenter: NotificationCenter) {
        self.notificationCenter = notificationCenter
        memoryWarningObserver = notificationCenter.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                                               queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.letGoOfAll() }
        }
    }

    isolated deinit {
        if let memoryWarningObserver { notificationCenter.removeObserver(memoryWarningObserver) }
        for keptView in keptViews + handedOutViews { keptView.coordinator.detach() }
    }

    /// Keeps the view of a tab being hidden; a view kept before goes beyond `maximumKeptViewCount`.
    func keep(_ view: GraphitePDFDisplayView, coordinator: PDFAnnotationCoordinator) {
        guard !closedSessions.contains(where: { closed in closed.session === coordinator.session }) else {
            coordinator.detach()
            return
        }
        letGo { keptView in keptView.coordinator.viewer === coordinator.viewer }
        coordinator.park()
        keptViews.append(KeptView(view: view, coordinator: coordinator))
        keptViewCount += 1
        while keptViews.count > Self.maximumKeptViewCount { keptViews.removeFirst().coordinator.detach() }
    }

    /// The coordinator of the view kept for this side of the session (`PDFSessionViewer`), which still shows the session
    /// as it is now, for the view to come back with; nil when none is kept, or the kept one is out of date, which then
    /// goes. A view kept for the other side of a PDF shown on both stays with its own side.
    func coordinator(for viewer: PDFSessionViewer, of session: PDFSession) -> PDFAnnotationCoordinator? {
        guard let keptView = keptViews.first(where: { keptView in
            keptView.coordinator.session === session && keptView.coordinator.viewer === viewer
        }) else { return nil }
        guard keptView.coordinator.canShowAgain else {
            letGo { candidate in candidate.coordinator === keptView.coordinator }
            return nil
        }
        keptViews.removeAll { candidate in candidate.coordinator === keptView.coordinator }
        handedOutViews.append(keptView)
        return keptView.coordinator
    }

    /// Takes the view kept with this coordinator out, to be shown again.
    func takeView(keptWith coordinator: PDFAnnotationCoordinator) -> GraphitePDFDisplayView? {
        if let index = handedOutViews.firstIndex(where: { keptView in keptView.coordinator === coordinator }) {
            shownAgainCount += 1
            return handedOutViews.remove(at: index).view
        }
        guard let index = keptViews.firstIndex(where: { keptView in keptView.coordinator === coordinator }) else { return nil }
        let keptView = keptViews.remove(at: index)
        shownAgainCount += 1
        return keptView.view
    }

    /// Lets go of every kept view whose session is not one of these.
    func keepOnly(sessions: [PDFSession]) {
        let keptSessions = Set(sessions.map(ObjectIdentifier.init))
        let letGoSessions = openSessions.compactMap(\.session).filter { session in !keptSessions.contains(ObjectIdentifier(session)) }
        // A session a tab holds again (a PDF opened again in its tab) is open again.
        closedSessions = (closedSessions + letGoSessions.map(WeakSession.init)).filter { closed in
            guard let session = closed.session else { return false }
            return !keptSessions.contains(ObjectIdentifier(session))
        }
        openSessions = sessions.map(WeakSession.init)
        letGo { keptView in !keptSessions.contains(ObjectIdentifier(keptView.coordinator.session)) }
    }

    func letGoOfAll() {
        letGo { _ in true }
    }

    /// Whether a view is kept for the session, which a test asks.
    func keepsView(of session: PDFSession) -> Bool {
        (keptViews + handedOutViews).contains { keptView in keptView.coordinator.session === session }
    }

    private func letGo(where shouldLetGo: (KeptView) -> Bool) {
        let leaving = keptViews.filter(shouldLetGo) + handedOutViews.filter(shouldLetGo)
        keptViews.removeAll(where: shouldLetGo)
        handedOutViews.removeAll(where: shouldLetGo)
        for keptView in leaving { keptView.coordinator.detach() }
    }
}

/// A session held without keeping it open.
private struct WeakSession {
    weak var session: PDFSession?
}

extension EnvironmentValues {
    /// The window's kept PDF views, set by its root view; nil outside a window, where a hidden PDF's view goes.
    @Entry var hiddenPDFViews: HiddenPDFViews? = nil
}
#endif
