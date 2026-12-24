/**
 * File: LibraryTileSpokenLabel.swift
 * ----------------------------------
 * Layer: UI
 * Description: What a library tile says under its name and what VoiceOver reads for it, on the Mac's tiles and in the
 *              iPad's and the iPhone's grid.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// What VoiceOver reads for a library tile: a file as its name, kind and date; a folder as its
/// name, its look and how many items it holds. The favorite state is spoken as the tile's value,
/// and being chosen by the selection trait, so no label repeats either.
enum LibraryTileSpokenLabel {
    static func file(name: String, kind: String, modifiedText: String) -> String {
        "\(name), \(kind), \(modifiedText)"
    }

    /// `lookDescription` is the folder's color and symbol as `FolderStyle.spokenDescription` words it; nil for a plain folder.
    static func folder(name: String, lookDescription: String?, itemCount: Int?) -> String {
        var parts = [name, "Folder"]
        if let lookDescription, !lookDescription.isEmpty { parts.append(lookDescription) }
        if let itemCount { parts.append(itemCountText(itemCount)) }
        return parts.joined(separator: ", ")
    }

    /// "12 items", "1 item", as under a folder's name in the Files app.
    static func itemCountText(_ count: Int) -> String {
        count == 1 ? "1 item" : "\(count) items"
    }
}

/// The words of one tile, read from the library.
@MainActor
enum LibraryTileWording {
    /// A folder says how many items it holds, as the Files app does; a file says the date its listing is sorted by.
    static func subtitle(of entry: VaultEntry, in library: LibraryModel, sortOrder: FileSortOrder) -> String {
        if entry.isDirectory, let itemCount = library.folderItemCounts.counts[entry.path] { return LibraryTileSpokenLabel.itemCountText(itemCount) }
        return dateStyle.format(sortOrder.shownDate(of: entry))
    }

    /// The date under a file's name; one style for every tile, rather than one made each time a tile is drawn.
    private static let dateStyle = Date.FormatStyle(date: .abbreviated, time: .omitted)

    /// A file as name, kind and date; a folder as name, look and item count.
    static func spokenLabel(of entry: VaultEntry, displayName: String, in library: LibraryModel, sortOrder: FileSortOrder) -> String {
        guard entry.isDirectory else {
            let dateText = sortOrder.shownDate(of: entry).formatted(date: .abbreviated, time: .shortened)
            return LibraryTileSpokenLabel.file(name: displayName, kind: entry.kind.libraryTitle, modifiedText: dateText)
        }
        return LibraryTileSpokenLabel.folder(name: displayName, lookDescription: library.folderLooks.shownLook(of: entry.path).style?.spokenDescription,
                                             itemCount: library.folderItemCounts.counts[entry.path])
    }
}
