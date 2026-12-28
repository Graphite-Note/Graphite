/**
 * File: OtherColorPicker.swift
 * ----------------------------
 * Layer: UI
 * Description: Any colour, not only a row's presets: the rainbow swatch with a plus that ends a row of colours, and the
 *              system colour picker it opens (`UIColorPickerViewController` in a popover or a sheet on iOS, the colour
 *              panel on the Mac), which hands back the colour chosen once per choice.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The swatch that ends a row of preset colours and opens the system colour picker, so any colour can be chosen where a
/// colour is chosen (asked 2026-12-11: "a bunch of colors, but we don't have the entire palette"). It is drawn as the
/// system's colour well is, a rainbow ring, with a plus inside, so it reads as "another colour" beside the presets
/// rather than as one of them; a second tap on a chosen colour is not the only way in.
///
/// On iOS the picker opens in a popover pointing at the swatch (a sheet in a compact width) and hands back the last colour
/// picked when it closes, once, so a choice is one change and one undo step. On the Mac the colour panel opens and hands
/// back each colour chosen in it, when the pointer lets go (`MacMarkupColorPanel`).
struct OtherColorSwatch: View {
    /// What the swatch is read as and what the picker is titled, such as "Other Color…".
    let title: String
    /// The colour the picker starts on, `#rrggbb`; nil for the picker's own start.
    let startingHex: String?
    /// The ring's outer size, the size of the row's swatches.
    var diameter: CGFloat = 28
    /// Takes each colour chosen, `#rrggbb` in sRGB.
    let choose: (String) -> Void
    #if canImport(UIKit)
    @State private var anchor = OtherColorPickerAnchor.Holder()
    #endif

    var body: some View {
        Button(action: open) {
            Self.ring(diameter: diameter)
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        #if canImport(UIKit)
        .background { OtherColorPickerAnchor(holder: anchor) }
        #endif
        .help(title)
        .accessibilityLabel(title)
    }

    /// The rainbow ring with a plus inside.
    static func ring(diameter: CGFloat) -> some View {
        ZStack {
            Circle().strokeBorder(AngularGradient(colors: rainbow, center: .center), lineWidth: max(diameter * 0.16, 2.5))
            Image(systemName: "plus")
                .font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    /// The rainbow ring around a color in use, as the system's color well is drawn.
    static func well(showing color: Color, diameter: CGFloat) -> some View {
        ZStack {
            Circle().strokeBorder(AngularGradient(colors: rainbow, center: .center), lineWidth: max(diameter * 0.12, 2.5))
            Circle().fill(color).padding(max(diameter * 0.12, 2.5) + 2)
        }
        .frame(width: diameter, height: diameter)
    }

    /// The hues of the ring, around the circle and back to the first.
    private static let rainbow: [Color] = [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red]

    private func open() {
        #if canImport(UIKit)
        guard let view = anchor.view, view.window != nil else {
            // SwiftUI left the anchor out of the window when the swatch was a hosting controller's whole view (a hosted
            // test, 2026-12-11): the picker still opens, as a sheet over the key window.
            if let rootView = Self.keyWindowRootView() {
                OtherColorPicker.present(from: rootView, title: pickerTitle, startingHex: startingHex, choose: choose)
            }
            return
        }
        OtherColorPicker.present(from: view, pointingAt: view.bounds, title: pickerTitle, startingHex: startingHex, choose: choose)
        #elseif canImport(AppKit)
        let startingColor = startingHex.flatMap(NSColor.init(graphiteHex:)) ?? .gray
        MacMarkupColorPanel.shared.open(with: startingColor) { chosen in
            if let hex = Color(nsColor: chosen).sRGBHex { choose(hex) }
        }
        #endif
    }

    #if canImport(UIKit)
    /// The view of the key window's root view controller, which a sheet is presented from.
    private static func keyWindowRootView() -> UIView? {
        UIApplication.shared.connectedScenes.compactMap { scene in (scene as? UIWindowScene)?.keyWindow }.first?.rootViewController?.view
    }
    #endif

    /// The picker's title: the swatch's without its ellipsis.
    private var pickerTitle: String { title.hasSuffix("…") ? String(title.dropLast()) : title }
}

#if canImport(UIKit)
/// The system colour picker for one choice, as a sheet over the window at full height (at half height its last row was
/// cut off on an iPhone 17 Pro) or as a popover pointing at a swatch. It hands back one colour, the last one picked, when
/// it closes, so a choice is one change that can be undone; closed with no colour picked, nothing. As a popover the
/// picker has no close button and never reports finishing, so a tap outside it, which its presentation reports, closes
/// it. The view that had the keyboard gets it back: the picker took it, and nothing gave it back.
@MainActor
final class OtherColorPicker: NSObject, UIColorPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private var choose: ((String) -> Void)?
    /// The picker holds its delegate weakly, so one picker's delegate keeps itself until the picker closes; no process-wide
    /// object holds it (FR-48).
    private var keptWhilePresented: OtherColorPicker?
    private var pickedHex: String?
    /// The view that had the keyboard when the picker opened, given it back when the picker closes.
    private weak var keyboardOwner: UIResponder?

    /// Presents the picker as a sheet from `view`'s window, titled `title`, starting at `startingHex`, and calls `choose`
    /// once with the hex picked.
    static func present(from view: UIView, title: String = "Text Color", startingHex: String?, choose: @escaping (String) -> Void) {
        OtherColorPicker().present(from: view, sourceRect: nil, title: title, startingHex: startingHex, choose: choose)
    }

    /// Presents the picker in a popover pointing at `sourceRect` of `view` (a sheet in a compact width), titled `title`,
    /// starting at `startingHex`, and calls `choose` once with the hex picked.
    static func present(from view: UIView, pointingAt sourceRect: CGRect, title: String, startingHex: String?,
                        choose: @escaping (String) -> Void) {
        OtherColorPicker().present(from: view, sourceRect: sourceRect, title: title, startingHex: startingHex, choose: choose)
    }

    private func present(from view: UIView, sourceRect: CGRect?, title: String, startingHex: String?, choose: @escaping (String) -> Void) {
        guard var presenter = view.window?.rootViewController else { return }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.supportsAlpha = false
        if let startingHex, let color = UIColor(graphiteHex: startingHex) { picker.selectedColor = color }
        picker.delegate = self
        if let sourceRect {
            picker.modalPresentationStyle = .popover
            picker.popoverPresentationController?.sourceView = view
            picker.popoverPresentationController?.sourceRect = sourceRect
        }
        picker.presentationController?.delegate = self
        self.choose = choose
        pickedHex = nil
        keyboardOwner = view.isFirstResponder ? view : view.window.flatMap(Self.firstResponder(in:))
        keptWhilePresented = self
        presenter.present(picker, animated: true)
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        pickedHex = Color(uiColor: color).sRGBHex
    }

    /// The picker's close button, shown in a sheet.
    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        finish()
    }

    /// The sheet swiped down, or a tap outside it or outside the popover.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish()
    }

    /// A popover stays a popover in a compact width only where the system allows; elsewhere it becomes a sheet.
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        traitCollection.horizontalSizeClass == .compact ? .pageSheet : .none
    }

    /// Hands back the colour picked, once; with none picked, nothing. The close button and the dismissal after it both
    /// arrive here: the second finds nothing left to hand back.
    private func finish() {
        let chosenHex = pickedHex
        let chooseColor = choose
        let owner = keyboardOwner
        pickedHex = nil
        choose = nil
        keyboardOwner = nil
        keptWhilePresented = nil
        if let chosenHex, let chooseColor { chooseColor(chosenHex) }
        owner?.becomeFirstResponder()
    }

    /// The view with the keyboard in `view`'s hierarchy, if any.
    private static func firstResponder(in view: UIView) -> UIResponder? {
        if view.isFirstResponder { return view }
        for subview in view.subviews { if let responder = firstResponder(in: subview) { return responder } }
        return nil
    }
}

/// The view behind an `OtherColorSwatch` that the picker's popover points at: SwiftUI's own `ColorPicker` opens only from
/// its own well, so the swatch presents through UIKit.
struct OtherColorPickerAnchor: UIViewRepresentable {
    /// Keeps the anchor's view for the swatch's action, without making SwiftUI draw again.
    @MainActor
    final class Holder {
        weak var view: UIView?
    }

    let holder: Holder

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        holder.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { holder.view = view }
}
#endif
