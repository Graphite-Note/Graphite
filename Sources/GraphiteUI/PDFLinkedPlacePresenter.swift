/**
 * File: PDFLinkedPlacePresenter.swift
 * -----------------------------------
 * Layer: UI
 * Description: Shows the place a followed PDF link names: scrolls a highlight or rectangle into view and marks it for a
 *              moment, as a search hit opened in a note is marked, once the PDF's view has its size.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import GraphiteApple
import GraphiteCore
import PDFKit
#if canImport(UIKit)
import UIKit
typealias GraphitePlatformPDFView = GraphitePDFDisplayView
typealias GraphitePlatformView = UIView
#else
import AppKit
typealias GraphitePlatformPDFView = GraphiteMacPDFView
typealias GraphitePlatformView = NSView
#endif

/// Where a followed link leads within a page of the PDF.
struct PDFLinkedPlace {
    enum Target {
        /// Brought into view and marked for a moment.
        case region(PDFLinkedRegion)
        /// Shown at the view's top, as Obsidian shows a link with only an `offset`.
        case topOfView(CGPoint)
    }

    /// The page itself, which stays right when pages move before the view is ready.
    let page: PDFPage
    let target: Target

    /// How far outside the page a link's point may be: a link to the first line of a page names one a little above it.
    private static let largestDistanceOutsidePage: CGFloat = 24

    /// A link's `offset` as a point on the shown part of the page. Nil when it is above or below the page: the link is
    /// damaged or the page was cut since, and scrolling there would show another page.
    static func point(_ offset: CGPoint, on page: PDFPage) -> CGPoint? {
        let shownPart = page.bounds(for: .cropBox)
        let reachablePart = shownPart.insetBy(dx: -largestDistanceOutsidePage, dy: -largestDistanceOutsidePage)
        // A page turned by a quarter runs down the view along its width.
        let isTurnedSideways = page.rotation % 180 != 0
        let isOnPage = isTurnedSideways ? (reachablePart.minX...reachablePart.maxX).contains(offset.x)
            : (reachablePart.minY...reachablePart.maxY).contains(offset.y)
        guard isOnPage else { return nil }
        return CGPoint(x: min(max(offset.x, shownPart.minX), shownPart.maxX), y: min(max(offset.y, shownPart.minY), shownPart.maxY))
    }
}

/// Shows one followed place in a PDF view. The PDF is not changed: the marks are views over
/// its pages, gone after `markDuration`.
@MainActor
final class PDFLinkedPlacePresenter {
    /// How long a place stays marked, the last quarter fading: as long as a search hit in a
    /// note (`JumpHighlight`).
    static let markDuration: CFTimeInterval = 2.4
    private static let fadeStart = 0.75
    private static let markOutset: CGFloat = 2
    private static let markCornerRadius: CGFloat = 4
    private static let markFillOpacity: CGFloat = 0.28
    private static let markBorderWidth: CGFloat = 1.5
    /// The least room between a place and the view's edges.
    private static let smallestMargin: CGFloat = 16
    /// How far down the view a place is shown, so the text before it can be read too.
    private static let fractionOfViewAbovePlace: CGFloat = 0.25

    private weak var view: GraphitePlatformPDFView?
    private var waitingPlace: PDFLinkedPlace?
    private(set) var markViews: [PDFLinkedPlaceMark] = []

    private var markRemoval: Task<Void, Never>?
    private let clock: any ApplicationClock

    init(view: GraphitePlatformPDFView, clock: any ApplicationClock = LiveApplicationClock()) {
        self.view = view
        self.clock = clock
    }

    /// Shows the place now, or at the first layout that gives the view a size in a window.
    func show(_ place: PDFLinkedPlace) {
        waitingPlace = place
        showWaitingPlace()
    }

    /// Called at each layout of the view.
    func showWaitingPlace() {
        // A view that has not shown its first page would go to it afterwards (`pagePlace`).
        guard let place = waitingPlace, let view, view.window != nil, view.bounds.width > 0, view.bounds.height > 0, view.pagePlace != nil,
              let document = view.document, document.index(for: place.page) != NSNotFound else { return }
        waitingPlace = nil
        scroll(to: place, in: view)
        if case .region(let region) = place.target { mark(region, on: place.page, in: view) }
        // PDFKit can lay its pages out once more after going to one; the place is shown again then.
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self, let view, self.waitingPlace == nil, document === view.document else { return }
            self.scroll(to: place, in: view)
        }
    }

    // MARK: Scrolling

    private func scroll(to place: PDFLinkedPlace, in view: GraphitePlatformPDFView) {
        view.layoutDocumentView()
        switch place.target {
        case .region(let region):
            let regionFrame = view.convert(region.bounds, from: place.page)
            guard !Self.visibleFrame(of: view).insetBy(dx: 0, dy: Self.smallestMargin).contains(regionFrame) else { return }
            scroll(view, showing: regionFrame, on: place.page, roomAbove: roomAbove(regionFrame, in: view))
        case .topOfView(let point):
            let pointFrame = CGRect(origin: view.convert(point, from: place.page), size: .zero)
            scroll(view, showing: pointFrame, on: place.page, roomAbove: 0)
        }
    }

    private func roomAbove(_ regionFrame: CGRect, in view: GraphitePlatformPDFView) -> CGFloat {
        let visibleHeight = Self.visibleFrame(of: view).height
        return max(Self.smallestMargin, min(visibleHeight * Self.fractionOfViewAbovePlace, (visibleHeight - regionFrame.height) / 2))
    }

    /// How far sideways the pages move so the frame is inside the view, nothing when it is.
    private func sidewaysDistance(to frame: CGRect, in visibleFrame: CGRect) -> CGFloat {
        let comfortable = visibleFrame.insetBy(dx: Self.smallestMargin, dy: 0)
        if frame.minX < visibleFrame.minX { return frame.minX - comfortable.minX }
        if frame.maxX > visibleFrame.maxX { return min(frame.maxX - comfortable.maxX, frame.minX - comfortable.minX) }
        return 0
    }

    #if canImport(UIKit)
    private static func visibleFrame(of view: GraphitePlatformPDFView) -> CGRect {
        guard let scrollView = view.pagesScrollView else { return view.bounds }
        return scrollView.convert(scrollView.bounds, to: view).inset(by: scrollView.adjustedContentInset)
    }

    /// Moves the pages without changing the zoom. A finger already on them wins.
    private func scroll(_ view: GraphitePlatformPDFView, showing frame: CGRect, on page: PDFPage, roomAbove: CGFloat) {
        guard let scrollView = view.pagesScrollView, !view.isMovedByPerson else { return }
        let visibleFrame = Self.visibleFrame(of: view), insets = scrollView.adjustedContentInset
        var offset = scrollView.contentOffset
        offset.x += sidewaysDistance(to: frame, in: visibleFrame)
        offset.y += frame.minY - visibleFrame.minY - roomAbove
        offset.x = min(max(offset.x, -insets.left), max(-insets.left, scrollView.contentSize.width - scrollView.bounds.width + insets.right))
        offset.y = min(max(offset.y, -insets.top), max(-insets.top, scrollView.contentSize.height - scrollView.bounds.height + insets.bottom))
        scrollView.setContentOffset(offset, animated: false)
    }
    #else
    private static func visibleFrame(of view: GraphitePlatformPDFView) -> CGRect { view.bounds }

    /// Moves the pages without changing the zoom: PDFKit puts a destination at the view's
    /// top left, so the destination is a point above the frame, given in the page's space.
    private func scroll(_ view: GraphitePlatformPDFView, showing frame: CGRect, on page: PDFPage, roomAbove: CGFloat) {
        let viewX = view.bounds.minX + sidewaysDistance(to: frame, in: view.bounds)
        let viewY = view.isFlipped ? frame.minY - roomAbove : frame.maxY + roomAbove
        view.go(to: PDFDestination(page: page, at: view.convert(CGPoint(x: viewX, y: viewY), to: page)))
    }
    #endif

    // MARK: Marking

    private func mark(_ region: PDFLinkedRegion, on page: PDFPage, in view: GraphitePlatformPDFView) {
        removeMarks()
        let host = view.documentView ?? view
        markViews = region.lines.map { line in
            let frame = host.convert(view.convert(line, from: page), from: view).insetBy(dx: -Self.markOutset, dy: -Self.markOutset)
            let markView = PDFLinkedPlaceMark(frame: frame)
            markView.show(fillOpacity: Self.markFillOpacity, borderWidth: Self.markBorderWidth, cornerRadius: Self.markCornerRadius)
            host.addSubview(markView)
            return markView
        }
        for markView in markViews { markView.fadeOut(after: Self.fadeStart, of: Self.markDuration) }
        // Timed rather than told by the animation, which ends at once in a view not drawn yet, as of a tab just opened.
        markRemoval = Task { [weak self, clock] in
            do { try await clock.sleep(for: .seconds(Self.markDuration)) } catch { return } // Cancelled: a newer place took these marks away.
            self?.removeMarks()
        }
    }

    private func removeMarks() {
        markRemoval?.cancel()
        markRemoval = nil
        for markView in markViews { markView.removeFromSuperview() }
        markViews = []
    }
}

/// One marked line of a followed place, over the page. It takes no touches or clicks.
final class PDFLinkedPlaceMark: GraphitePlatformView {
    #if canImport(UIKit)
    fileprivate func show(fillOpacity: CGFloat, borderWidth: CGFloat, cornerRadius: CGFloat) {
        isUserInteractionEnabled = false
        backgroundColor = UIColor.tintColor.withAlphaComponent(fillOpacity)
        layer.borderColor = UIColor.tintColor.resolvedColor(with: traitCollection).cgColor
        layer.borderWidth = borderWidth
        layer.cornerRadius = cornerRadius
    }
    #else
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    fileprivate func show(fillOpacity: CGFloat, borderWidth: CGFloat, cornerRadius: CGFloat) {
        wantsLayer = true
        setAccessibilityElement(false)
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(fillOpacity).cgColor
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        layer?.borderWidth = borderWidth
        layer?.cornerRadius = cornerRadius
    }
    #endif

    fileprivate func fadeOut(after fadeStart: Double, of duration: CFTimeInterval) {
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]
        fade.keyTimes = [0, NSNumber(value: fadeStart), 1]
        fade.duration = duration
        // Invisible until the presenter takes the view away.
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        #if canImport(UIKit)
        layer.add(fade, forKey: nil)
        #else
        layer?.add(fade, forKey: nil)
        #endif
    }
}

extension PDFSessionViewer {
    /// A followed place waiting for this side's view of its PDF.
    struct LinkedPlaceRequest {
        let place: PDFLinkedPlace
        weak var session: PDFSession?
    }

    /// Shows a followed place on this side, in the view showing `session` now or in the one
    /// made for it next.
    func show(_ place: PDFLinkedPlace, of session: PDFSession) {
        linkedPlaceRequest = LinkedPlaceRequest(place: place, session: session)
        handLinkedPlaceToView()
    }

    /// Called whenever the side's view changes.
    func handLinkedPlaceToView() {
        guard let request = linkedPlaceRequest, let session = request.session, session === shownSession,
              let view = view as? GraphitePlatformPDFView else { return }
        linkedPlaceRequest = nil
        let presenter = view.linkedPlacePresenter ?? PDFLinkedPlacePresenter(view: view)
        view.linkedPlacePresenter = presenter
        presenter.show(request.place)
    }
}
