/**
 * File: SharedCharacters.swift
 * ----------------------------
 * Layer: Core
 * Description: How many characters two texts share at their start and at their end, read in blocks.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation

/// Two versions of a long note share nearly all of their characters. The other panes and tabs that have the note open compare
/// them with every letter typed, and an edit worked out on a copy of the note is found by comparing the two. Asked for one
/// character at a time, the texts answered as many calls as the note has characters; here they copy a block of them at a time.
public enum SharedCharacters {
    /// The characters copied at once: a block of each text stays in the processor's fastest memory.
    public static let blockLength = 4_096

    /// How many characters `text` and `otherText` start with alike, `limit` at most.
    public static func prefixLength(of text: NSString, and otherText: NSString, limit: Int) -> Int {
        withBlocks(limit: limit) { block, otherBlock in
            var sharedLength = 0
            while sharedLength < limit {
                let range = NSRange(location: sharedLength, length: min(blockLength, limit - sharedLength))
                text.getCharacters(block, range: range)
                otherText.getCharacters(otherBlock, range: range)
                if memcmp(block, otherBlock, range.length * MemoryLayout<unichar>.stride) != 0 {
                    return sharedLength + ((0..<range.length).first { index in block[index] != otherBlock[index] } ?? range.length)
                }
                sharedLength += range.length
            }
            return sharedLength
        }
    }

    /// How many characters `text` and `otherText` end with alike, `limit` at most.
    public static func suffixLength(of text: NSString, and otherText: NSString, limit: Int) -> Int {
        let length = text.length, otherLength = otherText.length
        return withBlocks(limit: limit) { block, otherBlock in
            var sharedLength = 0
            while sharedLength < limit {
                let count = min(blockLength, limit - sharedLength)
                text.getCharacters(block, range: NSRange(location: length - sharedLength - count, length: count))
                otherText.getCharacters(otherBlock, range: NSRange(location: otherLength - sharedLength - count, length: count))
                if memcmp(block, otherBlock, count * MemoryLayout<unichar>.stride) != 0 {
                    let lastDifference = (0..<count).last { index in block[index] != otherBlock[index] } ?? -1
                    return sharedLength + count - 1 - lastDifference
                }
                sharedLength += count
            }
            return sharedLength
        }
    }

    private static func withBlocks(limit: Int, _ compare: (UnsafeMutablePointer<unichar>, UnsafeMutablePointer<unichar>) -> Int) -> Int {
        guard limit > 0 else { return 0 }
        let count = min(limit, blockLength)
        return withUnsafeTemporaryAllocation(of: unichar.self, capacity: 2 * count) { characters in
            guard let block = characters.baseAddress else { return 0 }
            return compare(block, block + count)
        }
    }
}
