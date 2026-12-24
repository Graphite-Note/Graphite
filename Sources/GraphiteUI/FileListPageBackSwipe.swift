/**
 * File: FileListPageBackSwipe.swift
 * ---------------------------------
 * Layer: UI
 * Description: The swipe from the left edge of a list shown in place of a phone's files (Tags, Properties, Calendar, a plugin's
 *              view) and of a search started from one: it goes back as the bar's back button does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Placed (invisibly) behind a phone's list while such a list is in front, and only then: over the files there is nowhere to go
/// back to, and their rows keep every swipe. The list is the navigation stack's first screen, so the system has no swipe for it.
/// It goes back once the finger lifts, by the measure of the note's own swipe (`PhoneBackSwipe`), without moving the list under
/// the finger: the lists are one screen whose content changes, with no page beneath to uncover.
struct FileListPageBackSwipe: UIViewRepresentable {
    let goBack: () -> Void

    func makeUIView(context: Context) -> FileListPageBackSwipeView {
        let view = FileListPageBackSwipeView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: FileListPageBackSwipeView, context: Context) { view.goBack = goBack }

    static func dismantleUIView(_ view: FileListPageBackSwipeView, coordinator: ()) { view.detach() }
}

final class FileListPageBackSwipeView: UIView, UIGestureRecognizerDelegate {
    var goBack: (() -> Void)?
    private let edgePan = UIScreenEdgePanGestureRecognizer()
    /// The list's screen, which the swipe is on.
    private weak var screen: UIViewController?
    /// Whether the touch the swipe follows came down in the edge region (`PhoneBackSwipeMotion.beginsInEdgeRegion`).
    private var touchBeganInEdgeRegion = false

    init() {
        super.init(frame: .zero)
        edgePan.edges = .left
        edgePan.delegate = self
        edgePan.addTarget(self, action: #selector(edgePanned(_:)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let screen = enclosingScreen() else { return detach() }
        self.screen = screen
        if edgePan.view !== screen.view { screen.view.addGestureRecognizer(edgePan) }
    }

    func detach() { edgePan.view?.removeGestureRecognizer(edgePan) }

    /// The controller of the list's screen in its navigation stack, or the nearest one where there is no stack.
    private func enclosingScreen() -> UIViewController? {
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

    // MARK: The swipe

    /// Not under a sheet or a menu; the search field's own controller, presented while a search shows its results, is neither.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === edgePan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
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
        guard pan.state == .ended, let screenView = pan.view else { return }
        finish(translation: pan.translation(in: screenView).x, velocity: pan.velocity(in: screenView).x, width: screenView.bounds.width)
    }

    /// Goes back when the finger was heading past the middle. Apart from the recognizer, so a hosted test can swipe: a
    /// screen-edge pan takes no synthesized touch.
    func finish(translation: CGFloat, velocity: CGFloat, width: CGFloat) {
        guard PhoneBackSwipeMotion.goesBack(translation: translation, velocity: velocity, width: width) else { return }
        goBack?()
    }
}
#endif
