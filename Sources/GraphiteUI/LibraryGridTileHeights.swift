/**
 * File: LibraryGridTileHeights.swift
 * ----------------------------------
 * Layer: UI
 * Description: The heights of the library's tiles measured so far, which a grid lays its rows out from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import CoreGraphics
import GraphiteCore

/// The heights of the tiles measured so far, by file, in columns of one width.
struct LibraryGridTileHeights {
    private struct Measurement {
        let height: CGFloat
        /// What the height was measured from.
        let name: String
        let accessoryWidth: CGFloat
    }

    private var width: CGFloat = 0
    private var measurements: [VaultPath: Measurement] = [:]

    func known(for path: VaultPath, width: CGFloat) -> CGFloat? {
        width == self.width && !measurements.isEmpty ? measurements[path]?.height : nil
    }

    mutating func remember(_ height: CGFloat, for path: VaultPath, name: String, accessoryWidth: CGFloat, width: CGFloat) {
        if width != self.width {
            self.width = width
            measurements = [:]
        }
        measurements[path] = Measurement(height: height, name: name, accessoryWidth: accessoryWidth)
    }

    /// Forgets a tile measured with another name or accessory; whether there was one.
    mutating func forget(_ path: VaultPath, unlessNamed name: String, accessoryWidth: CGFloat) -> Bool {
        guard let measurement = measurements[path], measurement.name != name || measurement.accessoryWidth != accessoryWidth else { return false }
        measurements[path] = nil
        return true
    }

    mutating func forgetAll() { measurements = [:] }
}
