/**
 * File: PictureNoteReturn.swift
 * -----------------------------
 * Layer: UI
 * Description: Brings the note behind the phone's picture viewer to the picture shown, so closing the viewer zooms
 *              the picture back into its place: unfolds what hides it and scrolls the note only as far as needed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// Gets the note ready for the viewer to close on a picture. Each time a page settles, the note
/// behind the viewer, hidden by its backdrop, unfolds what hides that picture (folding again what
/// it opened for the picture before) and scrolls the least that shows it, so closing finds it in
/// place at once, as Photos' grid follows the photos swiped through. Scrolling sets the scroll
/// view's offset, so the cursor of a note being edited never moves.
@MainActor
final class PictureNoteReturn {
    private let gallery: PictureGallery
    private weak var viewer: UIView?
    /// The clock the note is given time on to lay out what an unfold or a scroll brought into view.
    private let clock: any ApplicationClock
    /// The note's scroll view, found from a picture of the note on screen.
    private weak var noteScrollView: UIScrollView?
    /// What was unfolded to show a picture, by its place in the gallery.
    private var unfolded: (index: Int, places: PictureNoteFolds.Unfolded)?
    private var preparation: (index: Int, task: Task<Void, Never>)?
    /// The picture last shown in the note, where a search for one off screen starts.
    private var lastShownIndex: Int

    /// The room kept between a picture and the bars over the note, in points.
    static let edgeMargin: CGFloat = 16
    /// The most pages of the note scrolled through looking for a picture far from the screen.
    static let searchStepLimit = 60

    init(gallery: PictureGallery, viewer: UIView, clock: any ApplicationClock = LiveApplicationClock()) {
        self.gallery = gallery
        self.viewer = viewer
        self.clock = clock
        lastShownIndex = gallery.currentIndex
    }

    /// The picture of the note the viewer opens from: the shown one with the picture's file, in
    /// the note's scroll view, which the later searches keep to.
    func openingAnchor() -> PictureAnchorView? {
        let anchor = anchor(for: gallery.currentIndex)
        if let anchor { noteScrollView = anchor.enclosingScrollView }
        return anchor
    }

    /// Starts getting the note ready to show the picture at `index`, replacing any other preparation.
    func prepareReturn(to index: Int) {
        guard preparation?.index != index else { return }
        preparation?.task.cancel()
        preparation = (index, Task { [weak self] in await self?.bringIntoView(index) })
    }

    /// The frame, in `view`'s coordinates, of the picture at `index` in the note, once the note
    /// shows it; nil when the note cannot show it, as for a picture drawn among a line's text.
    func returnFrame(for index: Int, in view: UIView) async -> CGRect? {
        prepareReturn(to: index)
        await preparation?.task.value
        guard let anchor = anchor(for: index) else { return nil }
        return anchor.convert(anchor.bounds, to: view)
    }

    // MARK: Finding the picture in the note

    /// The pictures of the note around the screen, outside the viewer.
    private func shownAnchors() -> [PictureAnchorView] {
        guard let viewer, let window = viewer.window else { return [] }
        let anchors = PictureAnchorView.shownAnchors(under: window, excluding: viewer)
        guard let noteScrollView else { return anchors }
        return anchors.filter { anchor in anchor.enclosingScrollView === noteScrollView }
    }

    /// The picture at `index` as drawn in the note, the one nearest the middle of the screen when
    /// it is drawn twice.
    private func anchor(for index: Int) -> PictureAnchorView? {
        guard gallery.pictures.indices.contains(index), let path = gallery.pictures[index].path, let viewer else { return nil }
        let middle = CGPoint(x: viewer.bounds.midX, y: viewer.bounds.midY)
        return shownAnchors().filter { anchor in anchor.path == path }.min { firstAnchor, secondAnchor in
            distance(from: middle, to: firstAnchor) < distance(from: middle, to: secondAnchor)
        }
    }

    private func distance(from point: CGPoint, to anchor: PictureAnchorView) -> CGFloat {
        guard let viewer else { return 0 }
        let frame = anchor.convert(anchor.bounds, to: viewer)
        return hypot(frame.midX - point.x, frame.midY - point.y)
    }

    // MARK: Showing it

    private func bringIntoView(_ index: Int) async {
        if let unfolded, unfolded.index != index {
            gallery.folds?.refold(unfolded.places)
            self.unfolded = nil
        }
        if let location = gallery.pictures[index].noteLocation, let folds = gallery.folds {
            let places = folds.unfold(location)
            if !places.isEmpty {
                unfolded = (index, places)
                await settle()
            }
        }
        if noteScrollView == nil { noteScrollView = shownAnchors().first?.enclosingScrollView }
        guard let scrollView = noteScrollView else { return }
        for _ in 0..<Self.searchStepLimit {
            guard !Task.isCancelled else { return }
            if let anchor = anchor(for: index) {
                scroll(scrollView, toShow: anchor)
                lastShownIndex = index
                return
            }
            guard let direction = searchDirection(for: index), step(scrollView, direction: direction) else { return }
            await settle()
        }
    }

    /// Lets the note lay out what an unfold or a scroll brought into view: a lazy stack and the
    /// editor build the rows that come into view on their next pass.
    private func settle() async {
        try? await clock.sleep(for: .milliseconds(34)) // Cancelled: the next preparation takes over.
        noteScrollView?.layoutIfNeeded()
    }

    /// Down (1) or up (-1) to find the picture at `index`, from the pictures of the note around the
    /// screen; nil when it lies between two of them but has no place of its own to zoom into.
    private func searchDirection(for index: Int) -> CGFloat? {
        let shownIndexes = shownAnchors().compactMap { anchor in
            gallery.pictures.firstIndex { picture in picture.path != nil && picture.path == anchor.path }
        }
        if shownIndexes.isEmpty { return index > lastShownIndex ? 1 : -1 }
        if shownIndexes.allSatisfy({ shownIndex in shownIndex < index }) { return 1 }
        if shownIndexes.allSatisfy({ shownIndex in shownIndex > index }) { return -1 }
        return nil
    }

    /// Scrolls most of a screen in `direction`; false at the note's end.
    private func step(_ scrollView: UIScrollView, direction: CGFloat) -> Bool {
        let insets = scrollView.adjustedContentInset
        let visibleHeight = scrollView.bounds.height - insets.top - insets.bottom
        let lowest = -insets.top
        let highest = max(scrollView.contentSize.height + insets.bottom - scrollView.bounds.height, lowest)
        let offset = min(max(scrollView.contentOffset.y + direction * visibleHeight * 0.85, lowest), highest)
        guard abs(offset - scrollView.contentOffset.y) > 0.5 else { return false }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: false)
        return true
    }

    /// Scrolls the least that shows the picture between the bars over the note.
    private func scroll(_ scrollView: UIScrollView, toShow anchor: PictureAnchorView) {
        let insets = scrollView.adjustedContentInset
        let frame = anchor.convert(anchor.bounds, to: scrollView)
        let offset = PictureViewerGeometry.smallestScrollOffset(
            showing: frame, currentOffset: scrollView.contentOffset.y,
            visibleTop: insets.top + Self.edgeMargin, visibleBottom: scrollView.bounds.height - insets.bottom - Self.edgeMargin,
            minimumOffset: -insets.top, maximumOffset: scrollView.contentSize.height + insets.bottom - scrollView.bounds.height)
        guard abs(offset - scrollView.contentOffset.y) > 0.5 else { return }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: false)
        scrollView.layoutIfNeeded()
    }
}
#endif
