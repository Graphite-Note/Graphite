/**
 * File: LibraryFolderCustomization.swift
 * --------------------------------------
 * Layer: UI
 * Description: Finder's folder popover for a folder of the library: its color, symbol, emoji or picture (a sheet on the
 *              iPhone).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the popover over a folder's tile holds, saving what is chosen through the library.
struct LibraryFolderCustomization: View {
    let folder: VaultPath
    let folderName: String
    let library: LibraryModel
    /// Pictures of the vault whose name matches; recent ones for an empty query.
    let findPictures: (String) async -> [VaultPath]

    var body: some View {
        FolderCustomizationPopover(folderName: folderName, style: library.folderLooks.shownLook(of: folder).style,
                                   previewImage: library.folderLooks.tileImages[folder], pictureActions: pictureActions) { style in
            Task { await library.setStyle(style, for: folder) }
        }
        .presentationCompactAdaptation(.sheet)
        .presentationDetents([.medium, .large])
    }

    private var pictureActions: FolderPictureActions {
        let library = library, folder = folder
        let looks = library.folderLooks
        return FolderPictureActions(findVaultPictures: findPictures,
                                    readVaultPicture: { path in try await library.pictureData(at: path) },
                                    applyPicture: { picture, layout, color in await library.setPicture(picture, layout: layout, color: color, for: folder) },
                                    drawPreview: { style in await looks.image(for: style) },
                                    drawFolderArt: { color in await looks.folderArt(color: color) })
    }
}
