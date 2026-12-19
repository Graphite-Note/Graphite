/**
 * File: ASCIIMarkerSearch.swift
 * -----------------------------
 * Layer: Core
 * Description: Fast checks for short ASCII markers (`![`, `<span`, `~={`) in a line or a whole note, read as UTF-8 or
 *              UTF-16 code units instead of by Character, for the scans that decide whether a line or a note needs a
 *              closer look. A check never misses a marker the closer look would find; it may answer yes where the
 *              closer look then finds nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import Foundation

public enum ASCIIMarkerSearch {
    /// Whether `line` holds the ASCII `marker`, compared byte for byte. Foundation's `contains` compares Characters,
    /// so a marker whose last character takes a combining mark is not found there but is here: callers use this as
    /// the gate before parsing the line, which decides.
    public static func contains(_ marker: StaticString, inLine line: some StringProtocol) -> Bool {
        let markerLength = marker.utf8CodeUnitCount
        guard markerLength > 0 else { return true }
        return marker.withUTF8Buffer { markerBytes in
            let firstMarkerByte = markerBytes[0]
            let search = { (lineBytes: UnsafeBufferPointer<UInt8>) -> Bool in
                guard lineBytes.count >= markerLength else { return false }
                var lineIndex = 0
                let lastStart = lineBytes.count - markerLength
                while lineIndex <= lastStart {
                    if lineBytes[lineIndex] == firstMarkerByte {
                        var markerIndex = 1
                        while markerIndex < markerLength && lineBytes[lineIndex + markerIndex] == markerBytes[markerIndex] { markerIndex += 1 }
                        if markerIndex == markerLength { return true }
                    }
                    lineIndex += 1
                }
                return false
            }
            if let found = line.utf8.withContiguousStorageIfAvailable(search) { return found }
            let copiedBytes = Array(line.utf8)
            return copiedBytes.withUnsafeBufferPointer(search)
        }
    }

    /// Whether `text` may hold one of `markers`, each ASCII, compared without case as `NSString.range(of:options:
    /// .caseInsensitive)` would compare them. One pass over the text replaces a search per marker. A code unit outside
    /// ASCII where a marker's letter is expected counts as that letter, since case folding can turn some of them into
    /// ASCII letters (U+017F folds to `s`): the answer is then yes, never a missed marker.
    public static func mayContainAnyCaseInsensitively(_ markers: [String], in text: NSString) -> Bool {
        let lowercasedMarkers = markers.map { marker in Array(marker.lowercased().utf16) }.filter { marker in !marker.isEmpty }
        guard !lowercasedMarkers.isEmpty else { return false }
        let longestMarkerLength = lowercasedMarkers.map(\.count).max() ?? 0
        var startsMarker = [Bool](repeating: false, count: 128)
        for marker in lowercasedMarkers where marker[0] < 128 { startsMarker[Int(marker[0])] = true }
        let textLength = text.length
        let chunkLength = 16_384
        var buffer = [unichar](repeating: 0, count: chunkLength + longestMarkerLength)
        var chunkStart = 0
        while chunkStart < textLength {
            // Each chunk reads past its end by the longest marker, so a marker across two chunks is seen whole.
            let readLength = min(chunkLength + longestMarkerLength - 1, textLength - chunkStart)
            let found = buffer.withUnsafeMutableBufferPointer { units -> Bool in
                text.getCharacters(units.baseAddress!, range: NSRange(location: chunkStart, length: readLength))
                let startLimit = min(chunkLength, readLength)
                for unitIndex in 0..<startLimit {
                    let unit = units[unitIndex]
                    guard unit < 128, startsMarker[Int(unit)] else { continue }
                    for marker in lowercasedMarkers where marker[0] == unit {
                        guard unitIndex + marker.count <= readLength else { continue }
                        var markerIndex = 1
                        while markerIndex < marker.count {
                            let textUnit = units[unitIndex + markerIndex]
                            let lowercasedUnit = textUnit >= 0x41 && textUnit <= 0x5A ? textUnit + 0x20 : textUnit
                            guard lowercasedUnit == marker[markerIndex] || textUnit >= 128 else { break }
                            markerIndex += 1
                        }
                        if markerIndex == marker.count { return true }
                    }
                }
                return false
            }
            if found { return true }
            chunkStart += chunkLength
        }
        return false
    }
}
