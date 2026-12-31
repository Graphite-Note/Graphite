/**
 * File: EncodedScalarNode.swift
 * -----------------------------
 * Layer: Index
 * Description: Reads a stored property that is a single value without JSONDecoder, for bases over many files.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

extension VaultIndex {
    /// Decodes the stored JSON of the most common property value, a scalar such as
    /// `{"scalar":{"text":"EE330","isPlain":true}}` (keys in either order), without
    /// `JSONDecoder`, which dominates record loading. The only escape it reads is `\/`,
    /// which `JSONEncoder` writes for every slash in a path or web address. Anything else,
    /// including any other escape or a control character, returns nil so the caller falls
    /// back to `JSONDecoder`; both paths decode identically.
    static func decodedScalarNode(_ encodedNode: String) -> BaseFrontmatterNode? {
        var encodedNode = encodedNode
        return encodedNode.withUTF8 { bytes in
            var reader = EncodedScalarReader(bytes: bytes)
            return reader.node()
        }
    }
}

/// Reads one stored scalar where its bytes lie: a base over a whole vault reads one for every property of every file.
private struct EncodedScalarReader {
    let bytes: UnsafeBufferPointer<UInt8>
    private var position = 0

    init(bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }

    mutating func node() -> BaseFrontmatterNode? {
        guard consume("{\"scalar\":{") else { return nil }
        var text: String?
        var isPlain: Bool?
        for fieldIndex in 0..<2 {
            if fieldIndex > 0 { guard consume(",") else { return nil } }
            if text == nil, consume("\"text\":\"") {
                text = textUpToQuote()
                guard text != nil else { return nil }
            } else if isPlain == nil, consume("\"isPlain\":") {
                if consume("true") { isPlain = true } else if consume("false") { isPlain = false } else { return nil }
            } else {
                return nil
            }
        }
        guard consume("}}"), position == bytes.count, let text, let isPlain else { return nil }
        return .scalar(text: text, isPlain: isPlain)
    }

    private mutating func consume(_ literal: StaticString) -> Bool {
        let count = literal.utf8CodeUnitCount
        guard position + count <= bytes.count, let start = bytes.baseAddress,
              memcmp(start + position, literal.utf8Start, count) == 0 else { return false }
        position += count
        return true
    }

    /// The text from here to its closing quote; nil for an escape other than `\/`, a control character or no quote.
    private mutating func textUpToQuote() -> String? {
        let start = position
        var hasEscapedSlash = false
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            if byte == UInt8(ascii: "\"") {
                let written = UnsafeBufferPointer(rebasing: bytes[start..<position - 1])
                guard hasEscapedSlash else { return String(decoding: written, as: UTF8.self) }
                // Every backslash that got here stands before a slash.
                return String(decoding: written.filter { writtenByte in writtenByte != UInt8(ascii: "\\") }, as: UTF8.self)
            }
            if byte == UInt8(ascii: "\\") {
                guard position < bytes.count, bytes[position] == UInt8(ascii: "/") else { return nil }
                position += 1
                hasEscapedSlash = true
            } else if byte < 0x20 {
                return nil
            }
        }
        return nil
    }
}
