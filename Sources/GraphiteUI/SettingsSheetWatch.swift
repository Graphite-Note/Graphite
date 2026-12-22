/**
 * File: SettingsSheetWatch.swift
 * ------------------------------
 * Layer: UI
 * Description: Whether a sheet is open over Settings on an iPad or iPhone, where Settings is a sheet itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Lets the window's workspace ask whether something is being edited over Settings, which a link that opens another vault
/// would close (`VaultSwitchRefusal.settingsSheetIsOpen`).
struct SettingsSheetWatch: UIViewRepresentable {
    /// Whether nothing is typed in the page's sheets (`SettingsPage.sheetsOnlyShow`).
    let sheetsOnlyShow: Bool
    /// Takes the view to ask, which the workspace holds weakly.
    let follow: @MainActor (SettingsSheetWatchView) -> Void

    func makeUIView(context: Context) -> SettingsSheetWatchView {
        let view = SettingsSheetWatchView()
        view.isUserInteractionEnabled = false
        view.sheetsOnlyShow = sheetsOnlyShow
        follow(view)
        return view
    }

    func updateUIView(_ view: SettingsSheetWatchView, context: Context) { view.sheetsOnlyShow = sheetsOnlyShow }
}

/// A view of Settings, which finds the sheet over the one it is in when it is asked.
final class SettingsSheetWatchView: UIView {
    var sheetsOnlyShow = false

    var hasSheet: Bool {
        guard !sheetsOnlyShow else { return false }
        var controller = window?.rootViewController
        while let presenter = controller {
            controller = presenter.presentedViewController
            guard isDescendant(of: presenter.view) else { continue }
            guard let presented = controller, !presented.isBeingDismissed else { return false }
            return presented.modalPresentationStyle != .popover
        }
        return false
    }

    /// Shows a problem over everything in the window; false when there is nothing to show it over, and when a sheet is
    /// just opening or closing there, for UIKit then drops the alert.
    func show(_ problem: String) -> Bool {
        guard var presenter = window?.rootViewController else { return false }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        let parts = MessageAlert.parts(of: problem)
        // The same link followed again while its reason is still shown.
        if let shownAlert = presenter as? UIAlertController, shownAlert.title == parts.title, shownAlert.message ?? "" == parts.detail { return true }
        let alert = UIAlertController(title: parts.title, message: parts.detail.isEmpty ? nil : parts.detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        presenter.present(alert, animated: true)
        return presenter.presentedViewController === alert
    }
}
#endif
