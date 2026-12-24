/**
 * File: PDFPullToAddPageController.swift
 * --------------------------------------
 * Layer: UI
 * Description: Follows a finger that pulls the pages of a PDF up past their end, shows what letting go does, and adds
 *              the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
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
    /// Whether the finger's pan began with the pages at their end, so it can only be a pull.
    private var beganAtEnd = false

    /// Adds the page; nil where a pull does nothing, as in a protected PDF.
    var addPage: (() -> Void)? {
        didSet { follow(addPage == nil ? nil : pdfView?.pagesScrollView) }
    }

    init(pdfView: GraphitePDFDisplayView) {
        self.pdfView = pdfView
    }

    private func follow(_ scrollView: UIScrollView?) {
        guard scrollView !== followedScrollView else { return }
        followedScrollView?.panGestureRecognizer.removeTarget(self, action: #selector(pagesWerePanned(_:)))
        followedScrollView?.alwaysBounceVertical = bouncedVerticallyBefore
        followedScrollView = scrollView
        show(nil)
        guard let scrollView else { return }
        bouncedVerticallyBefore = scrollView.alwaysBounceVertical
        // One page zoomed out is shorter than the view, and is pulled up all the same.
        scrollView.alwaysBounceVertical = true
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(pagesWerePanned(_:)))
    }

    @objc private func pagesWerePanned(_ recognizer: UIPanGestureRecognizer) {
        guard let scrollView = followedScrollView else { return }
        panDidChange(to: recognizer.state, in: scrollView)
    }

    /// Follows the finger's pan of the pages from `state` to `state`.
    func panDidChange(to state: UIGestureRecognizer.State, in scrollView: UIScrollView) {
        switch state {
        case .began, .changed:
            if state == .began { beganAtEnd = pull(of: scrollView).isAtEnd }
            // A pinch moves the end of the pages past the view's edge by itself.
            let currentPull = scrollView.isZooming ? nil : pull(of: scrollView)
            show(currentPull?.isShown == true && !addsAfterLastPage ? nil : currentPull)
        case .ended:
            let addsPage = pull?.addsPage ?? false
            show(nil)
            if addsPage { addPage?() }
        case .possible, .cancelled, .failed:
            show(nil)
        @unknown default:
            show(nil)
        }
    }

    private func pull(of scrollView: UIScrollView) -> PDFPullPastEnd {
        PDFPullPastEnd(contentOffset: scrollView.contentOffset.y, contentHeight: scrollView.contentSize.height, viewHeight: scrollView.bounds.height,
                       topInset: scrollView.adjustedContentInset.top, bottomInset: scrollView.adjustedContentInset.bottom,
                       // Someone reading scrolls to the end more often than they want a page there.
                       addingDistance: beganAtEnd && isWriting ? PDFPullPastEnd.addingDistanceFromEnd : PDFPullPastEnd.addingDistanceAfterScroll)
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
        hint.show(newPull)
        let size = hint.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        // Halfway into the gap the pull opens under the last page, above whatever covers the bottom of the pages.
        let bottomEdge = pdfView.bounds.maxY - followedScrollView.adjustedContentInset.bottom
        let center = CGPoint(x: pdfView.bounds.midX, y: bottomEdge - max(newPull.distance / 2, size.height / 2 + 8))
        hint.frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height).integral
        if newPull.addsPage, !addedPageBefore { haptics.play(.snap, at: CGPoint(x: hint.bounds.midX, y: hint.bounds.midY)) }
    }
}

/// "Pull to Add a Page", then "Release to Add a Page", under the last page.
final class PDFPullToAddPageHint: UIVisualEffectView {
    private let symbolView = UIImageView()
    private let label = UILabel()

    init() {
        super.init(effect: UIBlurEffect(style: .systemThickMaterial))
        isUserInteractionEnabled = false
        clipsToBounds = true
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .callout)
        symbolView.tintColor = .label
        label.font = .preferredFont(forTextStyle: .callout)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        let row = UIStackView(arrangedSubviews: [symbolView, label])
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var title: String? { label.text }

    func show(_ pull: PDFPullPastEnd) {
        label.text = pull.addsPage ? "Release to Add a Page" : "Pull to Add a Page"
        symbolView.image = UIImage(systemName: pull.addsPage ? "plus.circle.fill" : "plus.circle")
        alpha = pull.addsPage ? 1 : 0.35 + 0.65 * pull.progress
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}
#endif
