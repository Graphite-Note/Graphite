/**
 * File: PictureGalleryView.swift
 * ------------------------------
 * Layer: UI
 * Description: The picture viewer of the phone and the iPad: pages of pictures and videos swiped sideways, each picture zoomed with
 *              a pinch or a double tap and each video played on its page, opened from the picture's place in the note and closed
 *              back into it, or pulled down to close.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import UIKit
import SwiftUI
import GraphiteCore

/// The pictures and videos of a note side by side, one screen each with a gap between, as Photos shows them; a video
/// plays on its page once the swipe to it settles (`GalleryVideoPage`).
/// Opening zooms the picture out of its place in the note; closing zooms it back into the place of
/// the picture shown, which the note has been brought to (`PictureNoteReturn`). A picture pulled
/// down follows the finger (`PictureDismissDrag`) and lets the note show through.
@MainActor
final class PictureGalleryView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    /// The space between two pictures while swiping, in points.
    static let pageGap: CGFloat = 20

    private let gallery: PictureGallery
    /// Whether the note behind the viewer is dark (`PicturePage`).
    private let isNoteDark: Bool
    /// Removes the viewer once the picture is back in the note.
    var close: () -> Void
    private let backdrop = UIView()
    private let pager = UIScrollView()
    private var pages: [Int: any PictureGalleryPage] = [:]
    /// The picture while it travels between the note and the viewer, or follows a finger pulling it down.
    private let travellingPicture = UIImageView()
    /// The file of the picture that travelled last.
    private var travellingFile: URL?
    private lazy var noteReturn = PictureNoteReturn(gallery: gallery, viewer: self)
    private lazy var pull = PicturePull(picture: travellingPicture, backdrop: backdrop, noteReturn: noteReturn)
    private let images = PictureGalleryImages()
    private let dismissPan = UIPanGestureRecognizer()
    private lazy var haptics = HapticPlayer(view: self, currentSeconds: { CACurrentMediaTime() })
    /// The pictures the pages were laid out for.
    private var shownPictures: [PictureGallery.Picture] = []
    /// How many of the gallery's file moves the pages have followed.
    private var followedMoveCount = 0
    private var hasOpened = false
    private var isClosing = false
    private var isPastCloseDistance = false
    /// The page a swipe let go of is settling on; nil while the pages rest.
    private var settlingIndex: Int?
    private var laidOutSize: CGSize = .zero
    /// The page an animated page turn (`turnPage`) scrolls to: the offsets it passes on the way turn no page.
    private var animatedTurnTarget: Int?
    /// While the pages are laid out for a new size: UIKit moves the offset for the new width on its own, which turns no page.
    private var isLayingOutPages = false

    init(gallery: PictureGallery, isNoteDark: Bool = false, close: @escaping () -> Void) {
        self.gallery = gallery
        self.isNoteDark = isNoteDark
        self.close = close
        super.init(frame: .zero)
        backgroundColor = .clear
        backdrop.backgroundColor = .black
        backdrop.alpha = 0
        addSubview(backdrop)
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.showsVerticalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.delegate = self
        pager.isHidden = true
        addSubview(pager)
        travellingPicture.contentMode = .scaleAspectFill
        travellingPicture.clipsToBounds = true
        travellingPicture.accessibilityIgnoresInvertColors = true
        travellingPicture.isHidden = true
        addSubview(travellingPicture)
        dismissPan.addTarget(self, action: #selector(pullChanged(_:)))
        dismissPan.delegate = self
        addGestureRecognizer(dismissPan)
        pager.panGestureRecognizer.require(toFail: dismissPan)
        isAccessibilityElement = true
        accessibilityTraits = .image
        accessibilityViewIsModal = true
        shownPictures = gallery.pictures
    }

    required init?(coder: NSCoder) { nil }

    private var pageWidth: CGFloat { bounds.width + Self.pageGap }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
        backdrop.frame = bounds
        if bounds.size != laidOutSize {
            laidOutSize = bounds.size
            layOutPages()
        }
        if !hasOpened { open() }
    }

    /// The note shows its own picture again however the viewer goes.
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        guard newWindow == nil else { return }
        pull.end()
        noteReturn.showPictureInNote()
    }

    /// Lays the pages out for the present size and shows the picture shown.
    private func layOutPages() {
        isLayingOutPages = true
        settlingIndex = nil
        defer { isLayingOutPages = false }
        pager.frame = CGRect(x: 0, y: 0, width: pageWidth, height: bounds.height)
        pager.contentSize = CGSize(width: pageWidth * CGFloat(shownPictures.count), height: bounds.height)
        pager.contentOffset = CGPoint(x: pageWidth * CGFloat(gallery.currentIndex), y: 0)
        for (index, page) in pages { page.frame = pageFrame(at: index) }
        showPagesAroundCurrent()
    }

    private func pageFrame(at index: Int) -> CGRect {
        CGRect(x: pageWidth * CGFloat(index), y: 0, width: bounds.width, height: bounds.height)
    }

    /// Takes in the note's pictures once they are found, keeping the picture shown in view, and the pages with their zoom where
    /// the same files are shown under other names or from other places in the note.
    func picturesDidChange() {
        followFileMoves()
        guard gallery.pictures != shownPictures else { return }
        let showsTheSameFiles = gallery.pictures.map(\.fileLocation) == shownPictures.map(\.fileLocation)
        shownPictures = gallery.pictures
        guard !showsTheSameFiles else { return }
        for page in pages.values { page.removeFromSuperview() }
        pages = [:]
        if bounds.width > 0 { layOutPages() }
    }

    private func followFileMoves() {
        let moves = Array(gallery.fileMoves.dropFirst(followedMoveCount))
        guard !moves.isEmpty else { return }
        followedMoveCount += moves.count
        shownPictures = shownPictures.map { picture in picture.following(moves) }
        travellingFile = travellingFile.map { file in PictureFileMove.location(file, after: moves) }
        noteReturn.follow(moves)
        images.follow(moves)
    }

    // MARK: Pages

    /// Keeps a page for the picture shown and its two neighbours, whose files are decoded ahead,
    /// and drops the others.
    private func showPagesAroundCurrent() {
        let current = gallery.currentIndex
        let kept = Set((current - 1...current + 1).filter { index in shownPictures.indices.contains(index) })
        for (index, page) in pages where !kept.contains(index) {
            page.removeFromSuperview()
            pages[index] = nil
        }
        for index in kept.sorted() where pages[index] == nil { pages[index] = makePage(at: index) }
        for (index, page) in pages where index != current {
            page.showsAsCurrent(false)
            if let picturePage = page as? ZoomingImageScrollView, !picturePage.isFitted {
                picturePage.setZoomScale(picturePage.minimumZoomScale, animated: false)
            }
        }
        images.keep(only: kept.filter { index in !shownPictures[index].isVideo }.map { index in shownPictures[index].fileLocation })
    }

    /// Tells the page shown that it is, once a swipe to it has settled: a video plays.
    private func settleOnCurrentPage() {
        guard hasOpened, !isClosing, !pager.isHidden else { return }
        pages[gallery.currentIndex]?.showsAsCurrent(true)
    }

    private func makePage(at index: Int) -> any PictureGalleryPage {
        if shownPictures[index].isVideo {
            let page = GalleryVideoPage(frame: pageFrame(at: index), fileLocation: shownPictures[index].fileLocation,
                                        openedPlayback: gallery.openedPlayback, videoDownloads: gallery.videoDownloads,
                                        mediaPlayers: gallery.mediaPlayers)
            pager.addSubview(page)
            if index == gallery.currentIndex { page.showsAsCurrent(!pager.isHidden) }
            return page
        }
        let page = ZoomingImageScrollView(frame: pageFrame(at: index))
        page.backgroundColor = .clear
        page.enlargesToFit = true
        page.leavesEdgePansToPager = true
        page.singleTapWhileFitted = { [weak self] in self?.closeToNote() }
        let fileLocation = shownPictures[index].fileLocation
        if let picture = images.picture(at: fileLocation) {
            show(picture, on: page)
        } else if fileLocation == travellingFile, let travellingImage = travellingPicture.image {
            // The picture opened or pulled, shown while its file decodes, as the note's pictures come in.
            page.image = travellingImage
            page.showsWhitePage = travellingPicture.backgroundColor == .white
        }
        pager.addSubview(page)
        images.load(fileLocation) { [weak self, weak page] picture in
            guard let self, let page, self.pages[index] === page else { return }
            if let picture, page.image?.cgImage !== picture.image, page.isFitted { self.show(picture, on: page) }
            if picture == nil { page.showFailure() }
            // Pulled before it was read: the finger takes it now.
            let isPulled = dismissPan.state == .began || dismissPan.state == .changed
            if isPulled, !isClosing, travellingPicture.isHidden, index == gallery.currentIndex { takePictureFromPage() }
        }
        return page
    }

    private func show(_ picture: ZoomedPictureContent, on page: ZoomingImageScrollView) {
        page.image = UIImage(cgImage: picture.image)
        page.showsWhitePage = picture.isOnWhite(isNoteDark: isNoteDark)
    }

    /// Whether the note's own picture, which the viewer opens with until the file is read, has a white page behind it.
    private func isOnWhite(shownInNote image: CGImage) -> Bool {
        PicturePage.isWhiteInZoom(isSeeThrough: image.maySeeThrough, isDrawing: false, isNoteDark: isNoteDark)
    }

    /// Shows the picture `offset` pages away, as the arrow keys and VoiceOver's scroll turn pages.
    func turnPage(by offset: Int) {
        let index = gallery.currentIndex + offset
        guard shownPictures.indices.contains(index), !isClosing else { return }
        settlingIndex = nil
        animatedTurnTarget = GraphiteMotion.isReduced ? nil : index
        pager.setContentOffset(CGPoint(x: pageWidth * CGFloat(index), y: 0), animated: !GraphiteMotion.isReduced)
        pageDidChange(to: index)
        settleOnCurrentPage()
        noteReturn.prepareReturn(to: index)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager, pageWidth > 0, !shownPictures.isEmpty, animatedTurnTarget == nil, !isLayingOutPages else { return }
        let index = pageIndex(atOffset: pager.contentOffset.x)
        if index != gallery.currentIndex { pageDidChange(to: index) }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        animatedTurnTarget = nil
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === pager, animatedTurnTarget != nil else { return }
        animatedTurnTarget = nil
        settleOnCurrentPage()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard scrollView === pager, pageWidth > 0, !shownPictures.isEmpty else { return }
        settlingIndex = pageIndex(atOffset: targetContentOffset.pointee.x)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
        if scrollView === pager, !willDecelerate { swipeDidSettle() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if scrollView === pager { swipeDidSettle() }
    }

    private func swipeDidSettle() {
        settlingIndex = nil
        settleOnCurrentPage()
        noteReturn.prepareReturn(to: gallery.currentIndex)
    }

    private func pageIndex(atOffset offset: CGFloat) -> Int {
        min(max(Int((offset / pageWidth).rounded()), 0), shownPictures.count - 1)
    }

    private func pageDidChange(to index: Int) {
        gallery.show(index: index)
        showPagesAroundCurrent()
        UIAccessibility.post(notification: .pageScrolled, argument: accessibilityValue)
    }

    // MARK: Accessibility

    override var accessibilityLabel: String? {
        get { gallery.current.fileLocation.lastPathComponent }
        set {}
    }

    override var accessibilityValue: String? {
        get { gallery.positionText }
        set {}
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: turnPage(by: 1)
        case .right, .previous: turnPage(by: -1)
        default: return false
        }
        return true
    }

    override func accessibilityPerformEscape() -> Bool {
        closeToNote()
        return true
    }

    private var currentPage: (any PictureGalleryPage)? { pages[gallery.currentIndex] }

    // MARK: Opening and closing

    /// Zooms the picture out of its place in the note, or fades it in where the note does not show
    /// it or Reduce Motion is on.
    private func open() {
        hasOpened = true
        let anchor = noteReturn.openingAnchor()
        let shownImage = currentPage?.stillImage?.cgImage ?? anchor?.shownImage
        withAnimation(GraphiteMotion.animation(for: .surface)) { gallery.chromeOpacity = 1 }
        guard !GraphiteMotion.isReduced, let anchor, let shownImage else {
            pager.isHidden = false
            pager.alpha = 0
            UIView.animate(GraphiteMotion.spring(for: .surface)) {
                self.backdrop.alpha = 1
                self.pager.alpha = 1
            }
            settleOnCurrentPage()
            return
        }
        if let picturePage = currentPage as? ZoomingImageScrollView, picturePage.image == nil {
            picturePage.image = UIImage(cgImage: shownImage)
            picturePage.showsWhitePage = isOnWhite(shownInNote: shownImage)
        }
        travellingPicture.image = UIImage(cgImage: shownImage)
        travellingFile = gallery.current.fileLocation
        travellingPicture.backgroundColor = isOnWhite(shownInNote: shownImage) ? .white : .clear
        travellingPicture.frame = anchor.convert(anchor.bounds, to: self)
        travellingPicture.isHidden = false
        noteReturn.hidePictureInNote(at: gallery.currentIndex)
        let fitted = PictureViewerGeometry.fittedFrame(imageSize: CGSize(width: shownImage.width, height: shownImage.height), in: bounds)
        let arrive = SpringArrival.once { [weak self] in self?.showPagesAgain() }
        UIView.animate(GraphiteMotion.spring(for: .surface)) {
            self.travellingPicture.frame = fitted
            self.backdrop.alpha = 1
        } completion: { arrive() }
        SpringArrival.whenSettled(.surface, arrive)
    }

    /// Shows the page in place of the picture that travelled to it.
    private func showPagesAgain() {
        guard !isClosing else { return }
        pager.isHidden = false
        travellingPicture.isHidden = true
        noteReturn.showPictureInNote()
        settleOnCurrentPage()
    }

    /// Closes the viewer: the picture shown zooms back into its place in the note, which scrolls
    /// to it and unfolds what hides it, or shrinks away where the note cannot show it.
    func closeToNote(velocity: CGVector = .zero) {
        guard !isClosing else { return }
        isClosing = true
        pull.end()
        pager.isUserInteractionEnabled = false
        turnToSettlingPage()
        for (index, page) in pages { (page as? GalleryVideoPage)?.letGoOfPlayer(keepsPlaying: index == gallery.currentIndex) }
        if travellingPicture.isHidden { takePictureFromPage() }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let destination = await noteReturn.returnFrame(for: gallery.currentIndex, in: self)
            finishClosing(into: destination, velocity: velocity)
        }
    }

    private func finishClosing(into destination: CGRect?, velocity: CGVector) {
        let start = travellingPicture.center
        let end = destination.map { frame in CGPoint(x: frame.midX, y: frame.midY) } ?? start
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: velocity, from: start, to: end)
        let animation: Animation = velocity == .zero ? GraphiteMotion.spring(for: .surface)
            : (GraphiteMotion.thrown(relativeVelocity: relativeVelocity) ?? GraphiteMotion.spring(for: .surface))
        withAnimation(GraphiteMotion.animation(for: .control)) { gallery.chromeOpacity = 0 }
        if GraphiteMotion.isReduced {
            noteReturn.showPictureInNote()
            UIView.animate(GraphiteMotion.spring(for: .control)) { self.alpha = 0 } completion: { self.close() }
            return
        }
        if destination != nil, !travellingPicture.isHidden { noteReturn.hidePictureInNote(at: gallery.currentIndex) }
        let arrive = SpringArrival.once { [weak self] in
            self?.noteReturn.showPictureInNote()
            self?.close()
        }
        UIView.animate(animation) {
            if let destination {
                self.travellingPicture.frame = destination
            } else {
                let frame = self.travellingPicture.frame
                self.travellingPicture.frame = frame.insetBy(dx: frame.width * 0.2, dy: frame.height * 0.2)
                self.travellingPicture.alpha = 0
            }
            self.backdrop.alpha = 0
            self.pager.alpha = 0
        } completion: { arrive() }
        SpringArrival.whenSettled(velocity == .zero ? .surface : .thrown, arrive)
    }

    /// Makes the page a swipe is settling on the one shown.
    private func turnToSettlingPage() {
        if let settlingIndex, settlingIndex != gallery.currentIndex { pageDidChange(to: settlingIndex) }
    }

    /// Ends a swipe or an animated turn where it was heading, whether or not a finger caught it on the way.
    private func stopOnCurrentPage() {
        pager.panGestureRecognizer.isEnabled = false // Cancels the swipe the finger began by catching the moving pages.
        pager.panGestureRecognizer.isEnabled = true
        settlingIndex = nil
        animatedTurnTarget = nil
        pager.setContentOffset(CGPoint(x: pageWidth * CGFloat(gallery.currentIndex), y: 0), animated: false)
    }

    /// Shows the page's picture as the travelling picture, where the page shows it, and hides the pages, which come
    /// to rest behind it.
    private func takePictureFromPage() {
        turnToSettlingPage()
        guard let page = currentPage else { return }
        let image = page.stillImage
        let frameOnScreen = page.shownImageFrame(in: self)
        stopOnCurrentPage()
        pull.take(from: frameOnScreen, placedAt: page.shownImageFrame(in: self))
        // A picture still decoding stays on its page; a video whose poster is not read yet travels as a black frame.
        guard image != nil || page is GalleryVideoPage else { return }
        travellingPicture.image = image
        travellingFile = gallery.current.fileLocation
        travellingPicture.backgroundColor = image == nil ? .black : (page as? ZoomingImageScrollView)?.showsWhitePage == true ? .white : .clear
        travellingPicture.alpha = 1
        travellingPicture.isHidden = false
        pager.isHidden = true
    }

    // MARK: Pulling down to close

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = dismissPan.velocity(in: self)
        // The pager may be dragging already: a finger that lands on pages still settling catches them before it has moved.
        // A pull down closes then too. A swipe sideways never gets here: `dismissPan` failed at its first movement.
        return !isClosing && !pager.isHidden && (pages[settlingIndex ?? gallery.currentIndex]?.isFitted ?? true)
            && PictureDismissDrag.beginsDismissal(velocity: CGVector(dx: velocity.x, dy: velocity.y))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherRecognizer: UIGestureRecognizer) -> Bool {
        otherRecognizer === pager.panGestureRecognizer
            || pages.values.contains { page in (page as? ZoomingImageScrollView)?.panGestureRecognizer === otherRecognizer }
    }

    @objc private func pullChanged(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: self)
        let fingerVelocity = recognizer.velocity(in: self)
        let velocity = CGVector(dx: fingerVelocity.x, dy: fingerVelocity.y)
        let drag = PictureDismissDrag(containerSize: bounds.size)
        switch recognizer.state {
        case .began:
            takePictureFromPage()
            isPastCloseDistance = false
            pull.showNoteThroughOnceReady(at: gallery.currentIndex) { fade in
                UIView.animate(GraphiteMotion.spring(for: .control), changes: fade)
            }
        case .changed:
            follow(translation, drag: drag)
            let isPast = drag.isPastCloseDistance(translation: translation)
            if isPast && !isPastCloseDistance { haptics.play(.snap, at: recognizer.location(in: self)) }
            isPastCloseDistance = isPast
        case .ended:
            if drag.closesOnRelease(translation: translation, velocity: velocity) { closeToNote(velocity: velocity) } else { putBack(velocity: velocity) }
        case .cancelled, .failed:
            putBack(velocity: velocity)
        default:
            break
        }
    }

    /// Moves the picture with the finger and fades the buttons with the backdrop.
    private func follow(_ translation: CGPoint, drag: PictureDismissDrag) {
        let opacity = pull.follow(translation, drag: drag)
        if travellingPicture.isHidden { pager.alpha = opacity } // Not decoded yet: its page goes with the backdrop.
        gallery.chromeOpacity = opacity
    }

    /// Springs the picture back to its place, keeping the finger's speed.
    private func putBack(velocity: CGVector) {
        pull.end()
        let start = travellingPicture.center
        let end = CGPoint(x: pull.startFrame.midX, y: pull.startFrame.midY)
        let animation = GraphiteMotion.thrown(relativeVelocity: GestureMotion.relativeVelocity(velocity: velocity, from: start, to: end))
        withAnimation(animation) { gallery.chromeOpacity = 1 }
        GraphiteMotion.animate(animation) {
            self.travellingPicture.frame = self.pull.startFrame
            self.backdrop.alpha = 1
            self.pager.alpha = 1
        } completion: {
            self.showPagesAgain()
        }
    }
}
#endif
