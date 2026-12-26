/**
 * File: LibraryScrollPlaces.swift
 * -------------------------------
 * Layer: UI
 * Description: Where the folders of the library were scrolled to, so that a folder comes back as it was left: after a file
 *              opened from it, and on the way back up from a folder inside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

import GraphiteCore
import CoreGraphics

/// The tile at the top of a grid, which stays at the top in a window of another width, where the rows hold other tiles.
struct LibraryScrollPlace: Equatable {
    let topTile: VaultPath
    /// How far the grid was scrolled past the tile's top; negative in the space above its row.
    let distanceBelowTileTop: CGFloat
}

/// The places of one vault's folders, for as long as its library lives. A grid writes its own as it leaves the window.
@MainActor
final class LibraryScrollPlaces {
    private var places: [VaultPath: LibraryScrollPlace] = [:]

    func place(in folder: VaultPath) -> LibraryScrollPlace? { places[folder] }

    /// `place` is nil for a folder left at its top.
    func remember(_ place: LibraryScrollPlace?, in folder: VaultPath) { places[folder] = place }

    /// A folder opened from the one around it starts at its top. The folders around it keep their places, for the way back;
    /// Home goes to the top of the vault all the same.
    func prepare(toShow shownFolder: VaultPath, after folder: VaultPath, fromItsTop: Bool = false) {
        let isOnTheWayBack = folder.isInside(shownFolder) && !fromItsTop
        places = places.filter { place in shownFolder.isInside(place.key) && (place.key != shownFolder || isOnTheWayBack) }
    }
}
