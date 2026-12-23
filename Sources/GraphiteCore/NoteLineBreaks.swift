/**
 * File: NoteLineBreaks.swift
 * --------------------------
 * Layer: Core
 * Description: The line breaks of a note as it is written ("\n", "\r\n" or a lone "\r"), so text added to a Windows
 *              note goes on a line of its own and keeps the note's own line breaks.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// The line breaks of a note. To Swift "\r\n" is one `Character` that is not "\n", so `hasSuffix("\n")` and a split at
/// "\n" miss it; these read the note's scalars and characters instead.
public enum NoteLineBreaks {
    /// The note's first line break as it is written, "\n" for a note of one line.
    public static func lineBreak(in text: String) -> String {
        let scalars = text.unicodeScalars
        guard let first = scalars.firstIndex(where: { scalar in scalar == "\n" || scalar == "\r" }) else { return "\n" }
        guard scalars[first] == "\r" else { return "\n" }
        let next = scalars.index(after: first)
        return next < scalars.endIndex && scalars[next] == "\n" ? "\r\n" : "\r"
    }

    /// Whether the note's last line has ended, so what follows starts a line of its own.
    public static func endsWithLineBreak(_ text: String) -> Bool {
        guard let last = text.unicodeScalars.last else { return false }
        return last == "\n" || last == "\r"
    }

    /// `text`, whose lines end with "\n", with the line breaks of `note`.
    public static func rewriting(_ text: String, asIn note: String) -> String {
        let lineBreak = lineBreak(in: note)
        guard lineBreak != "\n" else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: lineBreak)
    }

    /// `text` of another file, which can have line breaks of either kind, with the line breaks of `note`; as it is for a
    /// note of one line, which has none to follow.
    public static func rewritingEveryLineBreak(of text: String, asIn note: String) -> String {
        guard hasLineBreak(note) else { return text }
        return rewriting(text.replacingOccurrences(of: "\r\n", with: "\n"), asIn: note)
    }

    /// The line break for `addedText` going into `note`: the note's own, or the text's where the note is one line.
    public static func lineBreak(in note: String, adding addedText: String) -> String {
        lineBreak(in: hasLineBreak(note) ? note : addedText)
    }

    private static func hasLineBreak(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in scalar == "\n" || scalar == "\r" }
    }

    public static func isLineBreak(_ character: Character) -> Bool {
        character == "\n" || character == "\r\n" || character == "\r"
    }
}
