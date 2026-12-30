/**
 * File: SidebarOverDocumentUpright.swift
 * --------------------------------------
 * Layer: UI
 * Description: How an iPad window's split view shows its sidebar: over the documents while the window is taller than
 *              wide, as Notes and Files show theirs, and beside them while it is wider than tall; and how a phone's
 *              file list is brought back to the front when asked for.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 30/12/2026
 */

#if os(iOS)
import SwiftUI
import UIKit

/// Shows the window's sidebar over the documents while the window is taller than wide, and leaves the split view's own
/// choice, beside them, while it is wider than tall. Upright the documents keep the window's whole width whether the
/// sidebar is shown or not: on the physical 11-inch iPad (2026-11-05) the sidebar stood beside an upright PDF, which was
/// left 514 of the window's 834 points, and the Pencil bar folded its colors into a scrolling strip (HUNT-317).
///
/// SwiftUI has no style that is one thing upright and another sideways, and switching between two styles would build
/// the split view, and every document in it, again at each turn of the iPad. This sets the split behavior of the
/// `UISplitViewController` SwiftUI shows the columns in, which keeps them.
struct SidebarOverDocumentUpright: UIViewControllerRepresentable {
    let isWindowTallerThanWide: Bool

    func makeUIViewController(context: Context) -> SplitBehaviorController {
        let controller = SplitBehaviorController()
        controller.showsSidebarOverDocuments = isWindowTallerThanWide
        return controller
    }

    func updateUIViewController(_ controller: SplitBehaviorController, context: Context) {
        controller.showsSidebarOverDocuments = isWindowTallerThanWide
    }

    /// An empty controller inside the documents' column, which sets the behavior of the split view around it whenever
    /// the window's shape changes, the column is laid out, or anything sets the behavior back. Showing the sidebar makes
    /// SwiftUI set the split view's behavior back to automatic, which put it beside an upright PDF; undoing that only at
    /// the column's next layout lost the race now and then (the hosted test failed on some runs and passed on others,
    /// 2026-11-11), so the behavior is also watched and set again at once.
    final class SplitBehaviorController: UIViewController {
        var showsSidebarOverDocuments = false {
            didSet { if showsSidebarOverDocuments != oldValue { applySplitBehavior() } }
        }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            applySplitBehavior()
        }

        /// Watches the split view's preferred behavior, which SwiftUI sets on its own updates.
        private var splitBehaviorObservation: NSKeyValueObservation?
        /// Watches the visibility of the split view's sidebar button, which SwiftUI sets back at every turn.
        private var sidebarButtonObservation: NSKeyValueObservation?
        private weak var observedSplitViewController: UISplitViewController?

        private func watchSplitBehavior(of splitViewController: UISplitViewController) {
            guard observedSplitViewController !== splitViewController else { return }
            observedSplitViewController = splitViewController
            // The split view's behavior is set on the main thread; it is set again there at once.
            splitBehaviorObservation = splitViewController.observe(\.preferredSplitBehavior) { [weak self] _, _ in
                Task { @MainActor in self?.applySplitBehavior() }
            }
            if #unavailable(iOS 27) {
                sidebarButtonObservation = splitViewController.observe(\.displayModeButtonVisibility) { [weak self] _, _ in
                    Task { @MainActor in self?.applySplitBehavior() }
                }
            }
        }

        override func viewWillLayoutSubviews() {
            super.viewWillLayoutSubviews()
            applySplitBehavior()
        }

        /// Before iOS 27 a split view left to decide by itself took the Show Sidebar button away when an iPad with the file
        /// list beside the documents was turned upright, and nothing brought the files back (iPadOS 26.5). Where the button
        /// was removed, in Library mode, its visibility is `never` and stays so.
        private func keepSidebarButton(of splitViewController: UISplitViewController) {
            guard #unavailable(iOS 27), splitViewController.displayModeButtonVisibility == .automatic else { return }
            splitViewController.displayModeButtonVisibility = .always
        }

        /// The behavior the split view had before it was set to show the sidebar over the documents: SwiftUI's own,
        /// which sideways puts the sidebar beside them.
        private var behaviorBesideDocuments: UISplitViewController.SplitBehavior?

        /// Over the documents upright; sideways the behavior SwiftUI gave the split view. A phone's split view is one
        /// stack and has no behavior to set.
        private func applySplitBehavior() {
            guard let splitViewController, !splitViewController.isCollapsed else { return }
            watchSplitBehavior(of: splitViewController)
            keepSidebarButton(of: splitViewController)
            let current = splitViewController.preferredSplitBehavior
            if showsSidebarOverDocuments {
                guard current != .overlay else { return }
                behaviorBesideDocuments = current
                splitViewController.preferredSplitBehavior = .overlay
            } else if let behaviorBesideDocuments, current != behaviorBesideDocuments {
                splitViewController.preferredSplitBehavior = behaviorBesideDocuments
            }
        }
    }
}

/// What the window knows about the stack a phone's collapsed split view shows, to tell a tap on Back from SwiftUI's own
/// report of the column in front.
@MainActor
final class CompactColumnStack {
    fileprivate weak var revealController: CompactFileListReveal.RevealController?
    /// Whether the window itself asked for the file list, whose change of the compact column is on its way.
    private var isFileListAskedByWindow = false
    /// Whether the window asked for the file list and the stack has not taken the documents' column away yet.
    private var isFileListOnItsWay = false
    /// Whether the window asked for the document while the stack showed the list or was still to go to it.
    private var isDocumentOnItsWay = false

    func fileListAsked(isColumnChanging: Bool) {
        if isColumnChanging {
            isFileListAskedByWindow = true
            isFileListOnItsWay = true
        }
        isDocumentOnItsWay = false
    }

    func documentAsked() {
        isDocumentOnItsWay = isFileListOnItsWay || !isDocumentAtRestInFront
        isFileListAskedByWindow = false
        isFileListOnItsWay = false
    }

    fileprivate func documentAppeared() {
        isDocumentOnItsWay = false
    }

    fileprivate func documentDisappeared() {
        isFileListOnItsWay = false
    }

    /// The compact column became the file list. False for a report nobody asked for while the document is still on its
    /// way in: SwiftUI, asked for the list and then for a note within the same moment, goes to the list first and reports
    /// that. A tap on Back and a swipe need the document in front.
    func isFileListWanted() -> Bool {
        defer {
            isFileListAskedByWindow = false
            isDocumentOnItsWay = false
        }
        return isFileListAskedByWindow || !isDocumentOnItsWay || isDocumentAtRestInFront
    }

    /// The documents' column is in no stack while the list covers it.
    private var isDocumentAtRestInFront: Bool {
        guard let stack = revealController?.collapsedStack else { return false }
        return stack.viewControllers.count > 1 && stack.transitionCoordinator == nil
    }
}

/// Brings a phone's file list to the front when asked: a search, a tag or "Reveal current file" asked for while a note
/// is in front. On a phone the split view is collapsed into one navigation stack, the note pushed over the file list.
/// Setting the split view's compact column to the sidebar is taken by SwiftUI but moved nothing on iOS 27, and neither did
/// the split view's own `show(.primary)` (HUNT-183: the note stayed in front, its back button the only way to the list),
/// so the stack is taken back to its first screen, as the back button takes it.
struct CompactFileListReveal: UIViewControllerRepresentable {
    let request: Int
    let columnStack: CompactColumnStack
    /// Whether the list is still what the phone is to show. SwiftUI updates the documents' column late while the list
    /// covers it, so a request can wait: one made at launch, with nothing open, was met after the first note had begun to
    /// slide in, and took that note away again (HUNT-1190).
    let isFileListAsked: () -> Bool
    /// Called once the stack is back at the file list after a request: after the pop's animation, or at once when the
    /// list was already in front.
    var fileListInFront: () -> Void = {}

    func makeUIViewController(context: Context) -> RevealController {
        let controller = RevealController()
        controller.handledRequest = request
        controller.columnStack = columnStack
        columnStack.revealController = controller
        return controller
    }

    func updateUIViewController(_ controller: RevealController, context: Context) {
        controller.columnStack = columnStack
        columnStack.revealController = controller
        guard request != controller.handledRequest else { return }
        controller.handledRequest = request
        controller.showFileList(whileAsked: isFileListAsked, then: fileListInFront)
    }

    /// An empty controller inside the documents' column, which reaches the stack around it.
    final class RevealController: UIViewController {
        var handledRequest = 0
        fileprivate weak var columnStack: CompactColumnStack?
        /// What runs once the documents' column has left the screen, while it still slides away.
        private var columnLeftScreen: (() -> Void)?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            columnLeftScreen = nil
            columnStack?.documentAppeared()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            columnStack?.documentDisappeared()
            let leftScreen = columnLeftScreen
            columnLeftScreen = nil
            leftScreen?()
        }

        /// The navigation stack that a collapsed split view holds, around this controller.
        fileprivate var collapsedStack: UINavigationController? {
            var ancestor = parent
            while let controller = ancestor {
                if let stack = controller as? UINavigationController, let split = stack.parent as? UISplitViewController, split.isCollapsed {
                    return stack
                }
                ancestor = controller.parent
            }
            return nil
        }

        /// Runs `fileListInFront` once this controller's column, which no stack holds any more, has left the screen.
        private func fileListComesIntoFront(whileAsked isFileListAsked: @escaping () -> Bool, then fileListInFront: @escaping () -> Void) {
            guard viewIfLoaded?.window != nil else { return fileListInFront() }
            // A split view that shows its columns beside each other covers nothing with this one.
            guard !isBesideOtherColumns else { return }
            columnLeftScreen = { if isFileListAsked() { fileListInFront() } }
        }

        /// Whether the split view around this controller shows its columns beside each other, as a wide window does.
        private var isBesideOtherColumns: Bool { splitViewController.map { split in !split.isCollapsed } ?? false }

        /// The stack goes back to its first screen, on the next turn of the main queue, after SwiftUI's update that asked
        /// for it. `fileListInFront` runs once the stack is there: after the pop's animation (not when a swipe cancels
        /// it), at once when it already was. SwiftUI may have taken the column off the stack itself by then, which slides it away
        /// or, for a note that had not come up yet, takes it away at once: the list is in front when the column has left the
        /// screen. That was left out, and the note Home had left stayed open behind the list (HUNT-1195). A request the list
        /// is no longer asked for by then, a note having been opened since, is dropped.
        func showFileList(whileAsked isFileListAsked: @escaping () -> Bool, then fileListInFront: @escaping () -> Void = {}) {
            DispatchQueue.main.async { [weak self] in
                guard let self, isFileListAsked() else { return }
                guard let stack = collapsedStack else {
                    fileListComesIntoFront(whileAsked: isFileListAsked, then: fileListInFront)
                    return
                }
                // Under the swipe's picture of the list the pop is not seen, and the list would wait for its animation.
                if stack.viewControllers.count > 1 { stack.popToRootViewController(animated: !PhoneBackSlide.covers(stack)) }
                if let transition = stack.transitionCoordinator {
                    transition.animate(alongsideTransition: nil) { context in if !context.isCancelled { fileListInFront() } }
                } else if stack.viewControllers.count == 1 {
                    fileListInFront()
                }
            }
        }
    }
}
#endif
