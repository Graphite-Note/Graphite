/**
 * File: LibraryDragging.swift
 * ---------------------------
 * Layer: UI
 * Description: What a drag of the library's tiles carries. The grids begin the drags themselves
 *              (LibraryGridDragAndDrop.swift, MacLibraryGridDragAndDrop.swift).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 31/12/2026
 */

import GraphiteCore

extension LibraryEntryPresentation {
    /// What a drag of the item at `rawPath` carries.
    func draggedItem(forRawPath rawPath: String) -> VaultItemTransfer {
        let location = (try? VaultPath(rawPath)).flatMap(fileLocation) // A name no vault path can hold has no file to give.
        var item = VaultItemTransfer(path: rawPath, fileLocation: location, vaultRoot: fileLocation(.root))
        if let path = try? VaultPath(rawPath) { item.saveEdits = { [saveEdits] in await saveEdits(path) } } // As above.
        return item
    }
}
