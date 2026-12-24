/**
 * File: PDFSessionStickers.swift
 * ------------------------------
 * Layer: UI
 * Description: Stickers on PDF pages: an image file of the vault placed as a picture, and a page's picture made a
 *              sticker as the page shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

extension PDFSession {
    /// Places an image file in the middle of what is shown of the page in view, at its own size where that fits, as one
    /// step "Add Image", and selects it. A file that cannot be read or placed says why in the PDF's banner.
    func placePicture(fromFileAt location: URL) async {
        do {
            let imageData = try await Task.detached(priority: .userInitiated) { try PickedImageFiles.imageData(at: location) }.value
            try await addPicture(imageData: imageData, preferredWidth: PictureNaturalSize.measure(ofImageData: imageData)?.widthInPoints)
        } catch {
            reportFailedChange(error)
        }
    }

    /// A page's picture as a sticker: all its pixels, upright as the page shows it, at the width it has there. A turn
    /// by hand is left out: it belongs to the place on the page, and turning a picture's pixels would blur them.
    func stickerDraft(of selection: PDFPictureSelection) -> StickerDraft? {
        guard let page = selection.page.page,
              let picture = pictures(on: page).first(where: { picture in picture.name == selection.pictureName }) else { return nil }
        let pageTurns = page.rotation / 90
        let shownWidth = pageTurns % 2 == 0 ? picture.bounds.width : picture.bounds.height
        let imageData = picture.imageData, quarterTurns = pageTurns - picture.quarterTurns
        return StickerDraft { try StickerPNG.data(ofPicture: imageData, quarterTurnsClockwise: quarterTurns, widthInPoints: shownWidth) }
    }
}
