/**
 * File: NoteFileMenu.swift
 * ------------------------
 * Layer: UI
 * Description: The File submenu of a note's More menu: sharing it, where the file is, export, presenting, saved versions,
 *              rename, move and delete.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// An entry of a note's File submenu, in the order the menu lists them.
enum NoteFileMenuEntry: CaseIterable {
    case share
    /// Copy Graphite URL and, on the Mac, Reveal in Finder.
    case location
    /// Export to PDF… and Print….
    case pdf
    case saveImagesToPhotos, saveAsTemplate, present, fileRecovery
    /// The line between what reads the file and what moves it.
    case divider
    case rename, move, delete
}

/// The note's own file commands in one submenu of its More menu: sharing it, where it is (a link to it, Show in Files),
/// exporting it to PDF, saving its images to Photos, presenting it, its saved versions, moving it and deleting it.
/// The menu ran to 25 entries, cut off at about 520 points of a phone's screen, and had neither Move nor Delete (HUNT-277).
struct NoteFileMenu: View {
    let path: VaultPath
    let openingLink: String
    let vaultRoot: URL?
    /// Nil while the File Recovery core plugin is off.
    let showFileRecovery: (() -> Void)?
    /// Offers the note's forms to share; nil on the Mac, whose More menu has Share… on its first level.
    var share: (() -> Void)? = nil
    /// Adds every image the note embeds to the photo library; nil where Graphite does not save to it (the Mac).
    var saveImagesToPhotos: SaveNoteImagesCommand? = nil
    /// Nil where the note's toolbar renames it: a phone's menu keeps Rename here to fit its height.
    var rename: (() -> Void)? = nil
    let move: () -> Void
    /// The deletion's wording on this device (`VaultEntryAction.deletionTitle`): Move to Trash on the Mac.
    var deleteTitle = VaultEntryAction.delete.title(otherSideTitle: "")
    let delete: () -> Void

    /// The entries this note's menu has on this device.
    var entries: [NoteFileMenuEntry] {
        NoteFileMenuEntry.allCases.filter { entry in
            switch entry {
            case .share: share != nil
            case .saveImagesToPhotos: saveImagesToPhotos != nil
            case .fileRecovery: showFileRecovery != nil
            case .rename: rename != nil
            case .location, .pdf, .saveAsTemplate, .present, .divider, .move, .delete: true
            }
        }
    }

    var body: some View {
        Menu("File", menuSymbol: "doc") {
            ForEach(entries, id: \.self) { entry in row(for: entry) }
        }
    }

    @ViewBuilder private func row(for entry: NoteFileMenuEntry) -> some View {
        switch entry {
        case .share: if let share { Button("Share…", menuSymbol: "square.and.arrow.up", action: share) }
        case .location: FileLocationMenuItems(path: path, openingLink: openingLink, vaultRoot: vaultRoot)
        case .pdf: NotePDFExportButton()
        case .saveImagesToPhotos: if let saveImagesToPhotos { SaveNoteImagesButton(command: saveImagesToPhotos) }
        case .saveAsTemplate: NoteSaveAsTemplateButton()
        case .present: NotePresentationButton()
        case .fileRecovery: if let showFileRecovery { Button("File Recovery…", menuSymbol: "clock.arrow.circlepath", action: showFileRecovery) }
        case .divider: Divider()
        case .rename: if let rename { Button("Rename…", menuSymbol: "pencil", action: rename) }
        case .move: Button("Move to…", menuSymbol: VaultEntryAction.moveTo.systemImage, action: move)
        case .delete: Button(deleteTitle, menuSymbol: VaultEntryAction.delete.systemImage, role: .destructive, action: delete)
        }
    }
}
