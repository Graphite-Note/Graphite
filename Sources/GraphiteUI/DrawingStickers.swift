/**
 * File: DrawingStickers.swift
 * ---------------------------
 * Layer: UI
 * Description: Stickers in the drawing editor: an image file of the vault placed as a picture of the drawing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import Foundation
import GraphiteCore

extension DrawingCanvasController {
    /// Places an image file in the middle of what is on screen, at its own size where that fits, as one step "Add
    /// Image", and selects it. A file that cannot be read or placed says why in the editor's alert.
    func placePicture(fromFileAt location: URL) async {
        do {
            let imageData = try await Task.detached(priority: .userInitiated) { try PickedImageFiles.imageData(at: location) }.value
            try await pastePicture(imageData: imageData, centeredAt: nil)
        } catch { pictureErrorMessage.report(error) }
    }
}
#endif
