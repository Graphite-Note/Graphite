/**
 * File: LibrarySelection.swift
 * ----------------------------
 * Layer: UI
 * Description: Which tiles of the library's folder are chosen or highlighted, and how a click, a tap or an arrow key
 *              changes them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import GraphiteCore

/// Which tiles of the library's folder are chosen while the person selects several, or on the Mac highlighted outside
/// it, and the rules for choosing: a tap toggles one tile, a click on the Mac replaces the choice, a ⌘-click toggles,
/// a ⇧-click extends from the last tile chosen and the arrow keys move it, as the Finder does.
/// Pure values, so every rule is tested without a window.
struct LibrarySelection: Equatable {
    /// How a click or tap changes the choice.
    enum Gesture: Equatable {
        /// The tile alone is chosen (a click on the Mac).
        case replace
        /// The tile is added when it was not chosen and removed when it was (a tap, a ⌘-click).
        case toggle
        /// Every tile from the last one chosen to this one is added (a ⇧-click).
        case extendRange
    }

    /// Whether tiles are chosen instead of opened.
    private(set) var isSelecting = false
    private(set) var chosenPaths: Set<VaultPath> = []
    /// The tile the next range starts from: the last one chosen or toggled on.
    private(set) var anchorPath: VaultPath?
    /// The tile the arrow keys move from: the last one clicked or reached with a key.
    private(set) var focusPath: VaultPath?

    var chosenCount: Int { chosenPaths.count }

    /// Starts choosing, with nothing chosen yet.
    mutating func begin() {
        isSelecting = true
    }

    /// Stops choosing and forgets the choice.
    mutating func end() {
        self = LibrarySelection()
    }

    /// Applies a click or tap on `path`. `orderedPaths` are the tiles in the order shown, which a range follows.
    mutating func apply(_ gesture: Gesture, to path: VaultPath, among orderedPaths: [VaultPath]) {
        switch gesture {
        case .replace:
            chosenPaths = [path]
            anchorPath = path
            focusPath = path
        case .toggle:
            if chosenPaths.remove(path) == nil {
                chosenPaths.insert(path)
                anchorPath = path
            }
            focusPath = path
        case .extendRange:
            guard let anchorPath, let anchorPosition = orderedPaths.firstIndex(of: anchorPath),
                  let position = orderedPaths.firstIndex(of: path) else {
                apply(.replace, to: path, among: orderedPaths)
                return
            }
            chosenPaths.formUnion(orderedPaths[min(anchorPosition, position)...max(anchorPosition, position)])
            focusPath = path
        }
    }

    /// An arrow key: the tile reached is chosen alone, or with ⇧ the tiles from the anchor to it, as the Finder's icon
    /// view moves its highlight. `columnCount` is how many tiles a row of the grid holds.
    mutating func move(_ direction: LibraryGridMove.Direction, extending: Bool, among orderedPaths: [VaultPath], columnCount: Int) {
        let startPosition = (focusPath ?? anchorPath).flatMap { path in orderedPaths.firstIndex(of: path) }
        guard let target = LibraryGridMove.target(from: startPosition, direction: direction, count: orderedPaths.count, columnCount: columnCount)
        else { return }
        guard extending, let anchorPath, let anchorPosition = orderedPaths.firstIndex(of: anchorPath) else {
            apply(.replace, to: orderedPaths[target], among: orderedPaths)
            return
        }
        chosenPaths = Set(orderedPaths[min(anchorPosition, target)...max(anchorPosition, target)])
        focusPath = orderedPaths[target]
    }

    mutating func selectAll(of orderedPaths: [VaultPath]) {
        chosenPaths = Set(orderedPaths)
        anchorPath = orderedPaths.last
    }

    mutating func deselectAll() {
        chosenPaths = []
        anchorPath = nil
        focusPath = nil
    }

    /// Drops the tiles that are no longer listed, after a move, a deletion or another app's change.
    mutating func keepListed(_ orderedPaths: [VaultPath]) {
        let listedPaths = Set(orderedPaths)
        chosenPaths.formIntersection(listedPaths)
        if let anchorPath, !listedPaths.contains(anchorPath) { self.anchorPath = nil }
        if let focusPath, !listedPaths.contains(focusPath) { self.focusPath = nil }
    }

    func isChosen(_ path: VaultPath) -> Bool { chosenPaths.contains(path) }

    /// The chosen tiles in the order they are shown.
    func chosenPaths(in orderedPaths: [VaultPath]) -> [VaultPath] {
        orderedPaths.filter(chosenPaths.contains)
    }

    /// The one chosen tile, which Return renames; nil with none or several chosen, or when it is not listed. The tile the
    /// keys move from (`focusPath`) can be another: a ⌘-click that takes a tile out of the choice leaves the keys there.
    func onlyChosenPath(in orderedPaths: [VaultPath]) -> VaultPath? {
        guard chosenPaths.count == 1, let chosenPath = chosenPaths.first, orderedPaths.contains(chosenPath) else { return nil }
        return chosenPath
    }

    /// Whether every listed tile is chosen: the Select All button then offers to clear the choice.
    /// The choice only holds listed tiles (`keepListed`), so counting is enough.
    func hasChosenAll(listedCount: Int) -> Bool {
        listedCount > 0 && chosenPaths.count == listedCount
    }
}
