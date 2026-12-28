/**
 * File: PencilColorPickerPresenter.swift
 * --------------------------------------
 * Layer: UI
 * Description: Opens the system color picker in a popover pointing at the Pencil bar's chosen color, as a second tap on
 *              it does in Apple's markup palette, or at the plus that saves a new color, and reports the colors picked in
 *              it and when it closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Where picking a color in the picker stands.
enum PencilColorPickPhase: Equatable {
    /// A finger moves over the picker's spectrum.
    case moving
    /// A color is picked: the finger lifted, or a swatch of the picker was tapped.
    case picked
    /// The picker closed on this color.
    case closed
}

/// Presents `UIColorPickerViewController` from the view the bar's row of colors puts behind itself
/// (`PencilColorPickerAnchor`), pointing at the chosen color's place in it. SwiftUI's `ColorPicker` opens only from
/// its own well and does not say when it closes, so the bar's colors go through UIKit. The bar keeps one presenter for
/// its life; nothing is presented until `present` is called.
///
/// As a popover the picker has no close button and never reports finishing. The popover's dismissal says it closed: a
/// color found by moving a finger over the spectrum or a slider was never reported as picked before that, and so was
/// never saved.
@MainActor
final class PencilColorPickerPresenter: NSObject, UIColorPickerViewControllerDelegate, UIPopoverPresentationControllerDelegate {
    /// The views behind the control that opens the picker. The bar builds a form of itself to see whether it fits, so
    /// there can be several, and only the shown one is in a window: with the last one built alone, a tap on the plus could
    /// open nothing.
    fileprivate let anchorViews = NSHashTable<UIView>.weakObjects()
    /// Views that stay while the bar changes form, which the popover then points into: a color added can fold the bar,
    /// and the control that opened the picker is replaced by another.
    fileprivate let lastingAnchorViews = NSHashTable<UIView>.weakObjects()
    /// What the picker reports to: every color as it is picked, and where picking it stands.
    private var reportPickedColor: ((_ hex: String, _ phase: PencilColorPickPhase) -> Void)?
    /// The last color picked since the picker opened; nil while none was.
    private var pickedHex: String?
    /// The picker holds its delegate weakly, so the presenter keeps itself until the picker closes.
    private var keptWhilePresented: PencilColorPickerPresenter?
    private weak var shownPicker: UIColorPickerViewController?

    /// Whether the row's view is on screen, so a second tap can open the picker.
    var canPresent: Bool { Self.shownView(among: anchorViews) != nil }

    private static func shownView(among views: NSHashTable<UIView>) -> UIView? {
        views.allObjects.first { view in view.window != nil && !view.bounds.isEmpty }
    }

    /// Opens the picker on `hex`, titled `title`, pointing at `sourceRect` of the anchor's view (the chosen color, or the
    /// plus); `reportPickedColor` gets each color picked and, last, the color the picker closed on, if one was picked.
    func present(hex: String, title: String, sourceRect: CGRect, reportPickedColor: @escaping (_ hex: String, _ phase: PencilColorPickPhase) -> Void) {
        guard shownPicker?.presentingViewController == nil, let anchorView = Self.shownView(among: anchorViews), let window = anchorView.window,
              let presenter = Self.topmostController(from: window.rootViewController) else { return }
        finish() // A picker taken down with the screen under it reported nothing.
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(Color(graphiteHex: hex) ?? .black)
        picker.delegate = self
        picker.modalPresentationStyle = .popover
        let sourceView = Self.shownView(among: lastingAnchorViews) ?? anchorView
        picker.popoverPresentationController?.sourceView = sourceView
        picker.popoverPresentationController?.sourceRect = sourceView.convert(sourceRect, from: anchorView)
        picker.popoverPresentationController?.permittedArrowDirections = [.up, .down]
        picker.popoverPresentationController?.delegate = self
        self.reportPickedColor = reportPickedColor
        pickedHex = nil
        keptWhilePresented = self
        shownPicker = picker
        presenter.present(picker, animated: true)
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        guard let hex = Color(uiColor: color).sRGBHex else { return }
        pickedHex = hex
        reportPickedColor?(hex, continuously ? .moving : .picked)
    }

    /// The picker's close button, shown in a sheet.
    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        finish()
    }

    /// A tap outside the popover, or the sheet swiped down.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish()
    }

    /// Reports the color the picker closed on, once: the close button and the dismissal after it both arrive here.
    private func finish() {
        let closedHex = pickedHex, reportClosing = reportPickedColor
        pickedHex = nil
        reportPickedColor = nil
        keptWhilePresented = nil
        if let closedHex { reportClosing?(closedHex, .closed) }
    }

    private static func topmostController(from root: UIViewController?) -> UIViewController? {
        var controller = root
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
        return controller
    }
}

/// The view the presenter points into: an empty view as large as the row (or the plus), behind it, which moves with it
/// when it scrolls.
struct PencilColorPickerAnchor: UIViewRepresentable {
    let presenter: PencilColorPickerPresenter
    /// Whether the view stays while the bar changes form (`PencilColorPickerPresenter.lastingAnchorView`).
    var outlastsTheRow = false

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        anchor(at: view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { anchor(at: view) }

    private func anchor(at view: UIView) {
        (outlastsTheRow ? presenter.lastingAnchorViews : presenter.anchorViews).add(view)
    }
}
#endif
