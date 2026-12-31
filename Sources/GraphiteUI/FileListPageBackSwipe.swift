/**
 * File: FileListPageBackSwipe.swift
 * ---------------------------------
 * Layer: UI
 * Description: The swipe from the left edge of a list shown in place of a phone's files (Tags, Properties, Calendar, a plugin's
 *              view) and of a search started from one: the page follows the finger off a picture of the page it came from,
 *              and going back does what the bar's back button does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Pictures of the pages of a phone's list as each was left for a deeper one: the files, a list, one property's values.
@MainActor
final class FileListPagePictures {
    private var picturesByDepth: [Int: PhoneFileListSnapshot] = [:]

    func picture(atDepth depth: Int) -> PhoneFileListSnapshot {
        if let picture = picturesByDepth[depth] { return picture }
        let picture = PhoneFileListSnapshot()
        picturesByDepth[depth] = picture
        return picture
    }

    func removeAll() { picturesByDepth = [:] }

    /// Lets go of what is no longer behind the page in front, and of the depths a jump passed over, whose pictures show
    /// pages from an earlier visit.
    func drop(after previousDepth: Int, movingTo depth: Int) {
        for keptDepth in Array(picturesByDepth.keys) where keptDepth >= depth || (depth > previousDepth && keptDepth > previousDepth) {
            picturesByDepth[keptDepth] = nil
        }
    }
}

/// Placed (invisibly) behind a phone's list, over the files too: takes a picture of the page as a deeper one is chosen,
/// while it is still on screen, for the page under the swipe back.
struct FileListPagePictureTaker: UIViewRepresentable {
    /// How deep the page in front is; the files are at 0 (`FileListPhonePage.depth`).
    let depth: Int
    let pictures: FileListPagePictures

    func makeUIView(context: Context) -> PictureTakerView {
        let view = PictureTakerView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: PictureTakerView, context: Context) { view.update(depth: depth, pictures: pictures) }

    final class PictureTakerView: UIView {
        private var shownDepth: Int?

        /// SwiftUI has not drawn the change yet, so what is on screen is the page being left.
        func update(depth: Int, pictures: FileListPagePictures) {
            defer { shownDepth = depth }
            // Going back keeps the picture the swipe is still showing: it is held by the slide itself.
            if let shownDepth, depth != shownDepth { pictures.drop(after: shownDepth, movingTo: depth) }
            guard let shownDepth, depth > shownDepth, let screen = enclosingListScreen(), screen.view.window != nil,
                  let picture = screen.view.snapshotView(afterScreenUpdates: false) else { return }
            pictures.picture(atDepth: shownDepth).keep(picture, takenIn: screen.view.traitCollection)
        }
    }
}

private extension UIView {
    /// The controller of the list's screen in its navigation stack, or the nearest one where there is no stack.
    func enclosingListScreen() -> UIViewController? {
        var responder: UIResponder? = self
        while let current = responder, !(current is UIViewController) { responder = current.next }
        guard let nearest = responder as? UIViewController else { return nil }
        var controller = nearest
        while let parent = controller.parent {
            if parent is UINavigationController { return controller }
            controller = parent
        }
        return nearest
    }
}

/// Placed (invisibly) behind a phone's list while such a list is in front, and only then: over the files there is nowhere to go
/// back to, and their rows keep every swipe. The list is the navigation stack's first screen, so the system has no swipe for it,
/// and its pages are one screen whose content changes: the page under the finger is a picture (`PhoneBackSlide`, as under the
/// note's swipe Home). A search, presented over the list, goes back once the finger lifts, by the same measure.
struct FileListPageBackSwipe: UIViewRepresentable {
    /// How deep the page the swipe goes back to is; nil where nothing can slide, as from a search.
    let depthBehind: Int?
    let pictures: FileListPagePictures
    let goBack: () -> Void

    func makeUIView(context: Context) -> FileListPageBackSwipeView {
        let view = FileListPageBackSwipeView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: FileListPageBackSwipeView, context: Context) {
        view.depthBehind = depthBehind
        view.pictures = pictures
        view.goBack = goBack
    }

    static func dismantleUIView(_ view: FileListPageBackSwipeView, coordinator: ()) { view.detach() }
}

final class FileListPageBackSwipeView: UIView, UIGestureRecognizerDelegate {
    var goBack: (() -> Void)?
    var depthBehind: Int?
    var pictures: FileListPagePictures?
    private let edgePan = UIScreenEdgePanGestureRecognizer()
    /// The list's screen, which the swipe is on.
    private weak var screen: UIViewController?
    /// Whether the touch the swipe follows came down in the edge region (`PhoneBackSwipeMotion.beginsInEdgeRegion`).
    private var touchBeganInEdgeRegion = false
    /// The page on its way, from the swipe's start until it is back or gone.
    private var slide: PhoneBackSlide?

    init() {
        super.init(frame: .zero)
        edgePan.edges = .left
        edgePan.delegate = self
        edgePan.addTarget(self, action: #selector(edgePanned(_:)))
        NotificationCenter.default.addObserver(self, selector: #selector(dropPictures), name: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let screen = enclosingListScreen() else { return detach() }
        self.screen = screen
        if edgePan.view !== screen.view { screen.view.addGestureRecognizer(edgePan) }
    }

    func detach() {
        edgePan.view?.removeGestureRecognizer(edgePan)
        slide?.remove()
        slide = nil
    }

    @objc private func dropPictures() { pictures?.removeAll() }

    // MARK: The swipe

    /// Not under a sheet or a menu; the search field's own controller, presented while a search shows its results, is neither.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgePan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        guard slide == nil else { return false }
        guard let presented = screen?.presentedViewController else { return true }
        return presented is UISearchController
    }

    /// Only touches in the edge region reach the swipe, so nothing else waits for it.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === edgePan else { return true }
        let isInEdgeRegion = PhoneBackSwipeMotion.beginsInEdgeRegion(x: touch.location(in: touch.window).x)
        if edgePan.numberOfTouches == 0 { touchBeganInEdgeRegion = isInEdgeRegion }
        return isInEdgeRegion
    }

    /// The list's scrolling, and a plugin's page's, wait until a touch in the edge region is known not to be the swipe.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgePan, touchBeganInEdgeRegion, otherRecognizer !== edgePan, otherRecognizer is UIPanGestureRecognizer,
              let screenView = edgePan.view, let otherView = otherRecognizer.view else { return false }
        return otherView.isDescendant(of: screenView)
    }

    @objc private func edgePanned(_ pan: UIScreenEdgePanGestureRecognizer) {
        guard let screenView = pan.view else { return }
        let translation = pan.translation(in: screenView).x, velocity = pan.velocity(in: screenView).x, width = screenView.bounds.width
        switch pan.state {
        case .began:
            screenView.window?.endEditing(true)
            slide = beginSlide(over: screenView)
            slide?.follow(translation: translation)
        case .changed:
            slide?.follow(translation: translation)
        case .ended:
            guard slide != nil else { return finish(translation: translation, velocity: velocity, width: width) }
            settle(goesBack: PhoneBackSwipeMotion.goesBack(translation: translation, velocity: velocity, width: width), velocity: velocity)
        case .cancelled, .failed:
            settle(goesBack: false, velocity: 0)
        default:
            break
        }
    }

    /// The page over a picture of the one it came from, or over a plain page when there is none that fits. Nil where
    /// something is presented over the list, which the pictures would lie under.
    private func beginSlide(over screenView: UIView) -> PhoneBackSlide? {
        guard let depthBehind, let pictures, let screen, screen.presentedViewController == nil,
              let navigation = screen.parent as? UINavigationController else { return nil }
        let kept = pictures.picture(atDepth: depthBehind)
        let picture = kept.picture(forPageOf: screenView.bounds.size, in: screenView.traitCollection)
        kept.drop()
        return PhoneBackSlide(over: screenView, in: navigation, under: picture, bar: nil)
    }

    private func settle(goesBack: Bool, velocity: CGFloat) {
        guard let slide else { return }
        slide.settle(goesBack: goesBack, velocity: velocity) { [weak self] in
            // A page that changed by itself meanwhile took the slide away.
            guard let self, self.slide === slide else { return }
            self.slide = nil
            guard goesBack else {
                if let picture = slide.underContent, let depthBehind { pictures?.picture(atDepth: depthBehind).keep(picture, takenIn: traitCollection) }
                slide.remove()
                return
            }
            goBack?()
            // SwiftUI draws the page gone back to on the next turns of the main queue; the picture then fades into it.
            DispatchQueue.main.async { DispatchQueue.main.async { slide.fadeAway {} } }
        }
    }

    /// Goes back at once when the finger was heading past the middle, where nothing slid. Apart from the recognizer, so a
    /// hosted test can swipe: a screen-edge pan takes no synthesized touch.
    func finish(translation: CGFloat, velocity: CGFloat, width: CGFloat) {
        guard PhoneBackSwipeMotion.goesBack(translation: translation, velocity: velocity, width: width) else { return }
        goBack?()
    }
}
#endif
