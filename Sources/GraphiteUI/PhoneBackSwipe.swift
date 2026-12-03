/**
 * File: PhoneBackSwipe.swift
 * --------------------------
 * Layer: UI
 * Description: The iPhone's swipe from the left edge of a document does what Back does: it slides the note away,
 *              following the finger, to the note a link was followed from, or to the file list from the note opened
 *              there (`PhoneBackTarget`).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import CoreGraphics
import GraphiteCore
import SwiftUI

/// The motion of the swipe back to the previous note, which follows the system's back swipe: the note moves with the
/// finger, the page under it comes in from a third of the width to the left, and the swipe goes back when the finger
/// was heading past the middle (its projected end, `GestureMotion`), however far it actually moved.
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

/// What the phone's swipe back asks of the window.
struct PhoneBackSwipeActions {
    /// Moves one step back in the tab's history; the swipe waits until the previous note is loaded.
    let goBack: @MainActor () async -> Void
    /// Records that the file list is in front, once the swipe has taken the stack back to it.
    let showFileList: () -> Void
}

/// Placed (invisibly) behind a phone's document column. It finds the navigation stack the column was pushed on and
/// gives the column a swipe from the left edge that goes where Back goes. With the bar's own back button hidden the
/// system's swipe no longer begins (checked in the simulator, 2026-12-01), so this swipe does both: to the previous
/// note over a picture of it taken as it was left, and to the file list over a picture of the list taken as a note
/// was opened from it (`PhoneNotePageSnapshots`, `PhoneFileListPicture`). The list's own view cannot be borrowed:
/// UIKit refuses a controller's view inside another controller's views.
struct PhoneBackSwipe: UIViewRepresentable {
    let currentPath: VaultPath?
    let target: PhoneBackTarget
    let pictures: PhoneNotePageSnapshots
    let actions: PhoneBackSwipeActions

    func makeUIView(context: Context) -> PhoneBackSwipeAnchorView {
        let view = PhoneBackSwipeAnchorView(pictures: pictures)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: PhoneBackSwipeAnchorView, context: Context) {
        view.update(currentPath: currentPath, target: target, actions: actions)
    }

    static func dismantleUIView(_ view: PhoneBackSwipeAnchorView, coordinator: ()) { view.detach() }
}

final class PhoneBackSwipeAnchorView: UIView, UIGestureRecognizerDelegate {
    private var target = PhoneBackTarget.fileList
    private var actions: PhoneBackSwipeActions?
    private var shownPath: VaultPath?
    private let edgePan = UIScreenEdgePanGestureRecognizer()
    private let snapshots: PhoneNotePageSnapshots
    private weak var column: UIViewController?
    private weak var navigation: UINavigationController?
    /// The slide on screen, from the swipe's start until what Back goes to shows, or the note settles back.
    private var slide: PhoneBackSlide?
    /// Whether the touch the swipe follows came down in the edge region (`PhoneBackSwipeMotion.beginsInEdgeRegion`).
    private var touchBeganInEdgeRegion = false

    init(pictures: PhoneNotePageSnapshots) {
        snapshots = pictures
        super.init(frame: .zero)
        edgePan.edges = .left
        edgePan.delegate = self
        edgePan.addTarget(self, action: #selector(edgePanned(_:)))
        NotificationCenter.default.addObserver(self, selector: #selector(dropPictures), name: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil)
    }

    @objc private func dropPictures() { snapshots.removeAll() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(currentPath: VaultPath?, target: PhoneBackTarget, actions: PhoneBackSwipeActions) {
        if currentPath != shownPath {
            // The note being left is still on screen: SwiftUI has not drawn the new one yet.
            if let shownPath, slide == nil, let columnView = column?.view, columnView.window != nil,
               let picture = columnView.snapshotView(afterScreenUpdates: false) {
                snapshots.store(picture, for: shownPath)
            }
            shownPath = currentPath
        }
        self.target = target
        self.actions = actions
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

    /// Takes the swipe away, as when the window no longer uses the phone's Back.
    func detach() {
        edgePan.view?.removeGestureRecognizer(edgePan)
        slide?.remove()
        slide = nil
        snapshots.removeAll()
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
        let translation = pan.translation(in: columnView).x
        switch pan.state {
        case .began:
            columnView.window?.endEditing(true)
            slide = beginSlide(over: columnView)
            slide?.follow(translation: translation)
        case .changed:
            slide?.follow(translation: translation)
        case .ended:
            let velocity = pan.velocity(in: columnView).x
            finish(goesBack: PhoneBackSwipeMotion.goesBack(translation: translation, velocity: velocity, width: columnView.bounds.width),
                   velocity: velocity)
        case .cancelled, .failed:
            finish(goesBack: false, velocity: 0)
        default:
            break
        }
    }

    /// The slide over the column: the previous note's picture under it, or the file list, the stack's first screen.
    private func beginSlide(over columnView: UIView) -> PhoneBackSlide? {
        guard let navigation else { return nil }
        switch target {
        case .previousNote(let previous):
            return PhoneBackSlide(over: columnView, in: navigation, previous: previous, under: snapshots.take(for: previous))
        case .fileList:
            let picture = snapshots.fileListPicture
            snapshots.fileListPicture = nil
            return PhoneBackSlide(over: columnView, in: navigation, previous: nil, under: picture)
        }
    }

    private func finish(goesBack: Bool, velocity: CGFloat) {
        guard let slide else { return }
        slide.settle(goesBack: goesBack, velocity: velocity) { [weak self] in
            guard let self else { return }
            guard goesBack, let actions else {
                if let picture = slide.underContent {
                    if let previous = slide.previous { snapshots.store(picture, for: previous) } else { snapshots.fileListPicture = picture }
                }
                slide.remove()
                self.slide = nil
                return
            }
            if slide.previous == nil {
                showFileList(after: slide, actions: actions)
            } else {
                Task { @MainActor [weak self] in
                    await actions.goBack()
                    // SwiftUI draws the previous note at the end of this turn of the main queue; on the next one the
                    // picture of it fades into it.
                    DispatchQueue.main.async { slide.fadeAway { self?.slide = nil } }
                }
            }
        }
    }

    /// The list's picture slid fully in: the window asks for the file list as Back's tap does, so SwiftUI's compact
    /// column and the stack (taken back by `CompactFileListReveal`) change together, under the picture; once the stack
    /// is back at the list, the picture fades into it.
    private func showFileList(after slide: PhoneBackSlide, actions: PhoneBackSwipeActions) {
        // The column, with this view, leaves the window as the stack goes back: the slide is no longer this view's.
        self.slide = nil
        actions.showFileList()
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
