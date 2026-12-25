/**
 * File: NoteTextEncoding.swift
 * ----------------------------
 * Layer: UI
 * Description: A note's text as stored in UTF-8, and a queued insertion for its editor.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

/// A note's text as stored in UTF-8. A leading byte-order mark is kept apart from the
/// text, as Foundation's decoder would drop it, so that it can be written back unchanged.
enum NoteTextEncoding {
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// The text, or nil when the bytes are not valid UTF-8, or are UTF-16 (`TextEncodingProblem`), which can be both: what is
    /// typed there would be UTF-8 between letters of two bytes each.
    static func decode(_ data: Data) -> (text: String, hasByteOrderMark: Bool)? {
        guard !TextEncodingProblem.isUTF16(data) else { return nil }
        let hasByteOrderMark = data.starts(with: byteOrderMark)
        guard let text = String(validating: data.dropFirst(hasByteOrderMark ? byteOrderMark.count : 0), as: UTF8.self) else { return nil }
        return (text, hasByteOrderMark)
    }

    /// A file `decode` gives no text of, told after what it is, such as “This note”.
    static func unreadableText(of file: String, _ data: Data) -> GraphiteError { .invalidFile("\(file) \(TextEncodingProblem.description(of: data)).") }

    static func encode(_ text: String, hasByteOrderMark: Bool) -> Data {
        hasByteOrderMark ? Data(byteOrderMark) + Data(text.utf8) : Data(text.utf8)
    }
}

struct EditorInsertion: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let range: NSRange
    /// Where the selection goes afterwards; after the inserted text when nil.
    var selectionAfter: NSRange?
    /// What Edit › Undo says after "Undo" while the note is read; nil for the note's name.
    var actionName: String?
}
