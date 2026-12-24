/**
 * File: StickerNameForm.swift
 * ---------------------------
 * Layer: UI
 * Description: The name a new sticker is saved under, asked for in a small popover beside what is saved, on the iPad,
 *              the iPhone and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A name field with Save. A refusal shows under the field, which keeps what was typed.
struct StickerNameForm: View {
    let stickers: StickerCollection
    /// Closes the popover, once the sticker is saved.
    let close: () -> Void
    @State private var saving: StickerSaving
    @State private var name = ""
    @FocusState private var isNameFocused: Bool

    private static let width: CGFloat = 300

    init(draft: StickerDraft, stickers: StickerCollection, close: @escaping () -> Void) {
        self.stickers = stickers
        self.close = close
        _saving = State(initialValue: StickerSaving(draft: draft, stickers: stickers))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Sticker Name", text: $name, prompt: Text(StickerListing.defaultStickerName))
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .submitLabel(.done)
                    .onSubmit(save)
                Button("Save", action: save).buttonStyle(.borderedProminent).disabled(saving.isUnderWay)
            }
            Text(saving.problem ?? "A PNG file in \(stickers.folderName).")
                .font(.caption)
                .foregroundStyle(saving.problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(width: Self.width)
        // A popover of its own is outside the window's columns, which carry the accent.
        .tint(Color.graphiteAccent(hex: GraphitePreferences.storedAccentHex()) ?? .accentColor)
        .interactiveDismissDisabled(saving.isUnderWay)
        .onAppear { isNameFocused = true }
        .onDisappear { saving.formDidClose() }
    }

    private func save() {
        Task { if await saving.save(named: name) { close() } }
    }
}

#if canImport(UIKit)
/// The name form in a popover, on the iPhone too, where a popover would otherwise cover the screen as a sheet. The view
/// that had the keyboard gets it back, so the Pencil's palette stays with its page.
final class StickerNamePopover: UIHostingController<AnyView>, UIPopoverPresentationControllerDelegate {
    private weak var keyboardOwner: UIView?

    /// Opens the form pointing at `sourceRectangle` of `view`.
    static func present(for draft: StickerDraft, in stickers: StickerCollection, from view: UIView, pointingAt sourceRectangle: CGRect) {
        guard let presenter = LassoAreaCapture.topmostViewController(from: view) else { return }
        let popover = StickerNamePopover(rootView: AnyView(EmptyView()))
        let form = StickerNameForm(draft: draft, stickers: stickers) { [weak popover] in popover?.dismiss(animated: !GraphiteMotion.isReduced) }
        popover.rootView = AnyView(form)
        popover.sizingOptions = .preferredContentSize
        popover.modalPresentationStyle = .popover
        popover.popoverPresentationController?.sourceView = view
        popover.popoverPresentationController?.sourceRect = sourceRectangle
        popover.popoverPresentationController?.delegate = popover
        popover.keyboardOwner = view.window.flatMap { window in FileUndoKeyResponder.firstResponder(in: window) }
        presenter.present(popover, animated: !GraphiteMotion.isReduced)
    }

    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed else { return }
        keyboardOwner?.becomeFirstResponder()
    }
}
#elseif canImport(AppKit)
/// The name form in a popover beside the picture; a click elsewhere closes it and saves nothing.
@MainActor
enum StickerNamePopover {
    @discardableResult
    static func present(for draft: StickerDraft, in stickers: StickerCollection, from view: NSView, pointingAt sourceRectangle: CGRect) -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        let form = NSHostingController(rootView: StickerNameForm(draft: draft, stickers: stickers) { [weak popover] in popover?.performClose(nil) })
        form.sizingOptions = .preferredContentSize
        popover.contentViewController = form
        popover.show(relativeTo: sourceRectangle, of: view, preferredEdge: .maxY)
        return popover
    }
}
#endif
