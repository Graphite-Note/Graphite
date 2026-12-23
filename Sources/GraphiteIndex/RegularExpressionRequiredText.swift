/**
 * File: RegularExpressionRequiredText.swift
 * -----------------------------------------
 * Layer: Index
 * Description: Text that every match of a regular expression holds, looked for before the pattern itself is tried.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

/// The longest run of ASCII characters that every match of a pattern holds as written, such as `Lecture 9` in
/// `Lecture 9\d+`. Finding out that a note lacks it takes a pass over its bytes, a small part of the time ICU takes
/// to try the pattern at every character.
struct RegularExpressionRequiredText: Equatable, Sendable {
    let bytes: [UInt8]
    let isCaseSensitive: Bool
    /// The place in `bytes` of the character that is rarest in ordinary text, which is looked for first.
    private let rarestIndex: Int

    /// Nil for a pattern without such a run, or with syntax this does not follow.
    init?(pattern: String, isCaseSensitive: Bool) {
        var reader = PatternReader(pattern)
        guard let run = reader.longestRequiredRun(), !run.isEmpty else { return nil }
        bytes = run
        self.isCaseSensitive = isCaseSensitive
        rarestIndex = run.indices.min { first, second in Self.commonness(of: run[first]) < Self.commonness(of: run[second]) } ?? 0
    }

    /// False only when no match of the pattern can be in `text`.
    func mayBeHeld(by text: String) -> Bool {
        var text = text
        return text.withUTF8 { characters in
            isHeld(by: characters) || (!isCaseSensitive && Self.holdsCharacterThatFoldsToASCII(characters))
        }
    }

    private func isHeld(by text: UnsafeBufferPointer<UInt8>) -> Bool {
        guard text.count >= bytes.count, let start = text.baseAddress else { return false }
        let rarest = bytes[rarestIndex]
        if isFound(rarest, in: start, count: text.count) { return true }
        guard !isCaseSensitive, Self.isLetter(rarest) else { return false }
        return isFound(rarest ^ Self.caseBit, in: start, count: text.count)
    }

    /// Whether the run stands around one of the places where `character` is.
    private func isFound(_ character: UInt8, in start: UnsafePointer<UInt8>, count: Int) -> Bool {
        // The last place that leaves room for what follows the character in the run.
        let end = count - (bytes.count - 1 - rarestIndex)
        var place = rarestIndex
        while place < end, let found = memchr(start + place, Int32(character), end - place) {
            let foundPlace = start.distance(to: found.assumingMemoryBound(to: UInt8.self))
            if matches(start + (foundPlace - rarestIndex)) { return true }
            place = foundPlace + 1
        }
        return false
    }

    private func matches(_ candidate: UnsafePointer<UInt8>) -> Bool {
        for (index, byte) in bytes.enumerated() where candidate[index] != byte {
            guard !isCaseSensitive, Self.isLetter(byte), candidate[index] ^ Self.caseBit == byte else { return false }
        }
        return true
    }

    // MARK: Characters

    private static let caseBit: UInt8 = 0x20

    private static func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | caseBit)
    }

    private static let commonCharacters = Array("zqjxkvbywgpfmucdlhrsnioate ".utf8)

    /// How common a character is in ordinary text, 0 for digits and punctuation.
    private static func commonness(of byte: UInt8) -> Int {
        (commonCharacters.firstIndex(of: isLetter(byte) ? byte | caseBit : byte) ?? -1) + 1
    }

    /// Whether the text holds a character outside ASCII that a pattern without case takes for ASCII letters, as `ß` for `ss`,
    /// the Kelvin sign for `k` or `ﬁ` for `fi`. ICU then has to try the pattern.
    static func holdsCharacterThatFoldsToASCII(_ text: UnsafeBufferPointer<UInt8>) -> Bool {
        // Most notes end here: joining all bytes is far quicker than looking at each.
        guard text.reduce(0, |) >= 0x80 else { return false }
        for index in text.indices where text[index] >= 0xC3 {
            let second = index + 1 < text.count ? text[index + 1] : 0
            let third = index + 2 < text.count ? text[index + 2] : 0
            switch (text[index], second, third) {
            case (0xC3, 0x9F, _), // ß
                 (0xC4, 0xB0...0xB1, _), // İ ı
                 (0xC5, 0x89, _), (0xC5, 0xBF, _), // ŉ ſ
                 (0xC7, 0xB0, _), // ǰ
                 (0xE1, 0xBA, 0x96...0x9A), (0xE1, 0xBA, 0x9E), // ẖ ẗ ẘ ẙ ẚ ẞ
                 (0xE2, 0x84, 0xAA), // the Kelvin sign
                 (0xEF, 0xAC, 0x80...0x86): // ﬀ to ﬆ
                return true
            default: continue
            }
        }
        return false
    }
}

/// Reads an ICU pattern for the characters every match holds. Groups and sets are passed over, and a pattern with syntax
/// that is not known here gives nothing, so that a match is never missed.
private struct PatternReader {
    private let characters: [UInt8]
    private var index = 0
    private var run: [UInt8] = []
    private var longestRun: [UInt8] = []

    /// Escapes of one letter that take no more of the pattern: kinds of characters, places and line breaks.
    private static let lettersOfPlainEscapes = Set("dDwWsSbBAZzGnrtRhHvVX".utf8)

    init(_ pattern: String) {
        // A character outside ASCII is several bytes above it here, each of which ends a run.
        characters = Array(pattern.utf8)
    }

    mutating func longestRequiredRun() -> [UInt8]? {
        while index < characters.count {
            let character = characters[index]
            index += 1
            switch character {
            case UInt8(ascii: "|"): return nil
            case UInt8(ascii: "("): guard passGroup() else { return nil }
            case UInt8(ascii: "["): guard passSet() else { return nil }
            case UInt8(ascii: "\\"): guard readEscape() else { return nil }
            case UInt8(ascii: "*"), UInt8(ascii: "?"): endRun(withoutLast: true)
            case UInt8(ascii: "+"): endRun()
            case UInt8(ascii: "{"):
                endRun(withoutLast: true)
                guard passOver(UInt8(ascii: "}")) else { return nil }
            case UInt8(ascii: ")"), UInt8(ascii: "]"), UInt8(ascii: "}"): return nil
            case UInt8(ascii: "."), UInt8(ascii: "^"), UInt8(ascii: "$"): endRun()
            case 0x20..<0x7F: run.append(character)
            default: endRun()
            }
        }
        endRun()
        return longestRun
    }

    /// Ends the run, without its last character when a repetition after it allows none of it.
    private mutating func endRun(withoutLast: Bool = false) {
        if withoutLast, !run.isEmpty { run.removeLast() }
        if run.count > longestRun.count { longestRun = run }
        run = []
    }

    /// Reads what follows a backslash outside a set.
    private mutating func readEscape() -> Bool {
        guard index < characters.count else { return false }
        let character = characters[index]
        index += 1
        if Self.lettersOfPlainEscapes.contains(character) { endRun(); return true }
        // `\p{…}`, `\x41`, `\k<name>`, `\1`, `\Q` and the rest take more of the pattern, or change how it is read.
        guard (0x20..<0x7F).contains(character), !Self.isLetterOrDigit(character) else { return false }
        run.append(character)
        return true
    }

    /// Passes over a group to its closing parenthesis. What it holds may repeat, or be one of several choices.
    private mutating func passGroup() -> Bool {
        endRun()
        var depth = 1
        guard isKnownGroup() else { return false }
        while index < characters.count {
            let character = characters[index]
            index += 1
            switch character {
            case UInt8(ascii: "\\"): guard passEscape() else { return false }
            case UInt8(ascii: "["): guard passSet() else { return false }
            case UInt8(ascii: "("):
                guard isKnownGroup() else { return false }
                depth += 1
            case UInt8(ascii: ")"):
                depth -= 1
                if depth == 0 { return true }
            default: continue
            }
        }
        return false
    }

    /// Whether the group that starts here is a plain one or `(?:`, `(?=`, `(?!`, `(?>` or `(?<`: `(?i)`, `(?x)` and `(?#` change
    /// how the pattern is read.
    private func isKnownGroup() -> Bool {
        guard index < characters.count, characters[index] == UInt8(ascii: "?") else { return true }
        guard index + 1 < characters.count else { return false }
        return ":=!><".utf8.contains(characters[index + 1])
    }

    /// Passes over a set to its closing bracket, with the sets inside it.
    private mutating func passSet() -> Bool {
        endRun()
        var depth = 1
        var isAtStart = true
        while index < characters.count {
            let character = characters[index]
            index += 1
            switch character {
            case UInt8(ascii: "\\"): guard passEscape() else { return false }
            case UInt8(ascii: "["):
                depth += 1
                isAtStart = true
                continue
            case UInt8(ascii: "]"):
                // Right after the bracket that opens the set it may stand for itself.
                guard !isAtStart else { return false }
                depth -= 1
                if depth == 0 { return true }
            case UInt8(ascii: "^") where isAtStart: continue
            default: break
            }
            isAtStart = false
        }
        return false
    }

    /// Passes over the character after a backslash; `\Q` makes all that follows plain text.
    private mutating func passEscape() -> Bool {
        guard index < characters.count, characters[index] != UInt8(ascii: "Q") else { return false }
        index += 1
        return true
    }

    private mutating func passOver(_ end: UInt8) -> Bool {
        guard let place = characters[index...].firstIndex(of: end) else { return false }
        index = place + 1
        return true
    }

    private static func isLetterOrDigit(_ character: UInt8) -> Bool {
        switch character {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
        default: false
        }
    }
}
