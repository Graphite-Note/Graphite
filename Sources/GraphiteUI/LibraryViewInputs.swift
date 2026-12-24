/**
 * File: LibraryViewInputs.swift
 * -----------------------------
 * Layer: UI
 * Description: What Library mode's file browser reads from and asks of its window: the vault's values, the actions on its
 *              items, and how each item is named and offered.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// What the library shows of the open vault, as values its caller reads from the workspace.
struct LibraryVault {
    let source: LibraryModel.Source?
    /// The vault's name, the root folder's title.
    let title: String
    let sortOrder: FileSortOrder
    /// Changes whenever Graphite or another app may have changed the vault's files.
    let listingVersion: Int
    /// Changes known to each folder, as `WorkspaceModel.folderListingVersions` counts them.
    let folderListingVersions: [VaultPath: Int]
    let firstCreatedKind: CreationKind
    let isPluginEnabled: (CorePlugin) -> Bool
    /// The vault's "Confirm file deletion" and "Deleted files" settings, which deleting the selection follows.
    let confirmsDeletion: Bool
    let deletionMethod: DeletionMethod
    /// The side the vault's notes are laid out from, and so the pages of their tiles.
    let side: LayoutDirection
    /// The files the index took in last, so their tiles on screen show what was just saved in them.
    let savedFiles: LibrarySavedFiles

    /// Lists again when the vault, its sort order, or its files change.
    var reloadKey: String {
        "\(source?.vaultIdentifier.uuidString ?? "")|\(listingVersion)|\(sortOrder.rawValue)"
    }
}

/// The index's latest change and, when it was about named files, which ones: Graphite's own saves
/// list no folder again, so this is how a tile learns that its file was written.
struct LibrarySavedFiles: Equatable {
    let version: Int
    let paths: Set<VaultPath>?
}

/// What the library asks the workspace to do.
struct LibraryActions {
    /// Opens a chosen file; the caller decides where.
    let openFile: (VaultPath) -> Void
    let requestCreation: (CreationKind, VaultPath?) -> Void
    let openDailyNote: () -> Void
    let newFolder: (VaultPath) -> Void
    let importFiles: ([URL], VaultPath) -> Void
    /// Opens Import from Another App's sheet for a folder.
    let importFromAnotherApp: (VaultPath) -> Void
    /// Opens the list of note templates whose choice makes a new note.
    let createNoteFromTemplate: () -> Void
    /// Takes what a drop carries for a folder; see `LibraryDropActions.receive`.
    let receiveDrop: ([NSItemProvider], VaultPath) -> Bool
    /// Saves a finished document scan as a new notebook in a folder; nil where the device cannot scan.
    let saveScannedNotebook: (@MainActor (ScannedDocumentPDF, Date, VaultPath?) async -> Void)?
    let reportProblem: @MainActor (String) -> Void
    /// Saves a picture from the photo library or the camera as a file in a folder, and opens it.
    let savePicture: @MainActor (Data, Date, VaultPath?) async -> Void
    let canTakePhoto: Bool
    /// Moves vault items into a folder, as a drop on a folder tile asks.
    let moveItems: ([VaultPath], VaultPath) -> Void
    let setSortOrder: (FileSortOrder) -> Void
    /// Pictures of the vault whose name matches, for a folder's picture; recent ones for an empty query.
    let findPictures: (String) async -> [VaultPath]
    /// Deletes the items one by one, as the file tree does; the question was asked already.
    let deleteItems: ([VaultPath]) -> Void
    /// Makes a copy of each item beside it.
    let duplicateItems: ([VaultPath]) -> Void
    /// Shows the system's share sheet with the files.
    let shareFiles: ([VaultPath]) -> Void
    /// Asks which folder the items move to.
    let requestMove: ([VaultPath]) -> Void
    /// Renames an item to a name its tile's field checked.
    let renameItem: (VaultPath, String) async -> Void
    /// On the Mac, the items the grid highlights while it has the keyboard, so the File menu's Move to Trash (⌘⌫),
    /// Duplicate (⌘D), Rename… and the rest act on them as Finder's do; empty once the grid lets the keyboard go.
    let showKeyboardSelection: ([VaultEntry]) -> Void
    /// Lets File › Rename… and a tile's Rename… rename a listed tile in place while the library is on screen.
    let attachNaming: (LibraryTileNaming) -> Void
    let detachNaming: (LibraryTileNaming) -> Void
}

/// How each item is named and marked, and its menu: the file tree's own.
struct LibraryEntryPresentation {
    let displayName: (VaultPath) -> String
    let isBookmarked: (VaultPath) -> Bool
    let menu: (VaultEntry) -> VaultEntryMenu
    /// The menu's actions as VoiceOver's custom actions.
    let accessibilityActions: (VaultEntry) -> [LibraryEntryAction]
    /// Where a file is on disk, for a drag; nil outside the vault.
    let fileLocation: (VaultPath) -> URL?
    /// Saves an item's edits before a drag takes its file out of Graphite.
    var saveEdits: @MainActor @Sendable (VaultPath) async -> Void = { _ in }
}

/// One action of an item's menu, as VoiceOver offers it.
struct LibraryEntryAction: Identifiable {
    let action: VaultEntryAction
    let title: String
    let perform: () -> Void

    var id: VaultEntryAction { action }
}
