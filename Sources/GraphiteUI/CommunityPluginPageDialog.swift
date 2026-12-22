/**
 * File: CommunityPluginPageDialog.swift
 * -------------------------------------
 * Layer: UI
 * Description: What a community plugin says with `alert()` or asks with `confirm()`, shown over the window in use: a
 *              sheet on the Mac, an alert on the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// What a plugin says with `alert()` or asks with `confirm()`.
struct CommunityPluginPageDialog {
    let message: String
    let offersCancel: Bool

    private static let title = "Community Plugin"

    #if canImport(UIKit)
    /// Shows the dialog over whatever the window in use shows, and answers whether OK was chosen; false with no window in
    /// use, and when the dialog goes away unanswered. Two windows side by side are both in use: the one the plugins act on,
    /// `windowActedOn`, comes first. The plugins' web view may be parked in another window, so its own, `webViewWindow`, comes last.
    @MainActor func show(preferring windowActedOn: UIWindow? = nil, orIn webViewWindow: UIWindow?) async -> Bool {
        guard var presenter = (Self.windowInUse(preferring: windowActedOn) ?? webViewWindow)?.rootViewController else { return false }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        return await withCheckedContinuation { continuation in
            presenter.present(alert(answering: CommunityPluginPageDialogAnswer(continuation)), animated: true)
        }
    }

    /// The alert, whose buttons hold the only references to `answer`.
    @MainActor private func alert(answering answer: CommunityPluginPageDialogAnswer) -> UIAlertController {
        let alert = UIAlertController(title: Self.title, message: message, preferredStyle: .alert)
        let acceptAction = UIAlertAction(title: "OK", style: .default) { _ in answer.give(true) }
        alert.addAction(acceptAction)
        if offersCancel { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in answer.give(false) }) }
        alert.preferredAction = acceptAction
        return alert
    }

    @MainActor private static func windowInUse(preferring windowActedOn: UIWindow?) -> UIWindow? {
        if let windowActedOn, windowActedOn.windowScene?.activationState == .foregroundActive { return windowActedOn }
        let scenes = UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }
        return scenes.filter { scene in scene.activationState == .foregroundActive }.compactMap(\.keyWindow).first
    }
    #elseif canImport(AppKit)
    /// The plugins have one web view, which a plugin's page in Settings holds while it is open: a dialog a plugin opened
    /// from a window of notes waited there unseen, behind that window. Behind another app no window is in front, and the
    /// page stays where it is.
    @MainActor static func isInFront(_ window: NSWindow?) -> Bool {
        guard NSApplication.shared.isActive, let window else { return true }
        return window.isKeyWindow || window.isMainWindow
    }

    /// Shows the dialog as a sheet of the window in use and answers whether OK was chosen; false with no window open.
    /// The plugins' web view may be parked in another window, so its own, `webViewWindow`, comes last.
    @MainActor func show(orIn webViewWindow: NSWindow?) async -> Bool {
        let application = NSApplication.shared
        guard let window = application.keyWindow ?? application.mainWindow ?? webViewWindow else { return false }
        let alert = NSAlert()
        alert.messageText = Self.title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if offersCancel { alert.addButton(withTitle: "Cancel") }
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }
    #endif
}

#if canImport(UIKit)
/// The answer a plugin's page waits for, given once. An alert that never appears, or goes away with the screen under it,
/// lets go of its buttons and with them of this: the page is then told "Cancel" and does not wait for good.
@MainActor
private final class CommunityPluginPageDialogAnswer {
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func give(_ isAccepted: Bool) {
        continuation?.resume(returning: isAccepted)
        continuation = nil
    }

    deinit {
        continuation?.resume(returning: false)
    }
}
#endif
