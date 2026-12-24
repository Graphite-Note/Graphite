/**
 * File: LibraryTileSelection.swift
 * --------------------------------
 * Layer: UI
 * Description: What a library tile shows of the choice: nothing, that it can be chosen, that it is chosen, or the Mac's highlight.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import GraphiteCore

/// Whether a tile is being chosen along with others, and if so whether it is chosen; on the Mac, whether it is highlighted
/// outside choosing.
enum LibraryTileSelection: Equatable {
    case notSelecting
    case unchosen
    case chosen
    /// Highlighted by a click or a key on the Mac, without choosing several, as the Finder highlights an icon.
    case highlighted

    var isSelecting: Bool { self == .unchosen || self == .chosen }
    /// Drawn with the selection's tint.
    var isMarked: Bool { self == .chosen || self == .highlighted }

    init(of path: VaultPath, in selection: LibrarySelection) {
        let isChosen = selection.isChosen(path)
        guard selection.isSelecting else {
            self = isChosen ? .highlighted : .notSelecting
            return
        }
        self = isChosen ? .chosen : .unchosen
    }
}
