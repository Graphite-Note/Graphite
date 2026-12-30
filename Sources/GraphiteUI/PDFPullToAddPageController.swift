/**
 * File: PDFPullToAddPageController.swift
 * --------------------------------------
 * Layer: UI
 * Description: Follows a finger that pulls the pages of a PDF up past their end, shows what letting go does, and adds
 *              the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import UIKit
import PDFKit
import GraphiteApple

/// Pulling the pages up past the last one adds a page, as pulling a list down refreshes it: while writing after any page,
/// and while reading after a page of paper, as in a notebook. Slides and scans being read are not added to.
@MainActor
final class PDFPullToAddPageController: NSObject {
    private weak var pdfView: GraphitePDFDisplayView?
    private let hint = PDFPullToAddPageHint()
    private lazy var haptics = HapticPlayer(view: hint, currentSeconds: { CACurrentMediaTime() })
    /// The scroll view followed: PDFKit makes another one for another document.
    private weak var followedScrollView: UIScrollView?
    private var bouncedVerticallyBefore = false
    private(set) var pull: PDFPullPastEnd?

    /// Whether the pages are written on.
    var isWriting = false
    /// The last page as it was last asked whether it is paper, and the answer: it is asked once for each last page.
    private weak var askedPage: PDFPage?
    private var askedPageIsPaper = false
    /// The fingers on the pages now; nil while none move them.
    private var fingers: FingersOnPages?

    /// The fingers that move the pages, from the first gesture they make until they lift.
    private struct FingersOnPages {
        /// Whether they began with the pages at their end, so they can only be pulling.
        let beganAtEnd: Bool
        /// The pages' zoom as they began.
        let scaleAtBeginning: CGFloat
        /// How far up they have moved.
        private(set) var travel: CGFloat = 0
        private var lastHeight: CGFloat
        private var count: Int

        init(beganAtEnd: Bool, scaleAtBeginning: CGFloat, height: CGFloat, count: Int) {
            self.beganAtEnd = beganAtEnd
            self.scaleAtBeginning = scaleAtBeginning
            lastHeight = height
            self.count = count
        }

        /// The middle of the fingers is at another height; one that lands or lifts moves the middle and not the pages.
        mutating func move(to height: CGFloat, count: Int) {
            if count == self.count { travel += lastHeight - height }
            lastHeight = height
            self.count = count
        }
    }

    /// Adds the page; nil where a pull does nothing, as in a protected PDF.
    var addPage: (() -> Void)? {
        didSet { follow(addPage == nil ? nil : pdfView?.pagesScrollView) }
    }

    init(pdfView: GraphitePDFDisplayView) {
        self.pdfView = pdfView
    }

    private func follow(_ scrollView: UIScrollView?) {
        guard scrollView !== followedScrollView else { return }
        for recognizer in Self.recognizers(of: followedScrollView) { recognizer.removeTarget(self, action: #selector(pagesWereMoved(_:))) }
        followedScrollView?.alwaysBounceVertical = bouncedVerticallyBefore
        followedScrollView = scrollView
        fingers = nil
        show(nil)
        guard let scrollView else { return }
        bouncedVerticallyBefore = scrollView.alwaysBounceVertical
        // One page zoomed out is shorter than the view, and is pulled up all the same.
        scrollView.alwaysBounceVertical = true
        for recognizer in Self.recognizers(of: scrollView) { recognizer.addTarget(self, action: #selector(pagesWereMoved(_:))) }
    }

    /// The pan and the pinch: two fingers that pull are nearly always taken for a pinch on the way, and from then on hardly
    /// a step of the pan is told, and its travel begins again at 0.
    private static func recognizers(of scrollView: UIScrollView?) -> [UIGestureRecognizer] {
        [scrollView?.panGestureRecognizer, scrollView?.pinchGestureRecognizer].compactMap(\.self)
    }

    @objc private func pagesWereMoved(_ recognizer: UIGestureRecognizer) {
        guard let scrollView = followedScrollView else { return }
        switch recognizer.state {
        case .began, .changed:
            followFingers(of: recognizer, moving: scrollView)
            let currentPull = scrollView.isZooming ? pullWhilePinching(scrollView) : pull(of: scrollView)
            show(currentPull?.isShown == true && !addsAfterLastPage ? nil : currentPull)
        case .ended, .cancelled, .failed:
            // One of the two gestures may go on without the other.
            let isMoved = Self.recognizers(of: scrollView).contains { $0.state == .began || $0.state == .changed }
            guard fingers != nil, !isMoved else { return }
            // The pages may be back at their end already, so the pull is the one shown last.
            let addsPage = recognizer.state == .ended && pull?.addsPage == true
            fingers = nil
            show(nil)
            if addsPage { addPage?() }
        case .possible: break
        @unknown default: break
        }
    }

    private func followFingers(of recognizer: UIGestureRecognizer, moving scrollView: UIScrollView) {
        let height = recognizer.location(in: pdfView).y, count = recognizer.numberOfTouches
        if fingers == nil {
            fingers = FingersOnPages(beganAtEnd: pull(of: scrollView).isAtEnd, scaleAtBeginning: pdfView?.scaleFactor ?? 1, height: height, count: count)
        } else {
            fingers?.move(to: height, count: count)
        }
    }

    /// A pinch moves the end of the pages past the view's edge by itself: only what the fingers moved up themselves counts,
    /// and only while they hardly change the zoom (issue #403).
    private func pullWhilePinching(_ scrollView: UIScrollView) -> PDFPullPastEnd? {
        guard let fingers, let scale = pdfView?.scaleFactor, PDFPullPastEnd.isPull(scale: scale, scaleAtBeginning: fingers.scaleAtBeginning) else { return nil }
        return pull(of: scrollView).limited(to: fingers.travel)
    }

    private func pull(of scrollView: UIScrollView) -> PDFPullPastEnd {
        // Someone reading scrolls to the end more often than they want a page there.
        let isMeant = isWriting && fingers?.beganAtEnd == true
        return PDFPullPastEnd(contentOffset: scrollView.contentOffset.y, contentHeight: scrollView.contentSize.height, viewHeight: scrollView.bounds.height,
                              topInset: scrollView.adjustedContentInset.top, bottomInset: scrollView.adjustedContentInset.bottom,
                              addingDistance: isMeant ? PDFPullPastEnd.addingDistanceFromEnd : PDFPullPastEnd.addingDistanceAfterScroll)
    }

    /// Whether a pull adds a page after the last one: always while writing, and while reading when that page is paper.
    private var addsAfterLastPage: Bool {
        if isWriting { return true }
        guard let document = pdfView?.document, let lastPage = document.page(at: document.pageCount - 1) else { return false }
        if askedPage !== lastPage {
            askedPage = lastPage
            askedPageIsPaper = PDFPlainPaper.isPaperOnly(lastPage)
        }
        return askedPageIsPaper
    }

    private func show(_ newPull: PDFPullPastEnd?) {
        let addedPageBefore = pull?.addsPage ?? false
        pull = newPull
        guard let newPull, newPull.isShown, let pdfView, let followedScrollView else {
            hint.removeFromSuperview()
            return
        }
        if hint.superview !== pdfView { pdfView.addSubview(hint) }
        let isWordChanging = hint.show(newPull)
        let size = hint.fittingSize
        // Halfway into the gap the pull opens under the last page, above whatever covers the bottom of the pages.
        let bottomEdge = pdfView.bounds.maxY - followedScrollView.adjustedContentInset.bottom
        let center = CGPoint(x: pdfView.bounds.midX, y: bottomEdge - max(newPull.distance / 2, size.height / 2 + 8))
        if isWordChanging {
            // The capsule stretches to the longer word; between the changes it follows the finger as it is.
            GraphiteMotion.animate(GraphiteMotion.animation(for: .surface)) { [hint] in
                hint.place(at: center, size: size)
                hint.layoutIfNeeded()
            }
        } else {
            hint.place(at: center, size: size)
        }
        if newPull.addsPage, !addedPageBefore { haptics.play(.snap, at: CGPoint(x: hint.bounds.midX, y: hint.bounds.midY)) }
    }
}

/// "Pull to Add a Page", then "Release to Add a Page", under the last page. Only the first word changes: the rest of
/// the line stays and slides to make room, and the plus fills in.
final class PDFPullToAddPageHint: PDFCapsuleHint {
    private let restLabel = UILabel()
    /// What the hint said last while on screen; nil before it has said anything.
    private var shownAddsPage: Bool?

    override init() {
        super.init()
        restLabel.text = "to Add a Page"
        restLabel.font = label.font
        restLabel.adjustsFontForContentSizeCategory = true
        restLabel.textColor = label.textColor
        row.setCustomSpacing((" " as NSString).size(withAttributes: [.font: label.font as Any]).width, after: label)
        row.addArrangedSubview(restLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var title: String? { label.text.map { verb in "\(verb) to Add a Page" } }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if superview == nil { shownAddsPage = nil }
    }

    /// Says what letting go does now; true when the word changed in front of the reader.
    @discardableResult func show(_ pull: PDFPullPastEnd) -> Bool {
        alpha = pull.addsPage ? 1 : 0.35 + 0.65 * pull.progress
        // Called at every offset of the pull: the words and the symbol change only when what they say does.
        guard shownAddsPage != pull.addsPage else { return false }
        let isChange = shownAddsPage != nil
        shownAddsPage = pull.addsPage
        let verb = pull.addsPage ? "Release" : "Pull"
        let symbol = UIImage(systemName: pull.addsPage ? "plus.circle.fill" : "plus.circle")
        guard isChange, let symbol else {
            label.text = verb
            symbolView.image = symbol
            return false
        }
        UIView.transition(with: label, duration: 0.2, options: .transitionCrossDissolve) { [label] in label.text = verb }
        symbolView.setSymbolImage(symbol, contentTransition: .replace)
        return true
    }
}
#endif
