/**
 * File: PhoneBackSlide.swift
 * --------------------------
 * Layer: UI
 * Description: The pictures the iPhone's swipe from the left edge slides as it goes Home: the note on top following
 *              the finger over a picture of the file list taken when a note was opened from it.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import SwiftUI
import UIKit

/// The picture of the file list as a note was last opened from it, for the page under the swipe from the left edge,
/// which goes Home. It is a snapshot view, which the system draws from what was on screen without a copy in the app's
/// memory, dropped on a memory warning. Notes' own pictures are no longer kept: the swipe never goes to the previous
/// note since Back became the previous note and the swipe Home (2026-12-04).
final class PhoneFileListSnapshot {
    /// The file list as it was last left. Taken by a swipe, and put back when the swipe stays.
    private(set) var picture: UIView?
    /// The list's top bar as it was then, with the bar's frame in the stack's view. The slide covers the column only,
    /// below the bar, so without it the top stayed empty from the note's bar fading out until the list itself came.
    private(set) var barPicture: UIView?
    /// What the picture was taken in: light or dark, and the text's size. The list looks another way in any other.
    private var userInterfaceStyle = UIUserInterfaceStyle.unspecified
    private var textSize = UIContentSizeCategory.unspecified

    func keep(_ picture: UIView, bar: UIView? = nil, takenIn traits: UITraitCollection) {
        self.picture = picture
        barPicture = bar
        userInterfaceStyle = traits.userInterfaceStyle
        textSize = traits.preferredContentSizeCategory
    }

    func drop() {
        picture = nil
        barPicture = nil
    }

    /// The picture for a page of `size`, nil when the list would look another way by now: the phone was turned, or its
    /// appearance or text size changed while the note was open. The page under the note is plain then.
    func picture(forPageOf size: CGSize, in traits: UITraitCollection) -> UIView? {
        guard let picture, abs(picture.bounds.width - size.width) < 1, userInterfaceStyle == traits.userInterfaceStyle,
              textSize == traits.preferredContentSizeCategory else { return nil }
        return picture
    }
}

/// The view a slide draws in, told apart from the stack's own views (`PhoneBackSlide.covers`).
private final class PhoneBackSlideCover: UIView {}

/// The slide of one swipe, laid over the navigation stack below its bar: the page under (the picture of the file list,
/// or a plain page without one), its dimming, and a picture of the note on top, which follows the finger. The column
/// itself does not move; the slide stays over the stack while the column changes under it, and is taken away once the
/// list shows, or once the note settles back.
@MainActor
final class PhoneBackSlide {
    /// The file list's picture, given back to the snapshot when the swipe stays.
    private(set) var underContent: UIView?
    /// The file list's bar, over the stack's bar, which it fades in over as the note slides away.
    let barPicture: UIView?
    private let container = PhoneBackSlideCover()
    private let under = UIView()
    private let dimming = UIView()
    private let top: UIView
    /// The stack's bar, whose items fade out as the note slides away and back in with the file list's, as the system's
    /// swipe cross-fades them.
    private weak var navigationBar: UINavigationBar?
    /// Counts the settles begun and stopped, so one a finger caught does not end as if it had run to its place.
    private var settleCount = 0
    private var isSettling = false

    init(over column: UIView, in navigation: UINavigationController, under underContent: UIView?,
         bar barPicture: UIView?) {
        self.underContent = underContent
        self.barPicture = barPicture
        top = column.snapshotView(afterScreenUpdates: false) ?? UIView()
        container.frame = column.convert(column.bounds, to: navigation.view)
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.backgroundColor = .systemBackground
        container.clipsToBounds = true
        // Touches stop here while the slide is up, so nothing under it is tapped halfway through.
        container.isUserInteractionEnabled = true
        container.accessibilityElementsHidden = true
        under.frame = container.bounds
        under.backgroundColor = .systemBackground
        if let underContent {
            underContent.frame = under.bounds
            under.addSubview(underContent)
        }
        dimming.frame = container.bounds
        dimming.backgroundColor = .black
        top.frame = container.bounds
        top.backgroundColor = .systemBackground
        top.layer.shadowColor = UIColor.black.cgColor
        top.layer.shadowOpacity = 0.12
        top.layer.shadowRadius = 10
        top.layer.shadowOffset = .zero
        top.layer.shadowPath = UIBezierPath(rect: CGRect(x: 0, y: 0, width: 1, height: container.bounds.height)).cgPath
        under.clipsToBounds = true
        container.addSubview(under)
        container.addSubview(dimming)
        container.addSubview(top)
        navigation.view.insertSubview(container, belowSubview: navigation.navigationBar)
        navigationBar = navigation.navigationBar
        if let barPicture {
            barPicture.alpha = 0
            barPicture.isUserInteractionEnabled = false
            barPicture.accessibilityElementsHidden = true
            navigation.view.insertSubview(barPicture, aboveSubview: navigation.navigationBar)
        }
    }

    private var width: CGFloat { container.bounds.width }
    /// Everything the slide draws, over the stack; for tests.
    var view: UIView { container }

    /// Where the note on top is, as it was last placed.
    var topOffset: CGFloat { top.transform.tx }

    /// Lets a finger catch the note while it settles: the slide covers the column then, so the edge swipe gets no touch.
    func add(_ recognizer: UIGestureRecognizer) { container.addGestureRecognizer(recognizer) }

    /// Stops the note where it is on screen while it settles, for the finger that caught it; nil when it was not settling.
    func stopSettling() -> CGFloat? {
        guard isSettling else { return nil }
        isSettling = false
        settleCount += 1
        let shownOffset = top.layer.presentation().map { shown in shown.affineTransform().tx } ?? topOffset
        for view in [top, under, dimming] { view.layer.removeAllAnimations() }
        barPicture?.layer.removeAllAnimations()
        navigationBar?.layer.removeAllAnimations()
        place(topOffset: shownOffset)
        return shownOffset
    }

    func follow(translation: CGFloat) { place(topOffset: PhoneBackSwipeMotion.topOffset(translation: translation, width: width)) }

    private func place(topOffset: CGFloat) {
        top.transform = CGAffineTransform(translationX: topOffset, y: 0)
        under.transform = CGAffineTransform(translationX: PhoneBackSwipeMotion.underOffset(topOffset: topOffset, width: width), y: 0)
        dimming.alpha = PhoneBackSwipeMotion.dimming(topOffset: topOffset, width: width)
        let barOpacity = PhoneBackSwipeMotion.barOpacity(topOffset: topOffset, width: width)
        navigationBar?.alpha = barOpacity
        barPicture?.alpha = 1 - barOpacity
    }

    /// Slides the note away (`goesBack`) or back into place with the finger's speed, then calls `completion`, unless a
    /// finger caught it on the way (`stopSettling`).
    func settle(goesBack: Bool, velocity: CGFloat, completion: @escaping () -> Void) {
        let start = top.transform.tx
        let end = goesBack ? width : 0
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity, dy: 0), from: CGPoint(x: start, y: 0),
                                                              to: CGPoint(x: end, y: 0))
        let spring = goesBack ? GraphiteMotion.thrownAway(relativeVelocity: relativeVelocity) : GraphiteMotion.thrown(relativeVelocity: relativeVelocity)
        guard let animation = spring else {
            place(topOffset: end)
            completion()
            return
        }
        settleCount += 1
        isSettling = true
        let settle = settleCount
        UIView.animate(animation, changes: { self.place(topOffset: end) }, completion: { [weak self] in
            guard let self, settle == settleCount else { return }
            isSettling = false
            completion()
        })
    }

    /// Fades the slide into the file list, now drawn under it, and takes it away.
    func fadeAway(completion: @escaping () -> Void) {
        guard let animation = GraphiteMotion.animation(for: .control) else {
            remove()
            completion()
            return
        }
        // The list under the picture is ready: touches go to it while the picture fades.
        container.isUserInteractionEnabled = false
        // With the list's bar pictured over it, the stack's bar comes back underneath unseen, and the picture fades off it.
        if barPicture != nil { navigationBar?.alpha = 1 }
        UIView.animate(animation, changes: {
            self.container.alpha = 0
            self.barPicture?.alpha = 0
            self.navigationBar?.alpha = 1
        }, completion: {
            self.remove()
            completion()
        })
    }

    /// Whether a slide lies over `navigation`'s stack, so that what the stack does under it is not seen.
    static func covers(_ navigation: UINavigationController) -> Bool {
        navigation.view.subviews.contains { view in view is PhoneBackSlideCover }
    }

    func remove() {
        navigationBar?.alpha = 1
        underContent?.removeFromSuperview()
        barPicture?.removeFromSuperview()
        container.removeFromSuperview()
    }
}
/// Placed (invisibly) behind a phone's file list: takes a picture of the list as it is left for a note, while it is
/// still on screen, for the page under the swipe Home from a note (`PhoneBackSwipe`).
struct PhoneFileListPicture: UIViewRepresentable {
    let openFile: VaultPath?
    let isListInFront: Bool
    let snapshot: PhoneFileListSnapshot

    func makeUIView(context: Context) -> PictureTakerView {
        let view = PictureTakerView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: PictureTakerView, context: Context) {
        view.update(openFile: openFile, isListInFront: isListInFront, snapshot: snapshot)
    }

    final class PictureTakerView: UIView {
        private var lastOpenFile: VaultPath?
        private var wasListInFront = false

        /// A note opened from the list, or the list giving way to the note: SwiftUI has not drawn the change yet, so
        /// the list on screen is the one the note was opened from.
        func update(openFile: VaultPath?, isListInFront: Bool, snapshot: PhoneFileListSnapshot) {
            defer { lastOpenFile = openFile; wasListInFront = isListInFront }
            let isLeaving = (isListInFront && openFile != lastOpenFile && openFile != nil) || (wasListInFront && !isListInFront)
            guard isLeaving, let (list, navigation) = listInStack(), list.window != nil,
                  let picture = list.snapshotView(afterScreenUpdates: false) else { return }
            snapshot.keep(picture, bar: barPicture(of: navigation), takenIn: list.traitCollection)
        }

        /// The stack's bar as it is on screen, placed where it is in the stack's view; nil without a bar.
        private func barPicture(of navigation: UINavigationController) -> UIView? {
            let frame = navigation.navigationBar.frame
            guard !navigation.isNavigationBarHidden, frame.height > 0,
                  let picture = navigation.view.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
            picture.frame = frame
            return picture
        }

        /// The view of the controller at the bottom of the collapsed split view's stack, the file list's column, with
        /// that stack.
        private func listInStack() -> (UIView, UINavigationController)? {
            var responder: UIResponder? = self
            while let next = responder?.next, !(next is UIViewController) { responder = next }
            var controller = responder?.next as? UIViewController
            while let current = controller {
                if let navigation = current.parent as? UINavigationController, navigation.viewControllers.first === current {
                    return (current.view, navigation)
                }
                controller = current.parent
            }
            return nil
        }
    }
}
#endif
