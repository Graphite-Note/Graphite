/**
 * File: NotePropertyYAMLLines.swift
 * ---------------------------------
 * Layer: Core
 * Description: The lines of a note's properties as the YAML reader counts them, for writing one property's anew and leaving the others.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

enum NotePropertyYAMLLines {
    static func isCommentOrBlank(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedLine.isEmpty || trimmedLine.hasPrefix("#")
    }

    /// The lines of `yaml`, each with its own line break, split wherever libyaml starts a
    /// new line (LF, CR LF, CR, NEL, LS, PS) so that Yams' line marks index this array.
    static func lines(of yaml: String) -> [String] {
        let scalars = Array(yaml.unicodeScalars)
        var lines: [String] = []
        var line = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            line.append(scalar)
            index += 1
            if scalar == "\r", index < scalars.count, scalars[index] == "\n" {
                line.append(scalars[index])
                index += 1
            }
            if isLineBreak(scalar) {
                lines.append(String(line))
                line = String.UnicodeScalarView()
            }
        }
        if !line.isEmpty { lines.append(String(line)) }
        return lines
    }

    static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        ["\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"].contains(scalar)
    }

    /// A line without its line break.
    static func content(_ line: String) -> String {
        var content = line.unicodeScalars
        while let lastScalar = content.last, isLineBreak(lastScalar) { content.removeLast() }
        return String(content)
    }

    static func textWithoutLastLineBreak(_ text: String) -> String {
        var scalars = text.unicodeScalars
        if scalars.last == "\n" { scalars.removeLast() }
        if scalars.last == "\r" { scalars.removeLast() }
        return String(scalars)
    }

    /// Lines of comments and empty ones that are not to become lines of the text over several lines above them: the
    /// comments at the line's start, and none of the empty ones before the first.
    static func apartFromTextAbove(_ lines: ArraySlice<String>) -> [String] {
        lines.drop { line in line.allSatisfy(\.isWhitespace) }.map { line in
            let text = line.drop(while: \.isWhitespace)
            return text.first == "#" ? String(text) : line
        }
    }
}
