/**
 * File: VaultEntryMenuItem.swift
 * ------------------------------
 * Layer: UI
 * Description: The entries of a file's or folder's menu as values, from which SwiftUI's menus (the file tree's) and the
 *              UIKit menu of the library's grid are both made, so the two always offer the same.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import SwiftUI
import GraphiteCore

/// One entry of a file's or folder's menu.
struct VaultEntryMenuItem: Identifiable {
    /// Which entry it is; a menu holds each once.
    enum Identifier: Hashable {
        case reviewVersions
        case entryAction(VaultEntryAction)
        case openInNewWindow
        case transcribeRecording
        case share
        case copyLink, copyVaultPath, copyGraphiteURL
        case revealInFinder
        case exportToPDF, startPresentation
        case create(CreationKind)
        case newFolder
        case showInGraph
        case pluginActions
        case customizeFolder
        /// Entries for several chosen items at once.
        case duplicateChosen, moveChosen, deleteChosen
    }

    let id: Identifier
    let title: String
    let systemImage: String
    var isDestructive = false
    var isEnabled = true
    /// Why the entry is off, for one that says so.
    var unavailableReason: String?
    /// What choosing the entry does.
    let perform: @MainActor () -> Void

    init(_ id: Identifier, _ title: String, systemImage: String, isDestructive: Bool = false, isEnabled: Bool = true,
         unavailableReason: String? = nil, perform: @escaping @MainActor () -> Void) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isDestructive = isDestructive
        self.isEnabled = isEnabled
        self.unavailableReason = unavailableReason
        self.perform = perform
    }
}

/// The entries between two separators of a menu.
struct VaultEntryMenuSection: Identifiable {
    enum Identifier: Hashable {
        case conflicts, opening, changing, removing
    }

    let id: Identifier
    let items: [VaultEntryMenuItem]
}

/// What the window around a menu offers its entries, which SwiftUI's views read from their environment.
struct VaultEntryMenuSurroundings {
    var supportsMultipleWindows = false
    var notePDFExport: NotePDFExportAction?
    var notePresentation: NotePresentationAction?
}

extension VaultEntryMenuSurroundings {
    init(_ environment: EnvironmentValues) {
        self.init(supportsMultipleWindows: environment.supportsMultipleWindows, notePDFExport: environment.notePDFExport,
                  notePresentation: environment.notePresentation)
    }
}
