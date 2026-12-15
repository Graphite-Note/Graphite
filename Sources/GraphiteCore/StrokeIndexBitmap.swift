/**
 * File: StrokeIndexBitmap.swift
 * -----------------------------
 * Layer: Core
 * Description: A set of a drawing's stroke indexes kept as one bit per stroke, the form in which a drawing's editing
 *              record and the lasso's copied ink keep which strokes PencilKit's archive gives back with the wrong ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */
import Foundation

/// Bit `index % 8` of byte `index / 8` is set for each stroke index of the set. Thousands of strokes are one small
/// `Data`: one object of a drawing's property list record, whose object count is bounded, where an array of numbers
/// would be one object per stroke.
public enum StrokeIndexBitmap {
    private static let bitsPerByte = 8

    /// The bitmap of `strokeIndexes`, as long as its highest index needs; empty for an empty set.
    public static func bitmap(of strokeIndexes: IndexSet) -> Data {
        guard let highestIndex = strokeIndexes.last, let lowestIndex = strokeIndexes.first, lowestIndex >= 0 else { return Data() }
        var bytes = [UInt8](repeating: 0, count: highestIndex / bitsPerByte + 1)
        for strokeIndex in strokeIndexes {
            bytes[strokeIndex / bitsPerByte] |= UInt8(1) << UInt8(strokeIndex % bitsPerByte)
        }
        return Data(bytes)
    }

    /// The stroke indexes whose bits are set in `bitmap`.
    public static func strokeIndexes(in bitmap: Data) -> IndexSet {
        var strokeIndexes = IndexSet()
        for (byteIndex, byte) in bitmap.enumerated() where byte != 0 {
            for bitIndex in 0..<bitsPerByte where byte & (UInt8(1) << UInt8(bitIndex)) != 0 {
                strokeIndexes.insert(byteIndex * bitsPerByte + bitIndex)
            }
        }
        return strokeIndexes
    }
}
