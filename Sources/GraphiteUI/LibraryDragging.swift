/**
 * File: LibraryDragging.swift
 * ---------------------------
 * Layer: UI
 * Description: What a drag of the library's tiles carries, and on the Mac the grid's drag container, through which a drag
 *              that starts on a chosen tile carries every chosen tile. The iPad's and the iPhone's grid drags its cells
 *              (LibraryGridDragAndDrop.swift).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import GraphiteCore
import SwiftUI

extension LibraryEntryPresentation {
    /// What a drag of the item at `rawPath` carries.
    func draggedItem(forRawPath rawPath: String) -> VaultItemTransfer {
        let location = (try? VaultPath(rawPath)).flatMap(fileLocation) // A name no vault path can hold has no file to give.
        var item = VaultItemTransfer(path: rawPath, fileLocation: location, vaultRoot: fileLocation(.root))
        if let path = try? VaultPath(rawPath) { item.saveEdits = { [saveEdits] in await saveEdits(path) } } // As above.
        return item
    }
}

#if os(macOS)
/// The Mac's grid: a drag that starts on a chosen tile carries every chosen tile.
struct LibraryGridDragContainer: ViewModifier {
    let entries: LibraryEntryPresentation
    let chosenRawPaths: [String]

    func body(content: Content) -> some View {
        content
            .dragContainer(for: VaultItemTransfer.self, itemID: \.path) { draggedPaths in draggedPaths.map(entries.draggedItem(forRawPath:)) }
            .dragContainerSelection(chosenRawPaths)
    }
}
#endif
