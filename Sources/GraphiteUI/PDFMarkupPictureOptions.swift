/**
 * File: PDFMarkupPictureOptions.swift
 * -----------------------------------
 * Layer: UI
 * Description: The Images tool's choices in the Mac's markup row: Add Image, which places an image file chosen in the
 *              open panel on the page in view, and Sticker…, which places a sticker of the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

/// Add Image and Sticker…, shown in the markup row while the Images tool is chosen. Pictures can also be
/// dropped onto a page from the Finder, Photos, Mail or Safari with any tool.
struct PDFMarkupPictureOptions: View {
    let toolbar: PDFMarkupToolbar
    @State private var isChoosingSticker = false
    @Environment(\.stickers) private var stickers

    /// The popover's size: four stickers wide.
    private static let stickerGridSize = CGSize(width: 420, height: 320)

    var body: some View {
        Button { toolbar.isChoosingPicture = true } label: {
            Label("Add Image…", systemImage: "photo.badge.plus").labelStyle(.titleAndIcon)
        }
        .buttonStyle(.borderless)
        .fixedSize()
        .help("Add an image to the page in view, or drop one onto a page")
        .fileImporter(isPresented: Binding(get: { toolbar.isChoosingPicture }, set: { isShown in toolbar.isChoosingPicture = isShown }),
                       allowedContentTypes: [.image]) { chosenFile in
            guard case .success(let location) = chosenFile else { return }
            toolbar.addPicture(fromFileAt: location)
        }
        if let stickers { stickerButton(for: stickers) }
    }

    private func stickerButton(for stickers: StickerCollection) -> some View {
        Button { isChoosingSticker = true } label: { Label("Sticker…", systemImage: StickerGrid.symbolName).labelStyle(.titleAndIcon) }
            .buttonStyle(.borderless)
            .fixedSize()
            .help("Place a sticker on the page in view")
            .popover(isPresented: $isChoosingSticker, arrowEdge: .bottom) {
                StickerGrid(stickers: stickers) { sticker in
                    isChoosingSticker = false
                    if let location = stickers.take(sticker) { toolbar.addPicture(fromFileAt: location) }
                }
                .frame(width: Self.stickerGridSize.width, height: Self.stickerGridSize.height)
            }
    }
}
#endif
