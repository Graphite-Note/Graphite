/**
 * File: NoteFileMenu.swift
 * ------------------------
 * Layer: UI
 * Description: The File submenu of a note's More menu: where the file is, export, presenting, saved versions, rename, move
 *              and delete.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 17/12/2026
 */

import SwiftUI
import GraphiteCore

/// The note's own file commands in one submenu of its More menu: where it is (a link to it, Show in Files),
/// exporting it to PDF, saving its images to Photos, presenting it, its saved versions, moving it and deleting it.
/// The menu ran to 25 entries, cut off at about 520 points of a phone's screen, and had neither Move nor Delete (HUNT-277).
struct NoteFileMenu: View {
    let path: VaultPath
    let openingLink: String
    let vaultRoot: URL?
    /// Nil while the File Recovery core plugin is off.
    let showFileRecovery: (() -> Void)?
    /// Adds every image the note embeds to the photo library; nil where Graphite does not save to it (the Mac).
    var saveImagesToPhotos: (() -> Void)? = nil
    /// Nil where the note's toolbar renames it: a phone's menu keeps Rename here to fit its height.
    var rename: (() -> Void)? = nil
    let move: () -> Void
    /// The deletion's wording on this device (`VaultEntryAction.deletionTitle`): Move to Trash on the Mac.
    var deleteTitle = VaultEntryAction.delete.title(otherSideTitle: "")
    let delete: () -> Void

    var body: some View {
        Menu("File", menuSymbol: "doc") {
            FileLocationMenuItems(path: path, openingLink: openingLink, vaultRoot: vaultRoot)
            NotePDFExportButton()
            if let saveImagesToPhotos {
                Button("Save All Images to Photos", menuSymbol: "square.and.arrow.down", action: saveImagesToPhotos)
            }
            NoteSaveAsTemplateButton()
            NotePresentationButton()
            if let showFileRecovery {
                Button("File Recovery…", menuSymbol: "clock.arrow.circlepath", action: showFileRecovery)
            }
            Divider()
            if let rename { Button("Rename…", menuSymbol: "pencil", action: rename) }
            Button("Move to…", menuSymbol: VaultEntryAction.moveTo.systemImage, action: move)
            Button(deleteTitle, menuSymbol: VaultEntryAction.delete.systemImage, role: .destructive, action: delete)
        }
    }
}
