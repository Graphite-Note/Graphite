/**
 * File: PDFPageAtEnd.swift
 * ------------------------
 * Layer: UI
 * Description: Adding a page after the last one by pulling the pages up past their end: how far the pull goes, and the
 *              page it adds.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

import CoreGraphics
import PDFKit
#if canImport(UIKit)
import UIKit
#endif
import GraphiteCore
import GraphiteApple

/// How far the pages are pulled up past their end, in points of the screen.
struct PDFPullPastEnd: Equatable {
    /// Letting go from here on adds a page when the pull began in the middle of a scroll. The pages give way to about half
    /// of what the finger moves past their end, so this is a pull of some 200 points, more than the end of a scroll goes
    /// by itself.
    static let addingDistanceAfterScroll: CGFloat = 90
    /// The same for a pull that began with the pages at their end, which can only be meant: some 125 points of the
    /// finger. At 90, pulls of 190 points did nothing, and the pull seemed not to work (issue #403).
    static let addingDistanceFromEnd: CGFloat = 60
    /// The hint shows from here on, so the small give at the end of every scroll shows nothing.
    static let showingDistance: CGFloat = 16
    /// How far from their end the pages still count as at it: a finger moves a little before it is known to scroll.
    private static let endTolerance: CGFloat = 12
    /// How far two fingers that pull may change the zoom, as a fraction, before they are pinching instead.
    private static let zoomChangeOfPull: CGFloat = 0.15

    private(set) var distance: CGFloat
    /// Whether the pages are at their end or past it.
    let isAtEnd: Bool
    /// The distance from which letting go adds a page.
    let addingDistance: CGFloat

    /// The place of the pages in their scroll view, whose insets are those of the bars and the palette over it.
    /// - Parameter addingDistance: `addingDistanceFromEnd` for a pull that began at the end of the pages.
    init(contentOffset: CGFloat, contentHeight: CGFloat, viewHeight: CGFloat, topInset: CGFloat, bottomInset: CGFloat,
         addingDistance: CGFloat = addingDistanceAfterScroll) {
        // Pages shorter than the view rest at its top.
        let restingOffset = max(-topInset, contentHeight - viewHeight + bottomInset)
        distance = max(0, contentOffset - restingOffset)
        isAtEnd = contentOffset >= restingOffset - Self.endTolerance
        self.addingDistance = addingDistance
    }

    /// Whether two fingers that changed the zoom this much are pulling the pages, not pinching them.
    static func isPull(scale: CGFloat, scaleAtBeginning: CGFloat) -> Bool {
        scaleAtBeginning > 0 && abs(scale / scaleAtBeginning - 1) <= zoomChangeOfPull
    }

    /// The same pull, no longer than the fingers moved up.
    func limited(to fingerTravel: CGFloat) -> PDFPullPastEnd {
        var limitedPull = self
        limitedPull.distance = min(distance, max(fingerTravel, 0))
        return limitedPull
    }

    var isShown: Bool { distance >= Self.showingDistance }
    var addsPage: Bool { distance >= addingDistance }
    /// From 0, where the hint begins to show, to 1, where letting go adds a page.
    var progress: CGFloat {
        min(max((distance - Self.showingDistance) / (addingDistance - Self.showingDistance), 0), 1)
    }
}

#if canImport(UIKit)
extension UIScrollView {
    /// Leaves room for what covers the bottom of the pages. Pages at their end stay there as it comes, as above a keyboard:
    /// a phone's palette hid their last 80 points, and the next pull only made up for those and added no page (issue #403).
    /// - Returns: The offset the pages slide to; nil when they do not slide.
    func setBottomInset(_ height: CGFloat, keepsEndInView: Bool) -> CGFloat? {
        let growth = height - contentInset.bottom
        let place = PDFPullPastEnd(contentOffset: contentOffset.y, contentHeight: contentSize.height, viewHeight: bounds.height,
                                   topInset: adjustedContentInset.top, bottomInset: adjustedContentInset.bottom)
        // Pages that all fit are at their end and at their top, where they stay.
        let isScrolled = contentOffset.y > -adjustedContentInset.top + 1
        contentInset.bottom = height
        verticalScrollIndicatorInsets.bottom = height
        guard keepsEndInView, growth > 0, place.isAtEnd, isScrolled, !isTracking, !isDecelerating, !isZooming else { return nil }
        let end = reachableOffset(CGPoint(x: contentOffset.x, y: contentSize.height - bounds.height + adjustedContentInset.bottom))
        let isSliding = !UIAccessibility.isReduceMotionEnabled
        setContentOffset(end, animated: isSliding)
        return isSliding ? end.y : nil
    }
}

/// The pages sliding clear of a palette that has just come. A page that moves under a Pencil bends its line, so there is no
/// slide during a stroke, and a Pencil that lands during a slide ends it where the pages are (HUNT-2153). For a finger
/// UIKit does so by itself. An object, since ending the slide is a scroll of its own, which comes back here.
@MainActor final class PDFSlideClearOfPalette {
    /// The offset the pages slide to; nil while they do not.
    private var destination: CGFloat?

    func makeRoom(_ coveredHeight: CGFloat, in scrollView: UIScrollView, isStrokeUnderWay: @autoclosure () -> Bool) {
        guard abs(scrollView.contentInset.bottom - coveredHeight) > 0.5 else { return }
        destination = scrollView.setBottomInset(coveredHeight, keepsEndInView: !isStrokeUnderWay())
    }

    func pagesDidScroll(in scrollView: UIScrollView?, isStrokeUnderWay: @autoclosure () -> Bool) {
        guard let destination, let scrollView else { return }
        let isOver = scrollView.isTracking || abs(scrollView.contentOffset.y - destination) < 0.5
        guard isOver || isStrokeUnderWay() else { return }
        self.destination = nil
        if !isOver { scrollView.setContentOffset(scrollView.contentOffset, animated: false) }
    }
}
#endif

extension PDFSession {
    /// Adds a page after the last one as one undo step and shows it: on the last page's own paper when that page is
    /// paper only, else on `otherPaper`, in the last page's size.
    func addPageAtEnd(otherPaper: PaperSpecification) async throws {
        guard let lastPage = document.page(at: pageCount - 1) else { return }
        let pageData: Data
        if let paperData = try PDFPlainPaper.pageData(withPaperOf: lastPage) {
            pageData = paperData
        } else {
            let pageSize = PDFPaperChange.shownSize(of: lastPage)
            pageData = try await Task.detached { try PDFTemplateGenerator.pageData(paper: otherPaper, matching: pageSize) }.value
        }
        let insertionIndex = pageCount
        try insertPages(pageData, at: insertionIndex, actionName: "Add Page")
        go(to: insertionIndex)
    }
}

extension PDFPageCommands {
    /// Adds a page at the end, asking first when that would remove document settings from the file.
    func addPageAtEnd() {
        guard !isAddingPageAtEnd else { return }
        changingPageStructure { [weak self, session] in
            self?.isAddingPageAtEnd = true
            Task {
                defer { self?.isAddingPageAtEnd = false }
                do { try await session.addPageAtEnd(otherPaper: NotebookCreationDefaults(defaults: .standard).initialOptions().paper) }
                catch { session.errorMessage.report(error) }
            }
        }
    }
}
