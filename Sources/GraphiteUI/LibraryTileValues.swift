/**
 * File: LibraryTileValues.swift
 * -----------------------------
 * Layer: UI
 * Description: What the library knows of the tiles on screen, by path: a tile that reads one path's value is told of that
 *              path's changes alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Observation
import GraphiteCore

/// Values by path, each observed by itself.
///
/// A dictionary in an observed model is one value: each preview that arrived, and each tile that left the screen, had every
/// tile shown read and draw itself again. A folder scrolled in one jump did so often enough for UIKit to report a loop.
@MainActor
final class LibraryTileValues<Value> {
    /// One path's value. Its readers are told by the version, so also of a value set again or taken away twice.
    @MainActor @Observable
    final class Slot {
        private var version = 0
        @ObservationIgnored private var storedValue: Value?

        var value: Value? {
            get {
                _ = version
                return storedValue
            }
            set {
                storedValue = newValue
                version &+= 1
            }
        }
    }

    private var slots: [VaultPath: Slot] = [:]

    /// The paths that have a value. Not observed, as are the number of them and their values together.
    private(set) var paths: Set<VaultPath> = []
    var count: Int { paths.count }
    var isEmpty: Bool { paths.isEmpty }

    subscript(path: VaultPath) -> Value? {
        get {
            if let slot = slots[path] { return slot.value }
            // The reader is told when the value comes.
            let slot = Slot()
            slots[path] = slot
            return slot.value
        }
        set {
            if newValue == nil { paths.remove(path) } else { paths.insert(path) }
            if let slot = slots[path] {
                // Without a value the slot goes too: a reader still there is told, and asks for a new one.
                if newValue == nil { slots[path] = nil }
                slot.value = newValue
            } else if let newValue {
                let slot = Slot()
                slot.value = newValue
                slots[path] = slot
            }
        }
    }

    func removeAll() {
        let readSlots = slots.values
        slots = [:]
        paths = []
        for slot in readSlots { slot.value = nil }
    }
}

/// Tells a grid's cell that the value of the tile it shows has changed.
///
/// UIKit follows what a cell reads as it updates, but can lose a change that comes right after the update: once many tiles
/// changed in one moment it reports a loop, and a tile whose preview came some milliseconds later stayed a blank page until
/// it left the screen (HUNT-1244, measured on iOS 27.2).
@MainActor
final class LibraryTileValueFollower {
    /// The path whose next change is waited for.
    private var followedPath: VaultPath?

    /// Calls `changed` once, on a later turn, when the path's value is next set or taken away. Asked again for the same path
    /// it waits on, so a cell can ask at each update.
    func follow<Value>(_ path: VaultPath, in values: LibraryTileValues<Value>, changed: @escaping @MainActor () -> Void) {
        guard path != followedPath else { return }
        followedPath = path
        withObservationTracking { _ = values[path] } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.followedPath == path else { return }
                self.followedPath = nil
                changed()
            }
        }
    }
}
