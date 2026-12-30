/**
 * File: PDFSyntaxScanner.swift
 * ----------------------------
 * Layer: Apple
 * Description: Reads the values a PDF's bytes hold (numbers, names, texts, arrays, dictionaries, references), and where each is.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation

/// A PDF value as far as rewriting a file needs it: strings keep their decoded bytes, numbers
/// that are not integers are not kept.
enum PDFSyntaxValue: Equatable {
    case integer(Int)
    case otherNumber
    case boolean(Bool)
    case null
    case name(String)
    case string(Data)
    case array([PDFSyntaxValue])
    indirect case dictionary(PDFSyntaxDictionary)
    /// An indirect reference, by object number.
    case reference(Int)

    func collectReferences(into references: inout [Int]) {
        switch self {
        case .reference(let number): references.append(number)
        case .array(let elements): for element in elements { element.collectReferences(into: &references) }
        case .dictionary(let dictionary): for value in dictionary.entries.values { value.collectReferences(into: &references) }
        default: break
        }
    }
}

struct PDFSyntaxDictionary: Equatable {
    var entries: [String: PDFSyntaxValue] = [:]
    /// Where each value's text is in the file.
    var sourceRanges: [String: Range<Int>] = [:]
    /// Where each key and its value are in the file, together.
    var entryRanges: [String: Range<Int>] = [:]

    /// Moves what another entry of `key` replaced to a key of its own, before the new one's ranges are set.
    fileprivate mutating func keepEarlierEntry(_ earlierValue: PDFSyntaxValue, of key: String, as newKey: String) {
        entries[newKey] = earlierValue
        sourceRanges[newKey] = sourceRanges.removeValue(forKey: key)
        entryRanges[newKey] = entryRanges.removeValue(forKey: key)
    }

    /// Makes room for as many entries as an annotation, a page or a font has, so that few of them move while it is read.
    fileprivate mutating func reserveRoom() {
        entries.reserveCapacity(12)
        sourceRanges.reserveCapacity(12)
        entryRanges.reserveCapacity(12)
    }
}

/// Reads PDF tokens and values from the file's bytes (ISO 32000-1, section 7.2 and 7.3).
struct PDFSyntaxScanner {
    /// Arrays and dictionaries nested deeper than this are refused, so a damaged file
    /// cannot exhaust the stack.
    private static let maximumNesting = 256

    let bytes: UnsafeRawBufferPointer
    var position = 0

    init(bytes: UnsafeRawBufferPointer) { self.bytes = bytes }

    /// NUL, tab, line feed, form feed, carriage return and space, one bit each.
    private static let whitespaceBits: UInt64 = 1 << 0x00 | 1 << 0x09 | 1 << 0x0A | 1 << 0x0C | 1 << 0x0D | 1 << 0x20
    /// `(`, `)`, `<`, `>`, `/` and `%`, and past 64 `[`, `]`, `{` and `}`.
    private static let lowDelimiterBits: UInt64 = 1 << 0x28 | 1 << 0x29 | 1 << 0x3C | 1 << 0x3E | 1 << 0x2F | 1 << 0x25
    private static let highDelimiterBits: UInt64 = 1 << (0x5B - 64) | 1 << (0x5D - 64) | 1 << (0x7B - 64) | 1 << (0x7D - 64)

    @inline(__always)
    static func isWhitespace(_ byte: UInt8) -> Bool { byte <= 0x20 && whitespaceBits >> UInt64(byte) & 1 != 0 }

    /// Neither whitespace nor a delimiter.
    @inline(__always)
    static func isRegular(_ byte: UInt8) -> Bool {
        if byte < 64 { return (whitespaceBits | lowDelimiterBits) >> UInt64(byte) & 1 == 0 }
        return byte >= 128 || highDelimiterBits >> UInt64(byte - 64) & 1 == 0
    }

    @inline(__always)
    private static func isDigit(_ byte: UInt8) -> Bool { byte &- UInt8(ascii: "0") < 10 }

    /// Moves past whitespace and comments and returns the new position.
    @discardableResult
    mutating func skipWhitespaceAndComments() -> Int {
        while position < bytes.count {
            let byte = bytes[position]
            if Self.isWhitespace(byte) {
                position += 1
            } else if byte == UInt8(ascii: "%") {
                while position < bytes.count, bytes[position] != 0x0A, bytes[position] != 0x0D { position += 1 }
            } else {
                break
            }
        }
        return position
    }

    /// The run of regular characters at the position, as text.
    mutating func readKeyword() -> String? {
        skipWhitespaceAndComments()
        let start = position
        while position < bytes.count, Self.isRegular(bytes[position]) { position += 1 }
        guard position > start else { return nil }
        return String(decoding: UnsafeRawBufferPointer(rebasing: bytes[start..<position]), as: UTF8.self)
    }

    mutating func readUnsignedInteger() -> Int? {
        skipWhitespaceAndComments()
        let start = position
        var number = 0
        while position < bytes.count, bytes[position] >= UInt8(ascii: "0"), bytes[position] <= UInt8(ascii: "9") {
            let (product, multiplicationOverflowed) = number.multipliedReportingOverflow(by: 10)
            let (sum, additionOverflowed) = product.addingReportingOverflow(Int(bytes[position] - UInt8(ascii: "0")))
            guard !multiplicationOverflowed, !additionOverflowed else { return nil }
            number = sum
            position += 1
        }
        guard position > start, position == bytes.count || !Self.isRegular(bytes[position]) else { return nil }
        return number
    }

    /// After an object's value: where its stream data starts, if a `stream` keyword follows.
    func streamDataStart(before end: Int) -> Int? {
        var scanner = self
        guard scanner.readKeyword() == "stream", scanner.position < end else { return nil }
        // The keyword is followed by CRLF or LF (a lone CR is tolerated).
        if scanner.position < end, bytes[scanner.position] == 0x0D { scanner.position += 1 }
        if scanner.position < end, bytes[scanner.position] == 0x0A { scanner.position += 1 }
        return scanner.position
    }

    /// The value of an object after its `obj` keyword; an object with no value, which PDFKit
    /// writes for an empty stream it read (`4 0 obj endobj`), is null, as the standard reads it.
    mutating func readObjectValue() -> PDFSyntaxValue? {
        let start = position
        if let value = readValue() { return value }
        position = start
        guard readKeyword() == "endobj" else { return nil }
        position = start
        return .null
    }

    mutating func readValue(nesting: Int = 0) -> PDFSyntaxValue? {
        guard nesting < Self.maximumNesting else { return nil }
        skipWhitespaceAndComments()
        guard position < bytes.count else { return nil }
        let byte = bytes[position]
        switch byte {
        case UInt8(ascii: "/"):
            return .name(readName())
        case UInt8(ascii: "("):
            return readLiteralString().map(PDFSyntaxValue.string)
        case UInt8(ascii: "<"):
            if position + 1 < bytes.count, bytes[position + 1] == UInt8(ascii: "<") { return readDictionary(nesting: nesting) }
            return readHexadecimalString().map(PDFSyntaxValue.string)
        case UInt8(ascii: "["):
            position += 1
            var elements: [PDFSyntaxValue] = []
            while true {
                skipWhitespaceAndComments()
                guard position < bytes.count else { return nil }
                if bytes[position] == UInt8(ascii: "]") { position += 1; return .array(elements) }
                guard let element = readValue(nesting: nesting + 1) else { return nil }
                elements.append(element)
            }
        default:
            return readNumberReferenceOrKeyword()
        }
    }

    private mutating func readDictionary(nesting: Int) -> PDFSyntaxValue? {
        position += 2
        var dictionary = PDFSyntaxDictionary()
        dictionary.reserveRoom()
        while true {
            skipWhitespaceAndComments()
            guard position + 1 < bytes.count else { return nil }
            if bytes[position] == UInt8(ascii: ">"), bytes[position + 1] == UInt8(ascii: ">") {
                position += 2
                return .dictionary(dictionary)
            }
            guard bytes[position] == UInt8(ascii: "/") else { return nil }
            let keyStart = position
            let key = readName()
            let valueStart = skipWhitespaceAndComments()
            // iOS 26's PDFKit writes `<< /F >>` for an attached file it leaves out.
            let isWithoutValue = position + 1 < bytes.count && bytes[position] == UInt8(ascii: ">") && bytes[position + 1] == UInt8(ascii: ">")
            guard let value = isWithoutValue ? .null : readValue(nesting: nesting + 1) else { return nil }
            // The last of two entries of one key counts. The one before stays under a key no file has: two names that are not
            // UTF-8, such as fonts named in Chinese, may read the same here, and what each names is used.
            if let earlierValue = dictionary.entries.updateValue(value, forKey: key) {
                dictionary.keepEarlierEntry(earlierValue, of: key, as: "\(key)\u{10FFFF}\(keyStart)")
            }
            dictionary.sourceRanges[key] = valueStart..<position
            dictionary.entryRanges[key] = keyStart..<position
        }
    }

    /// A name without its slash, with `#xx` escapes decoded.
    private mutating func readName() -> String {
        position += 1
        let start = position
        while position < bytes.count, Self.isRegular(bytes[position]), bytes[position] != UInt8(ascii: "#") { position += 1 }
        // Nearly every name is written without an escape: its bytes are its text.
        guard position < bytes.count, bytes[position] == UInt8(ascii: "#") else {
            return String(decoding: UnsafeRawBufferPointer(rebasing: bytes[start..<position]), as: UTF8.self)
        }
        var nameBytes = Array(bytes[start..<position])
        while position < bytes.count, Self.isRegular(bytes[position]) {
            if bytes[position] == UInt8(ascii: "#"), position + 2 < bytes.count,
               let high = Self.hexadecimalDigit(bytes[position + 1]), let low = Self.hexadecimalDigit(bytes[position + 2]) {
                nameBytes.append(high << 4 | low)
                position += 3
            } else {
                nameBytes.append(bytes[position])
                position += 1
            }
        }
        return String(decoding: nameBytes, as: UTF8.self)
    }

    private static func hexadecimalDigit(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    /// A parenthesized string, with balanced parentheses and escapes decoded.
    private mutating func readLiteralString() -> Data? {
        position += 1
        var stringBytes = Data()
        var depth = 1
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            switch byte {
            case UInt8(ascii: "("):
                depth += 1
                stringBytes.append(byte)
            case UInt8(ascii: ")"):
                depth -= 1
                if depth == 0 { return stringBytes }
                stringBytes.append(byte)
            case UInt8(ascii: "\\"):
                guard position < bytes.count else { return nil }
                let escaped = bytes[position]
                position += 1
                switch escaped {
                case UInt8(ascii: "n"): stringBytes.append(0x0A)
                case UInt8(ascii: "r"): stringBytes.append(0x0D)
                case UInt8(ascii: "t"): stringBytes.append(0x09)
                case UInt8(ascii: "b"): stringBytes.append(0x08)
                case UInt8(ascii: "f"): stringBytes.append(0x0C)
                case 0x0D:
                    // A line break after a backslash continues the string on the next line.
                    if position < bytes.count, bytes[position] == 0x0A { position += 1 }
                case 0x0A:
                    break
                case UInt8(ascii: "0")...UInt8(ascii: "7"):
                    var octalValue = Int(escaped - UInt8(ascii: "0"))
                    for _ in 0..<2 {
                        guard position < bytes.count, bytes[position] >= UInt8(ascii: "0"), bytes[position] <= UInt8(ascii: "7") else { break }
                        octalValue = octalValue * 8 + Int(bytes[position] - UInt8(ascii: "0"))
                        position += 1
                    }
                    stringBytes.append(UInt8(truncatingIfNeeded: octalValue))
                default:
                    stringBytes.append(escaped)
                }
            default:
                stringBytes.append(byte)
            }
        }
        return nil
    }

    private mutating func readHexadecimalString() -> Data? {
        position += 1
        var stringBytes = Data()
        var pendingHighDigit: UInt8?
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            if byte == UInt8(ascii: ">") {
                if let pendingHighDigit { stringBytes.append(pendingHighDigit << 4) }
                return stringBytes
            }
            if Self.isWhitespace(byte) { continue }
            guard let digit = Self.hexadecimalDigit(byte) else { return nil }
            if let highDigit = pendingHighDigit {
                stringBytes.append(highDigit << 4 | digit)
                pendingHighDigit = nil
            } else {
                pendingHighDigit = digit
            }
        }
        return nil
    }

    /// A number, `true`, `false`, `null`, or a reference `12 0 R`. A page written by hand is mostly numbers, tens of thousands of
    /// them, so they are read from the bytes; only a token with other characters is made a text.
    private mutating func readNumberReferenceOrKeyword() -> PDFSyntaxValue? {
        let start = position
        let firstByte = bytes[start]
        let isNegative = firstByte == UInt8(ascii: "-"), hasPlus = firstByte == UInt8(ascii: "+")
        var number = 0, digitCount = 0
        var isInteger = true
        if isNegative || hasPlus { position += 1 }
        while position < bytes.count {
            let byte = bytes[position]
            if Self.isDigit(byte) {
                digitCount += 1
                if isInteger {
                    let (product, multiplicationOverflowed) = number.multipliedReportingOverflow(by: 10)
                    let digit = Int(byte - UInt8(ascii: "0"))
                    let (sum, additionOverflowed) = isNegative ? product.subtractingReportingOverflow(digit) : product.addingReportingOverflow(digit)
                    if multiplicationOverflowed || additionOverflowed { isInteger = false } else { number = sum }
                }
            } else if byte == UInt8(ascii: ".") || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "+") {
                isInteger = false
            } else if Self.isRegular(byte) {
                position = start
                return readKeywordValue()
            } else {
                break
            }
            position += 1
        }
        guard digitCount > 0 else {
            position = start
            return nil
        }
        guard isInteger else { return .otherNumber }
        guard number >= 0, !hasPlus else { return .integer(number) }
        let afterNumber = position
        if readRestOfReference() { return .reference(number) }
        position = afterNumber
        return .integer(number)
    }

    /// Whether the number just read begins a reference, which is two unsigned integers and `R`; the position is after it then.
    private mutating func readRestOfReference() -> Bool {
        let afterNumber = position
        if readUnsignedInteger() != nil {
            skipWhitespaceAndComments()
            if position < bytes.count, bytes[position] == UInt8(ascii: "R"), position + 1 == bytes.count || !Self.isRegular(bytes[position + 1]) {
                position += 1
                return true
            }
        }
        position = afterNumber
        // Tagged files of LaTeX have `12 0R`, which other readers take for a reference as well.
        skipWhitespaceAndComments()
        let keywordStart = position
        while position < bytes.count, Self.isRegular(bytes[position]) { position += 1 }
        guard position - keywordStart > 1, bytes[position - 1] == UInt8(ascii: "R") else { return false }
        return Int(String(decoding: UnsafeRawBufferPointer(rebasing: bytes[keywordStart..<(position - 1)]), as: UTF8.self)) != nil
    }

    /// `true`, `false`, `null`, or a number written with digits other than 0 to 9; anything else (such as `R` or `obj` out of
    /// place) is not a value.
    private mutating func readKeywordValue() -> PDFSyntaxValue? {
        let start = position
        guard let token = readKeyword() else { return nil }
        switch token {
        case "true": return .boolean(true)
        case "false": return .boolean(false)
        case "null": return .null
        default: break
        }
        guard token.allSatisfy({ character in character.isNumber || character == "." || character == "-" || character == "+" }),
              token.contains(where: \.isNumber) else {
            position = start
            return nil
        }
        return .otherNumber
    }
}
