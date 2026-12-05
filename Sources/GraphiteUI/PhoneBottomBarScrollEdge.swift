/**
 * File: PhoneBottomBarScrollEdge.swift
 * ------------------------------------
 * Layer: UI
 * Description: The system's soft scroll edge effect under the iPhone's bottom bar: the document's text fades out under
 *              Links, Find Note and New Note instead of showing through their glass.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 05/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// The scroll view of the document under a point of the window.
enum DocumentScrollViewLookup {
    /// The innermost scroll view under the point whose content is taller than it, the document's own.
    @MainActor static func verticalScrollView(under point: CGPoint, in window: UIWindow) -> UIScrollView? {
        var view = window.hitTest(point, with: nil)
        while let candidate = view {
            if let scrollView = candidate as? UIScrollView, scrollView.isScrollEnabled,
               scrollView.contentSize.height > scrollView.bounds.height + 1 { return scrollView }
            view = candidate.superview
        }
        return nil
    }
}

/// Put behind the bar: gives the document's scroll view under the bar the system's soft bottom edge effect while the bar
/// is shown, as under Notes' and Mail's bars. The bar is a SwiftUI `safeAreaBar` over a note's UIKit text view, and its
/// edge effect reaches SwiftUI's scroll views only: the note's words showed through the glass and collided with the
/// buttons ("notes, pictures and" behind Find Note at the largest text size; persona review, 2026-12-04). The text view's
/// own bottom effect already spans the bar, the safe area the bar takes, but its automatic style draws nothing without
/// UIKit elements over the edge, and a `UIScrollEdgeElementContainerInteraction` on this view was never connected to the
/// text view (checked on the iOS 27.2 simulator). The effect's style is set to soft instead, and put back to automatic
/// when the bar goes or another document comes. The document is looked for when the bar appears and when another
/// document, or another view of it, comes to the front; a document whose content is shorter than its view is left alone.
struct PhoneBottomBarScrollEdge: UIViewRepresentable {
    /// The document in front and how it is shown (a note's Reading view and its editor scroll in views of their own);
    /// another one is looked for again.
    let shownDocument: String?

    func makeUIView(context: Context) -> EdgeView { EdgeView() }

    func updateUIView(_ view: EdgeView, context: Context) {
        view.follow(shownDocument: shownDocument)
    }

    static func dismantleUIView(_ view: EdgeView, coordinator: ()) {
        view.releaseDocument()
    }

    final class EdgeView: UIView {
        /// How many frames the document is looked for at the screen's rate, about a second and a half: its views and
        /// text are laid out after the bar appears.
        static let framesToLookFor = 90
        /// How many more looks follow at `slowLooksPerSecond`, ten seconds: a large note opened cold is laid out later,
        /// and SwiftUI can put its own scroll view's style back when the view updates.
        static let slowLooks = 20
        static let slowLooksPerSecond: Float = 2
        private weak var fadedScrollView: UIScrollView?
        private var shownDocument: String?
        private var displayLink: CADisplayLink?
        private var looksLeft = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { stopLooking(); releaseDocument() } else { lookForDocument() }
        }

        func follow(shownDocument newDocument: String?) {
            guard newDocument != shownDocument else { return }
            shownDocument = newDocument
            releaseDocument()
            lookForDocument()
        }

        /// Gives the scroll view its automatic bottom edge back.
        func releaseDocument() {
            fadedScrollView?.bottomEdgeEffect.style = .automatic
            fadedScrollView = nil
        }

        /// Looks once a frame for `framesToLookFor` frames, then `slowLooks` times more slowly, and the scroll view under
        /// the bar at each look gets the soft edge: the first frames after another view of a note comes can still find
        /// the view leaving (a note's editor before its Reading view), and a style put back is set again. The last one
        /// found keeps its soft edge until the bar goes or another document comes.
        private func lookForDocument() {
            looksLeft = Self.framesToLookFor + Self.slowLooks
            displayLink?.preferredFrameRateRange = .default
            guard displayLink == nil, window != nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(lookOnce))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func lookOnce() {
            looksLeft -= 1
            guard let window, looksLeft >= 0 else { return stopLooking() }
            if looksLeft == Self.slowLooks {
                displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: Self.slowLooksPerSecond,
                                                                        preferred: Self.slowLooksPerSecond)
            }
            // Just above the bar: the point inside the bar is the bar's own.
            let frame = convert(bounds, to: window)
            let point = CGPoint(x: frame.midX, y: frame.minY - 12)
            guard let scrollView = DocumentScrollViewLookup.verticalScrollView(under: point, in: window) else { return }
            if fadedScrollView !== scrollView {
                releaseDocument()
                fadedScrollView = scrollView
            }
            if scrollView.bottomEdgeEffect.style != .soft { scrollView.bottomEdgeEffect.style = .soft }
        }

        private func stopLooking() {
            displayLink?.invalidate()
            displayLink = nil
        }
    }
}
#endif
