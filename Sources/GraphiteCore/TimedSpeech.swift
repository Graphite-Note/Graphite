/**
 * File: TimedSpeech.swift
 * -----------------------
 * Layer: Core
 * Description: Recognized speech with its times, and the paragraphs a transcript makes of it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// A piece of recognized speech, a word or a few, with when it was said.
public struct TimedSpeechPart: Equatable, Sendable {
    /// As recognized, with the space before it where the language writes one.
    public var text: String
    /// Seconds from the start of the recording.
    public let startSeconds: Double
    public var endSeconds: Double

    public init(text: String, startSeconds: Double, endSeconds: Double) {
        self.text = text
        self.startSeconds = startSeconds
        self.endSeconds = max(startSeconds, endSeconds)
    }
}

/// What the recognizer returned at once: its parts follow each other and carry their own spaces.
public struct TimedSpeechPhrase: Equatable, Sendable {
    public let parts: [TimedSpeechPart]

    public init(parts: [TimedSpeechPart]) { self.parts = parts }
}

/// A paragraph of a transcript and when it starts.
public struct TranscriptParagraph: Equatable, Sendable {
    public let startSeconds: Double
    public let text: String

    public init(startSeconds: Double, text: String) {
        self.startSeconds = startSeconds
        self.text = text
    }
}

/// Where a transcript starts a new paragraph. A paragraph's start is a link into the recording, so paragraphs are short
/// enough to find a passage by and long enough to read.
public struct TranscriptParagraphRules: Equatable, Sendable {
    /// A pause this long always ends a paragraph.
    public var longPauseSeconds = 8.0
    /// A shorter pause ends a paragraph that lasts at least `shortestSeconds`.
    public var pauseSeconds = 2.0
    public var shortestSeconds = 15.0
    /// From here on the end of a sentence ends the paragraph.
    public var sentenceEndSeconds = 45.0
    /// A paragraph without a pause or a sentence's end is cut between two words after this long, or this many characters.
    public var longestSeconds = 90.0
    public var maximumCharacterCount = 1_200

    public init() {}

    /// The paragraphs of the phrases, in the order they were said. Parts without a word are skipped.
    public func paragraphs(of phrases: [TimedSpeechPhrase]) -> [TranscriptParagraph] {
        var paragraphs: [TranscriptParagraph] = []
        var current: OpenParagraph?
        for phrase in phrases {
            var isFirstOfPhrase = true
            for part in phrase.parts where !part.text.isEmpty {
                defer { isFirstOfPhrase = false }
                if var paragraph = current {
                    if part.hasWords, paragraph.canEnd(before: part, isFirstOfPhrase: isFirstOfPhrase), ends(paragraph, before: part) {
                        paragraphs.append(paragraph.finished)
                        current = OpenParagraph(part)
                    } else {
                        paragraph.append(part, isFirstOfPhrase: isFirstOfPhrase)
                        current = paragraph
                    }
                } else if part.hasWords {
                    current = OpenParagraph(part)
                }
            }
        }
        if let current { paragraphs.append(current.finished) }
        return paragraphs
    }

    private func ends(_ paragraph: OpenParagraph, before part: TimedSpeechPart) -> Bool {
        let pause = part.startSeconds - paragraph.endSeconds
        let length = paragraph.endSeconds - paragraph.startSeconds
        return pause >= longPauseSeconds
            || (pause >= pauseSeconds && length >= shortestSeconds)
            || (length >= sentenceEndSeconds && paragraph.endsSentence)
            || length >= longestSeconds
            || paragraph.text.count >= maximumCharacterCount
    }
}

/// A paragraph being written.
private struct OpenParagraph {
    let startSeconds: Double
    private(set) var endSeconds: Double
    private(set) var text: String

    init(_ part: TimedSpeechPart) {
        startSeconds = part.startSeconds
        endSeconds = part.endSeconds
        text = part.text
    }

    mutating func append(_ part: TimedSpeechPart, isFirstOfPhrase: Bool) {
        if isFirstOfPhrase, needsSpace(before: part.text) { text += " " }
        text += part.text
        endSeconds = max(endSeconds, part.endSeconds)
    }

    /// Whether `part` starts a word, so a paragraph never ends inside one.
    func canEnd(before part: TimedSpeechPart, isFirstOfPhrase: Bool) -> Bool {
        guard let first = part.text.first, !first.isWhitespace else { return true }
        if first.isPunctuation { return false }
        return isFirstOfPhrase || text.last?.isWhitespace == true || text.last?.isWrittenWithoutSpaces == true
    }

    var endsSentence: Bool {
        let marks: Set<Character> = [".", "!", "?", "…", "。", "！", "？", "؟", "।", "۔"]
        let closings: Set<Character> = ["\"", "'", "”", "’", "»", ")", "」", "』"]
        let lastMark = text.last { character in !character.isWhitespace && !closings.contains(character) }
        return lastMark.map(marks.contains) ?? false
    }

    var finished: TranscriptParagraph {
        TranscriptParagraph(startSeconds: startSeconds, text: text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }

    /// Phrases come without a space between them; the languages that write none, and punctuation, get none.
    private func needsSpace(before next: String) -> Bool {
        guard let last = text.last, let first = next.first, !last.isWhitespace, !first.isWhitespace else { return false }
        let closingMarks: Set<Character> = [".", ",", ";", ":", "!", "?", "…", ")", "؟", "،", "।"]
        if closingMarks.contains(first) { return false }
        return !(last.isWrittenWithoutSpaces || first.isWrittenWithoutSpaces)
    }
}

extension TimedSpeechPart {
    /// Whether there is a letter, a digit or a sign to read, not spaces and punctuation alone.
    fileprivate var hasWords: Bool { text.contains { character in !character.isWhitespace && !character.isPunctuation } }
}

extension Character {
    /// Chinese, Japanese, Thai, Lao and Khmer characters and full-width punctuation, which have no space between words.
    fileprivate var isWrittenWithoutSpaces: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x0E00...0x0EFF, 0x1780...0x17FF, 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x3FFFF:
            return true
        default: // Unicode's other scalars.
            return false
        }
    }
}
