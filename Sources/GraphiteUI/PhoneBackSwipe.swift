/**
 * File: PhoneBackSwipe.swift
 * --------------------------
 * Layer: UI
 * Description: The iPhone's swipe from the left edge of a document goes Home: it slides the note away, following the
 *              finger, over a picture of the file list, which then comes to the front at the vault's root.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 30/12/2026
 */

import CoreGraphics
import SwiftUI

/// The motion of the swipe from the left edge, which follows the system's back swipe: the note moves with the finger,
/// the file list under it comes in from a third of the width to the left, and the swipe goes when the finger was
/// heading past the middle (its projected end, `GestureMotion`), however far it actually moved.
enum PhoneBackSwipeMotion {
    /// How far left of its place the page under starts, as a share of the width.
    static let underParallax: CGFloat = 0.3
    /// How dark the page under is at the start of the swipe; it clears as the note slides away.
    static let underDimming: CGFloat = 0.1

    /// Whether a swipe let go `translation` points from where it started, moving at `velocity` points a second, goes
    /// back. A flick back toward the edge stays, wherever the finger is.
    static func goesBack(translation: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        guard width > 0, velocity > -50 else { return false }
        let projectedEnd = translation + GestureMotion.projectedDistance(velocity: velocity)
        return projectedEnd > width / 2
    }

    /// How far the note on top has moved: with the finger, never left of its place nor past the width.
    static func topOffset(translation: CGFloat, width: CGFloat) -> CGFloat { min(max(translation, 0), width) }

    /// Where the page under is for the note on top at `topOffset`.
    static func underOffset(topOffset: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return -width * underParallax * (1 - topOffset / width)
    }

    /// The opacity of the bar's items for the note on top at `topOffset`: gone by the time the note is half away.
    static func barOpacity(topOffset: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return 1 - min(max(topOffset / (width / 2), 0), 1)
    }

    /// How far from the left edge a touch may come down and still start the swipe: the edge region of the system's own
    /// swipe back.
    static let edgeRegionWidth: CGFloat = 20

    /// Whether a touch that came down `x` points from the window's left edge may be the swipe. Only such a touch makes
    /// the column's own pans (scrolling, a PDF's or a canvas's) wait for the swipe to fail; a touch anywhere else
    /// never waits.
    static func beginsInEdgeRegion(x: CGFloat) -> Bool { x >= 0 && x <= edgeRegionWidth }

    /// The page under's dimming for the note on top at `topOffset`.
    static func dimming(topOffset: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return underDimming * (1 - min(max(topOffset / width, 0), 1))
    }
}

#if canImport(UIKit)
import UIKit

/// Placed (invisibly) behind a phone's document column. It finds the navigation stack the column was pushed on and
/// gives the column a swipe from the left edge that goes Home, always over the file list's picture, never to the
/// previous note, which is Back's (decided 2026-12-04: "swipe should be home"). With the bar's own back button hidden the
/// system's swipe no longer begins (checked in the simulator, 2026-12-01), so this swipe takes its place, with the
/// system's motion: the note slides away over a picture of the list taken as a note was opened from it
/// (`PhoneFileListSnapshot`, `PhoneFileListPicture`). The list's own view cannot be borrowed: UIKit refuses a
/// controller's view inside another controller's views.
struct PhoneBackSwipe: UIViewRepresentable {
    let fileListSnapshot: PhoneFileListSnapshot
    /// Home, once the swipe has slid the note away: the window brings the file list to the front at the vault's root.
    let goHome: () -> Void

    func makeUIView(context: Context) -> PhoneBackSwipeAnchorView {
        let view = PhoneBackSwipeAnchorView(fileListSnapshot: fileListSnapshot)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: PhoneBackSwipeAnchorView, context: Context) {
        view.update(goHome: goHome)
    }

    static func dismantleUIView(_ view: PhoneBackSwipeAnchorView, coordinator: ()) { view.detach() }
}

final class PhoneBackSwipeAnchorView: UIView, UIGestureRecognizerDelegate {
    private var goHome: (() -> Void)?
    private let edgePan = UIScreenEdgePanGestureRecognizer()
    private let fileListSnapshot: PhoneFileListSnapshot
    private weak var column: UIViewController?
    private weak var navigation: UINavigationController?
    /// The slide on screen, from the swipe's start until the file list shows, or the note settles back.
    private var slide: PhoneBackSlide?
    /// Whether the note is held or still on its way; for tests.
    var isSliding: Bool { slide != nil }
    /// The view laid over the stack while the note slides; for tests.
    var slideView: UIView? { slide?.view }
    /// The file list's bar pictured over the stack's while the note slides; for tests.
    var barPictureView: UIView? { slide?.barPicture }
    /// Where the note was as a finger caught it while it settled, until that finger lifts.
    private var caughtOffset: CGFloat?
    /// Whether the touch the swipe follows came down in the edge region (`PhoneBackSwipeMotion.beginsInEdgeRegion`).
    private var touchBeganInEdgeRegion = false

    init(fileListSnapshot: PhoneFileListSnapshot) {
        self.fileListSnapshot = fileListSnapshot
        super.init(frame: .zero)
        edgePan.edges = .left
        edgePan.delegate = self
        edgePan.addTarget(self, action: #selector(edgePanned(_:)))
        NotificationCenter.default.addObserver(self, selector: #selector(dropPicture), name: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil)
    }

    @objc private func dropPicture() { fileListSnapshot.drop() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(goHome: @escaping () -> Void) {
        self.goHome = goHome
        attach()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { slide?.remove(); slide = nil; return }
        attach()
        // The column joins the navigation stack after its views join the window.
        DispatchQueue.main.async { [weak self] in self?.attach() }
    }

    /// Adds the edge swipe to the column; again on each update, as the stack can change.
    private func attach() {
        guard window != nil, let (column, navigation) = columnInNavigationStack() else { return }
        if edgePan.view !== column.view {
            edgePan.view?.removeGestureRecognizer(edgePan)
            column.view.addGestureRecognizer(edgePan)
        }
        self.column = column
        self.navigation = navigation
    }

    /// Takes the swipe away, as when the window no longer uses the phone's Back and Home.
    func detach() {
        edgePan.view?.removeGestureRecognizer(edgePan)
        slide?.remove()
        slide = nil
        fileListSnapshot.drop()
    }

    // MARK: The swipe

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgePan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        guard slide == nil, let column, let navigation, navigation.viewControllers.count > 1 else { return false }
        return navigation.topViewController === column && navigation.transitionCoordinator == nil && column.presentedViewController == nil
    }

    /// The swipe takes only touches that come down in the edge region; any other touch never reaches it, so nothing
    /// waits for it.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === edgePan else { return true }
        let isInEdgeRegion = PhoneBackSwipeMotion.beginsInEdgeRegion(x: touch.location(in: touch.window).x)
        if edgePan.numberOfTouches == 0 { touchBeganInEdgeRegion = isInEdgeRegion }
        return isInEdgeRegion
    }

    /// The column's own pans wait until a touch in the edge region is known not to be the swipe; a touch elsewhere
    /// never makes them wait.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgePan, touchBeganInEdgeRegion, otherRecognizer !== edgePan, otherRecognizer is UIPanGestureRecognizer,
              let columnView = column?.view, let otherView = otherRecognizer.view else { return false }
        return otherView.isDescendant(of: columnView)
    }

    @objc private func edgePanned(_ pan: UIScreenEdgePanGestureRecognizer) {
        guard let columnView = column?.view else { return }
        follow(state: pan.state, translation: pan.translation(in: columnView).x, velocity: pan.velocity(in: columnView).x)
    }

    /// Follows the swipe from its state and the finger's horizontal travel and speed in the column, in points and points
    /// a second: the slide starts, follows the finger, and goes Home or settles back when the finger lifts. Apart from
    /// the recognizer, so a hosted test can swipe: a screen-edge pan takes no synthesized touch.
    func follow(state: UIGestureRecognizer.State, translation: CGFloat, velocity: CGFloat) {
        guard let columnView = column?.view else { return }
        switch state {
        case .began:
            columnView.window?.endEditing(true)
            slide = beginSlide(over: columnView)
            slide?.follow(translation: translation)
        case .changed:
            slide?.follow(translation: translation)
        case .ended:
            finish(goesHome: PhoneBackSwipeMotion.goesBack(translation: translation, velocity: velocity, width: columnView.bounds.width),
                   velocity: velocity)
        case .cancelled, .failed:
            finish(goesHome: false, velocity: 0)
        default:
            break
        }
    }

    @objc private func settlingNotePanned(_ pan: UIPanGestureRecognizer) {
        guard let container = pan.view else { return }
        followCaught(state: pan.state, translation: pan.translation(in: container).x, velocity: pan.velocity(in: container).x)
    }

    /// Follows a finger that caught the note while it settled, back or away, from where it caught it: as the system's own
    /// swipe back can be caught. Not once the note has gone and the list is coming to the front.
    func followCaught(state: UIGestureRecognizer.State, translation: CGFloat, velocity: CGFloat) {
        if state == .began { caughtOffset = slide?.stopSettling() }
        guard let caughtOffset else { return }
        follow(state: state == .began ? .changed : state, translation: caughtOffset + translation, velocity: velocity)
        if state == .ended || state == .cancelled || state == .failed { self.caughtOffset = nil }
    }

    /// The slide over the column, with the file list, the stack's first screen, under it.
    private func beginSlide(over columnView: UIView) -> PhoneBackSlide? {
        guard let navigation else { return nil }
        let picture = fileListSnapshot.picture(forPageOf: columnView.bounds.size, in: columnView.traitCollection)
        let bar = picture == nil ? nil : fileListSnapshot.barPicture
        fileListSnapshot.drop()
        let slide = PhoneBackSlide(over: columnView, in: navigation, under: picture, bar: bar)
        slide.add(UIPanGestureRecognizer(target: self, action: #selector(settlingNotePanned(_:))))
        return slide
    }

    private func finish(goesHome: Bool, velocity: CGFloat) {
        guard let slide else { return }
        slide.settle(goesBack: goesHome, velocity: velocity) { [weak self] in
            guard let self else { return }
            guard goesHome, let goHome else {
                if let picture = slide.underContent { fileListSnapshot.keep(picture, bar: slide.barPicture, takenIn: traitCollection) }
                slide.remove()
                self.slide = nil
                return
            }
            showFileList(after: slide, goHome: goHome)
        }
    }

    /// The list's picture slid fully in: the window goes Home as the Home button does, so SwiftUI's compact column and
    /// the stack (taken back by `CompactFileListReveal`) change together, under the picture; once the stack is back at
    /// the list, the picture fades into it.
    private func showFileList(after slide: PhoneBackSlide, goHome: () -> Void) {
        // The column, with this view, leaves the window as the stack goes back: the slide is no longer this view's.
        self.slide = nil
        goHome()
        Self.fadeAway(slide, onceBackAtFileListIn: navigation, turnsLeft: Self.turnsToWaitForTheStack)
    }

    /// How many turns of the main queue the picture waits for the stack to start going back: SwiftUI takes the request
    /// at the end of the first, `CompactFileListReveal` pops on the next.
    private static let turnsToWaitForTheStack = 8

    /// Fades the slide once the stack is at the file list: after the pop's animation when one runs, at once when the
    /// stack is already there or never went back (the picture never stays).
    private static func fadeAway(_ slide: PhoneBackSlide, onceBackAtFileListIn navigation: UINavigationController?, turnsLeft: Int) {
        if let coordinator = navigation?.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in slide.fadeAway {} }
        } else if turnsLeft == 0 || navigation == nil || navigation?.viewControllers.count == 1 {
            slide.fadeAway {}
        } else {
            DispatchQueue.main.async { fadeAway(slide, onceBackAtFileListIn: navigation, turnsLeft: turnsLeft - 1) }
        }
    }

    /// The column controller pushed on a navigation stack (the collapsed split view's), with that stack.
    private func columnInNavigationStack() -> (UIViewController, UINavigationController)? {
        var responder: UIResponder? = self
        while let next = responder?.next, !(next is UIViewController) { responder = next }
        var controller = responder?.next as? UIViewController
        while let current = controller {
            if let navigation = current.parent as? UINavigationController,
               let index = navigation.viewControllers.firstIndex(of: current), index > 0 {
                return (current, navigation)
            }
            controller = current.parent
        }
        return nil
    }
}
#endif
