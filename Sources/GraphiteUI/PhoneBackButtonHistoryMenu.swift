/**
 * File: PhoneBackButtonHistoryMenu.swift
 * --------------------------------------
 * Layer: UI
 * Description: On the iPhone, a long press on the navigation bar's back button lists the notes seen before (and after)
 *              in the tab, as Safari's back button does; a tap still goes back to the file list.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import SwiftUI
import UIKit
#endif

/// One entry of the back button's menu: a document of the tab's history and how many steps away it is.
struct PhoneHistoryMenuEntry: Equatable, Identifiable {
    /// Back when negative.
    let steps: Int
    let title: String
    let systemImage: String
    var id: Int { steps }
}

/// The back button's menu: the documents before the one shown, the nearest first, then those ahead of it under
/// "Forward". At most `limit` each way, as a menu longer than a phone's screen would scroll.
struct PhoneHistoryMenuContent: Equatable {
    let backEntries: [PhoneHistoryMenuEntry]
    let forwardEntries: [PhoneHistoryMenuEntry]

    static let limit = 12

    init(history: NavigationHistory, title: (VaultPath) -> String) {
        func entry(_ step: (steps: Int, path: VaultPath)) -> PhoneHistoryMenuEntry {
            PhoneHistoryMenuEntry(steps: step.steps, title: title(step.path), systemImage: DocumentKind(path: step.path).systemImage)
        }
        backEntries = history.backEntries(limit: Self.limit).map(entry)
        forwardEntries = history.forwardEntries(limit: Self.limit).map(entry)
    }

    var isEmpty: Bool { backEntries.isEmpty && forwardEntries.isEmpty }
}

#if canImport(UIKit)
/// Gives the navigation bar's back button, the one that goes back to the file list, a menu of the tab's history on a
/// long press. Placed (invisibly) in the document column: it finds the navigation bar of the stack the column was pushed
/// on and puts a context menu interaction on its back button (a menu set on the back item is not shown by iOS 27's
/// bar). A tap and the edge swipe still go back to the list. Without history the back button has no menu.
struct PhoneBackButtonHistoryMenu: UIViewRepresentable {
    let content: PhoneHistoryMenuContent
    /// Moves that many steps in the tab's history.
    let go: (Int) -> Void

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        view.content = content
        view.go = go
        view.applyToBackButton()
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: ()) { view.removeMenuInteraction() }

    static func menu(for content: PhoneHistoryMenuContent, go: @escaping (Int) -> Void) -> UIMenu {
        func action(_ entry: PhoneHistoryMenuEntry) -> UIAction {
            UIAction(title: entry.title, image: UIImage(systemName: entry.systemImage)) { _ in go(entry.steps) }
        }
        var children: [UIMenuElement] = content.backEntries.map(action)
        if !content.forwardEntries.isEmpty {
            children.append(UIMenu(title: "Forward", options: .displayInline, children: content.forwardEntries.map(action)))
        }
        return UIMenu(children: children)
    }

    final class AnchorView: UIView, UIContextMenuInteractionDelegate {
        var content: PhoneHistoryMenuContent?
        var go: ((Int) -> Void)?
        /// The menu's interaction, on the back button it was last added to.
        private var menuInteraction: UIContextMenuInteraction?

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil { removeMenuInteraction() }
        }

        /// Takes the menu off the back button, as when this anchor goes away: a later anchor adds its own.
        func removeMenuInteraction() {
            if let menuInteraction { menuInteraction.view?.removeInteraction(menuInteraction) }
            menuInteraction = nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            applyToBackButton()
            // The column joins the navigation stack, and its back button is built, after its views join the window.
            DispatchQueue.main.async { [weak self] in self?.applyToBackButton() }
        }

        /// Puts the menu's interaction on the back button the navigation bar shows now; again on each update, as the bar
        /// can build its button anew.
        func applyToBackButton() {
            guard window != nil, let navigationBar = navigationController()?.navigationBar,
                  let backButton = Self.view(identifiedAs: "BackButton", in: navigationBar) else { return }
            if let menuInteraction, menuInteraction.view === backButton { return }
            removeMenuInteraction()
            // An interaction an earlier anchor left (its delegate gone, or another anchor's) would compete with this one.
            for stale in backButton.interactions.compactMap({ interaction in interaction as? UIContextMenuInteraction })
            where stale.delegate == nil || stale.delegate is AnchorView {
                backButton.removeInteraction(stale)
            }
            let interaction = UIContextMenuInteraction(delegate: self)
            backButton.addInteraction(interaction)
            menuInteraction = interaction
        }

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                    configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            guard let content, !content.isEmpty, let go else { return nil }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in PhoneBackButtonHistoryMenu.menu(for: content, go: go) }
        }

        /// The button stays where it is while its menu is open: the lifted copy UIKit makes of the bar's back button is
        /// drawn away from the glass circle, so the lifted copy is an empty view over the button.
        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
                                    highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? {
            Self.unliftedPreview(of: interaction.view)
        }

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
                                    dismissalPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? {
            Self.unliftedPreview(of: interaction.view)
        }

        private static func unliftedPreview(of button: UIView?) -> UITargetedPreview? {
            guard let button else { return nil }
            let parameters = UIPreviewParameters()
            parameters.backgroundColor = .clear
            let emptyView = UIView(frame: button.bounds)
            return UITargetedPreview(view: emptyView, parameters: parameters,
                                     target: UIPreviewTarget(container: button, center: CGPoint(x: button.bounds.midX, y: button.bounds.midY)))
        }

        private static func view(identifiedAs identifier: String, in view: UIView) -> UIView? {
            if view.accessibilityIdentifier == identifier { return view }
            for subview in view.subviews {
                if let found = Self.view(identifiedAs: identifier, in: subview) { return found }
            }
            return nil
        }

        /// The navigation controller of the nearest stack where this column was pushed on another controller.
        private func navigationController() -> UINavigationController? {
            var responder: UIResponder? = self
            while let next = responder?.next, !(next is UIViewController) { responder = next }
            var controller = responder?.next as? UIViewController
            while let current = controller {
                if let navigationController = current.parent as? UINavigationController,
                   let index = navigationController.viewControllers.firstIndex(of: current), index > 0 {
                    return navigationController
                }
                controller = current.parent
            }
            return nil
        }
    }
}
#endif
