/**
 * File: InkSelectionStickers.swift
 * --------------------------------
 * Layer: UI
 * Description: Save as Sticker… in the lasso's bar: the picture its Copy makes, saved in the vault's stickers folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore
import GraphiteApple

extension InkSelectionController {
    /// Save as Sticker…, in "…"; none where no vault's stickers are at hand.
    func stickerItems() -> [FloatingToolbarItem] {
        guard let stickers = content?.lassoStickers else { return [] }
        return [FloatingToolbarItem(title: "Save as Sticker…", systemImageName: StickerGrid.symbolName, isInMoreMenu: true) { [weak self] in
            self?.saveSelectionAsSticker(in: stickers)
        }]
    }

    /// The selection as a sticker: what Copy puts on the pasteboard as a picture, see-through around the ink.
    func stickerDraft() -> StickerDraft? {
        guard let picture = selectionPicture(), let pixels = picture.cgImage else { return nil }
        let widthInPoints = picture.size.width
        return StickerDraft { try StickerPNG.data(of: pixels, widthInPoints: widthInPoints) }
    }

    private func saveSelectionAsSticker(in stickers: StickerCollection) {
        guard let frameView = selectionToolbar.frameViewOnScreen, let draft = stickerDraft() else { return }
        StickerNamePopover.present(for: draft, in: stickers, from: frameView, pointingAt: frameView.bounds)
    }
}
#endif
