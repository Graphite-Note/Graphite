/**
 * File: PictureGalleryView.swift
 * ------------------------------
 * Layer: UI
 * Description: The picture viewer of the phone and the iPad: pages of pictures swiped sideways, each zoomed with a pinch or a double
 *              tap, opened from the picture's place in the note and closed back into it, or pulled down to close.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit
import SwiftUI
import GraphiteCore

/// The pictures of a note side by side, one screen each with a gap between, as Photos shows them.
/// Opening zooms the picture out of its place in the note; closing zooms it back into the place of
/// the picture shown, which the note has been brought to (`PictureNoteReturn`). A picture pulled
/// down follows the finger (`PictureDismissDrag`) and lets the note show through.
@MainActor
final class PictureGalleryView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    /// The space between two pictures while swiping, in points.
    static let pageGap: CGFloat = 20

    private let gallery: PictureGallery
    /// Removes the viewer once the picture is back in the note.
    var close: () -> Void
    private let backdrop = UIView()
    private let pager = UIScrollView()
    private var pages: [Int: ZoomingImageScrollView] = [:]
    /// The picture while it travels between the note and the viewer, or follows a finger pulling it down.
    private let travellingPicture = UIImageView()
    private lazy var noteReturn = PictureNoteReturn(gallery: gallery, viewer: self)
    private let images = PictureGalleryImages()
    private let dismissPan = UIPanGestureRecognizer()
    private lazy var haptics = HapticPlayer(view: self, currentSeconds: { CACurrentMediaTime() })
    /// The pictures the pages were laid out for.
    private var shownPictures: [PictureGallery.Picture] = []
    private var hasOpened = false
    private var isClosing = false
    private var isPastCloseDistance = false
    /// Where the picture was when the finger took it.
    private var pullStartFrame: CGRect = .zero
    private var laidOutSize: CGSize = .zero

    init(gallery: PictureGallery, close: @escaping () -> Void) {
        self.gallery = gallery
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

    /// Lays the pages out for the present size and shows the picture shown.
    private func layOutPages() {
        pager.frame = CGRect(x: 0, y: 0, width: pageWidth, height: bounds.height)
        pager.contentSize = CGSize(width: pageWidth * CGFloat(shownPictures.count), height: bounds.height)
        pager.contentOffset = CGPoint(x: pageWidth * CGFloat(gallery.currentIndex), y: 0)
        for (index, page) in pages { page.frame = pageFrame(at: index) }
        showPagesAroundCurrent()
    }

    private func pageFrame(at index: Int) -> CGRect {
        CGRect(x: pageWidth * CGFloat(index), y: 0, width: bounds.width, height: bounds.height)
    }

    /// Takes in the note's pictures once they are found, keeping the picture shown in view.
    func picturesDidChange() {
        guard gallery.pictures != shownPictures else { return }
        shownPictures = gallery.pictures
        for page in pages.values { page.removeFromSuperview() }
        pages = [:]
        if bounds.width > 0 { layOutPages() }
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
        for (index, page) in pages where index != current && !page.isFitted { page.setZoomScale(page.minimumZoomScale, animated: false) }
        images.keep(only: kept.map { index in shownPictures[index].fileLocation })
    }

    private func makePage(at index: Int) -> ZoomingImageScrollView {
        let page = ZoomingImageScrollView(frame: pageFrame(at: index))
        page.backgroundColor = .clear
        page.enlargesToFit = true
        page.leavesEdgePansToPager = true
        page.singleTapWhileFitted = { [weak self] in self?.closeToNote() }
        let fileLocation = shownPictures[index].fileLocation
        if let image = images.image(at: fileLocation) {
            page.image = UIImage(cgImage: image)
        } else if index == gallery.currentIndex, let travellingImage = travellingPicture.image {
            // The picture opened or pulled, shown while its file decodes, as the note's pictures come in.
            page.image = travellingImage
        }
        pager.addSubview(page)
        images.load(fileLocation) { [weak self, weak page] image in
            guard let self, let page, self.pages[index] === page else { return }
            if let image, page.image?.cgImage !== image, page.isFitted { page.image = UIImage(cgImage: image) }
            if image == nil { self.showFailure(on: page) }
        }
        return page
    }

    private func showFailure(on page: ZoomingImageScrollView) {
        let label = UILabel()
        label.text = "Can't Show This Image"
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.sizeToFit()
        label.center = CGPoint(x: page.bounds.midX, y: page.bounds.midY)
        page.addSubview(label)
    }

    /// Shows the picture `offset` pages away, as the arrow keys and VoiceOver's scroll turn pages.
    func turnPage(by offset: Int) {
        let index = gallery.currentIndex + offset
        guard shownPictures.indices.contains(index), !isClosing else { return }
        pager.setContentOffset(CGPoint(x: pageWidth * CGFloat(index), y: 0), animated: !GraphiteMotion.isReduced)
        pageDidChange(to: index)
        noteReturn.prepareReturn(to: index)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager, pageWidth > 0, !shownPictures.isEmpty else { return }
        let index = min(max(Int((pager.contentOffset.x / pageWidth).rounded()), 0), shownPictures.count - 1)
        if index != gallery.currentIndex { pageDidChange(to: index) }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        noteReturn.prepareReturn(to: gallery.currentIndex)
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

    private var currentPage: ZoomingImageScrollView? { pages[gallery.currentIndex] }

    // MARK: Opening and closing

    /// Zooms the picture out of its place in the note, or fades it in where the note does not show
    /// it or Reduce Motion is on.
    private func open() {
        hasOpened = true
        let anchor = noteReturn.openingAnchor()
        let shownImage = currentPage?.image?.cgImage ?? anchor?.shownImage
        withAnimation(GraphiteMotion.animation(for: .surface)) { gallery.chromeOpacity = 1 }
        guard !GraphiteMotion.isReduced, let anchor, let shownImage else {
            pager.isHidden = false
            pager.alpha = 0
            animate(GraphiteMotion.spring(for: .surface)) {
                self.backdrop.alpha = 1
                self.pager.alpha = 1
            }
            return
        }
        if currentPage?.image == nil { currentPage?.image = UIImage(cgImage: shownImage) }
        travellingPicture.image = UIImage(cgImage: shownImage)
        travellingPicture.frame = anchor.convert(anchor.bounds, to: self)
        travellingPicture.isHidden = false
        let fitted = PictureViewerGeometry.fittedFrame(imageSize: CGSize(width: shownImage.width, height: shownImage.height), in: bounds)
        animate(GraphiteMotion.spring(for: .surface)) {
            self.travellingPicture.frame = fitted
            self.backdrop.alpha = 1
        } completion: {
            guard !self.isClosing else { return }
            self.pager.isHidden = false
            self.travellingPicture.isHidden = true
        }
    }

    /// Closes the viewer: the picture shown zooms back into its place in the note, which scrolls
    /// to it and unfolds what hides it, or shrinks away where the note cannot show it.
    func closeToNote(velocity: CGVector = .zero) {
        guard !isClosing else { return }
        isClosing = true
        pager.isUserInteractionEnabled = false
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
            animate(GraphiteMotion.spring(for: .control)) { self.alpha = 0 } completion: { self.close() }
            return
        }
        animate(animation) {
            if let destination {
                self.travellingPicture.frame = destination
            } else {
                let frame = self.travellingPicture.frame
                self.travellingPicture.frame = frame.insetBy(dx: frame.width * 0.2, dy: frame.height * 0.2)
                self.travellingPicture.alpha = 0
            }
            self.backdrop.alpha = 0
        } completion: {
            self.close()
        }
    }

    /// Shows the page's picture as the travelling picture, where the page shows it, and hides the pages.
    private func takePictureFromPage() {
        guard let page = currentPage, let image = page.image else { return }
        travellingPicture.image = image
        travellingPicture.frame = page.shownImageFrame(in: self)
        travellingPicture.alpha = 1
        travellingPicture.isHidden = false
        pager.isHidden = true
    }

    /// Runs `changes` as `animation`, a spring, or at once when it is nil.
    private func animate(_ animation: Animation?, changes: @escaping () -> Void, completion: (() -> Void)? = nil) {
        guard let animation else {
            changes()
            completion?()
            return
        }
        UIView.animate(animation, changes: changes, completion: completion)
    }

    // MARK: Pulling down to close

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = dismissPan.velocity(in: self)
        return !isClosing && !pager.isHidden && (currentPage?.isFitted ?? true) && !pager.isDragging
            && PictureDismissDrag.beginsDismissal(velocity: CGVector(dx: velocity.x, dy: velocity.y))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherRecognizer: UIGestureRecognizer) -> Bool {
        otherRecognizer === currentPage?.panGestureRecognizer
    }

    @objc private func pullChanged(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: self)
        let fingerVelocity = recognizer.velocity(in: self)
        let velocity = CGVector(dx: fingerVelocity.x, dy: fingerVelocity.y)
        let drag = PictureDismissDrag(containerSize: bounds.size)
        switch recognizer.state {
        case .began:
            takePictureFromPage()
            pullStartFrame = travellingPicture.frame
            isPastCloseDistance = false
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

    /// Moves and shrinks the picture with the finger, and fades the backdrop and the buttons.
    private func follow(_ translation: CGPoint, drag: PictureDismissDrag) {
        let offset = drag.pictureOffset(translation: translation)
        let scale = drag.pictureScale(translation: translation)
        let size = CGSize(width: pullStartFrame.width * scale, height: pullStartFrame.height * scale)
        travellingPicture.frame = CGRect(x: pullStartFrame.midX + offset.x - size.width / 2, y: pullStartFrame.midY + offset.y - size.height / 2,
                                         width: size.width, height: size.height)
        let opacity = drag.backdropOpacity(translation: translation)
        backdrop.alpha = opacity
        gallery.chromeOpacity = opacity
    }

    /// Springs the picture back to its place, keeping the finger's speed.
    private func putBack(velocity: CGVector) {
        let start = travellingPicture.center
        let end = CGPoint(x: pullStartFrame.midX, y: pullStartFrame.midY)
        let animation = GraphiteMotion.thrown(relativeVelocity: GestureMotion.relativeVelocity(velocity: velocity, from: start, to: end))
        withAnimation(animation) { gallery.chromeOpacity = 1 }
        animate(animation) {
            self.travellingPicture.frame = self.pullStartFrame
            self.backdrop.alpha = 1
        } completion: {
            guard !self.isClosing else { return }
            self.pager.isHidden = false
            self.travellingPicture.isHidden = true
        }
    }
}
#endif
