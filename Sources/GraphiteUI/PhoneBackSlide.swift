/**
 * File: PhoneBackSlide.swift
 * --------------------------
 * Layer: UI
 * Description: The pictures the iPhone's swipe back to the previous note slides: the note on top following the finger
 *              over a picture of the previous note taken when it was left, and the few such pictures kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import SwiftUI
import UIKit

/// Pictures of the notes last left on the phone, each taken as the note left the screen, and of the file list as a note
/// was opened from it, for the page under the swipe back. A picture is a snapshot view, which the system draws from
/// what was on screen without a copy in the app's memory; at most `capacity` notes are kept, the oldest dropped
/// first, and every picture on a memory warning.
final class PhoneNotePageSnapshots {
    static let capacity = 4
    private var pictures: [(path: VaultPath, picture: UIView)] = []
    /// The file list as it was last left. Taken by a swipe, and put back when the swipe stays.
    var fileListPicture: UIView?

    func store(_ picture: UIView, for path: VaultPath) {
        pictures.removeAll { entry in entry.path == path }
        pictures.append((path, picture))
        if pictures.count > Self.capacity { pictures.removeFirst(pictures.count - Self.capacity) }
    }

    /// The picture of `path`, which leaves the store: a view has one place at a time.
    func take(for path: VaultPath) -> UIView? {
        guard let index = pictures.firstIndex(where: { entry in entry.path == path }) else { return nil }
        return pictures.remove(at: index).picture
    }

    func removeAll() {
        pictures.removeAll()
        fileListPicture = nil
    }
}

/// The slide of one swipe back, laid over the navigation stack below its bar: the page under (the picture of the
/// previous note or of the file list, or a plain page without one), its dimming, and a picture of the note on top,
/// which follows the finger. The column itself does not move; the slide stays over the stack while the column changes
/// under it, and is taken away once what Back goes to shows, or once the note settles back.
@MainActor
final class PhoneBackSlide {
    /// The previous note, or nil when the swipe goes to the file list.
    let previous: VaultPath?
    /// The previous note's picture, given back to the store when the swipe stays, or the file list's view.
    private(set) var underContent: UIView?
    private let container = UIView()
    private let under = UIView()
    private let dimming = UIView()
    private let top: UIView
    /// The stack's bar, whose items fade out as the note slides away and back in with what Back goes to, as the
    /// system's swipe cross-fades them.
    private weak var navigationBar: UINavigationBar?

    init(over column: UIView, in navigation: UINavigationController, previous: VaultPath?, under underContent: UIView?) {
        self.previous = previous
        self.underContent = underContent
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
    }

    private var width: CGFloat { container.bounds.width }

    func follow(translation: CGFloat) { place(topOffset: PhoneBackSwipeMotion.topOffset(translation: translation, width: width)) }

    private func place(topOffset: CGFloat) {
        top.transform = CGAffineTransform(translationX: topOffset, y: 0)
        under.transform = CGAffineTransform(translationX: PhoneBackSwipeMotion.underOffset(topOffset: topOffset, width: width), y: 0)
        dimming.alpha = PhoneBackSwipeMotion.dimming(topOffset: topOffset, width: width)
        navigationBar?.alpha = PhoneBackSwipeMotion.barOpacity(topOffset: topOffset, width: width)
    }

    /// Slides the note away (`goesBack`) or back into place with the finger's speed, then calls `completion`.
    func settle(goesBack: Bool, velocity: CGFloat, completion: @escaping () -> Void) {
        let start = top.transform.tx
        let end = goesBack ? width : 0
        let relativeVelocity = GestureMotion.relativeVelocity(velocity: CGVector(dx: velocity, dy: 0), from: CGPoint(x: start, y: 0),
                                                              to: CGPoint(x: end, y: 0))
        guard let animation = GraphiteMotion.thrown(relativeVelocity: relativeVelocity) else {
            place(topOffset: end)
            completion()
            return
        }
        UIView.animate(animation, changes: { self.place(topOffset: end) }, completion: completion)
    }

    /// Fades the slide into the previous note, now drawn under it, and takes it away.
    func fadeAway(completion: @escaping () -> Void) {
        guard let animation = GraphiteMotion.animation(for: .control) else {
            remove()
            completion()
            return
        }
        UIView.animate(animation, changes: {
            self.container.alpha = 0
            self.navigationBar?.alpha = 1
        }, completion: {
            self.remove()
            completion()
        })
    }

    func remove() {
        navigationBar?.alpha = 1
        underContent?.removeFromSuperview()
        container.removeFromSuperview()
    }
}
/// Placed (invisibly) behind a phone's file list: takes a picture of the list as it is left for a note, while it is
/// still on screen, for the page under a swipe back from the first note (`PhoneBackSwipe`).
struct PhoneFileListPicture: UIViewRepresentable {
    let openFile: VaultPath?
    let isListInFront: Bool
    let pictures: PhoneNotePageSnapshots

    func makeUIView(context: Context) -> PictureTakerView {
        let view = PictureTakerView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: PictureTakerView, context: Context) {
        view.update(openFile: openFile, isListInFront: isListInFront, pictures: pictures)
    }

    final class PictureTakerView: UIView {
        private var lastOpenFile: VaultPath?
        private var wasListInFront = false

        /// A note opened from the list, or the list giving way to the note: SwiftUI has not drawn the change yet, so
        /// the list on screen is the one the note was opened from.
        func update(openFile: VaultPath?, isListInFront: Bool, pictures: PhoneNotePageSnapshots) {
            defer { lastOpenFile = openFile; wasListInFront = isListInFront }
            let isLeaving = (isListInFront && openFile != lastOpenFile && openFile != nil) || (wasListInFront && !isListInFront)
            guard isLeaving, let list = listView(), list.window != nil, let picture = list.snapshotView(afterScreenUpdates: false) else { return }
            pictures.fileListPicture = picture
        }

        /// The view of the controller at the bottom of the collapsed split view's stack: the file list's column.
        private func listView() -> UIView? {
            var responder: UIResponder? = self
            while let next = responder?.next, !(next is UIViewController) { responder = next }
            var controller = responder?.next as? UIViewController
            while let current = controller {
                if let navigation = current.parent as? UINavigationController, navigation.viewControllers.first === current { return current.view }
                controller = current.parent
            }
            return nil
        }
    }
}
#endif
