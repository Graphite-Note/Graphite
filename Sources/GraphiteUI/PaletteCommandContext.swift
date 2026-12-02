/**
 * File: PaletteCommandContext.swift
 * ---------------------------------
 * Layer: UI
 * Description: What the iPhone's find field lists first after a bare ">": the commands for what is in front. With a note open
 *              its own commands (Find in Note, Export as PDF, Move, Rename ...) come before those of the file list behind it
 *              (Filter Files by Name, Collapse All Folders, Switch Vault ...); with the file list in front, the other way round.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import Foundation

enum PaletteCommandContext: Equatable {
    /// A note, a PDF or another document is in front.
    case document
    /// The file list is in front.
    case fileList

    /// The commands that act on the file list: its filter, its folders, its search and the vault it lists.
    static let fileListCommandIdentifiers: Set<String> = ["filter-files", "collapse-folders", "new-folder", "vaults", "search"]

    /// The document's commands people reach for most, in the order they are listed before any is used.
    static let leadingDocumentCommandIdentifiers = [
        "find-in-note", "export-pdf", "move", "rename", "bookmarks-file", "copy-url", "replace-in-note", "toggle-reading",
        "toggle-right-sidebar", "pin-tab", "print-file", "copy", "delete", "reveal",
    ]

    /// The identifiers in two groups, the ones to list first and then the others, each in the order given except that the
    /// document's own leading commands come first among a document's. Use (`Frecency`) orders within each group.
    func groups(of identifiers: [String]) -> [[String]] {
        let fileListIdentifiers = identifiers.filter { identifier in Self.fileListCommandIdentifiers.contains(identifier) }
        let otherIdentifiers = identifiers.filter { identifier in !Self.fileListCommandIdentifiers.contains(identifier) }
        switch self {
        case .fileList:
            return [fileListIdentifiers, otherIdentifiers]
        case .document:
            let leading = Self.leadingDocumentCommandIdentifiers.filter { identifier in otherIdentifiers.contains(identifier) }
            let rest = otherIdentifiers.filter { identifier in !leading.contains(identifier) }
            return [leading + rest, fileListIdentifiers]
        }
    }
}
