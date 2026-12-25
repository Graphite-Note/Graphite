/**
 * File: TextEncodingProblem.swift
 * -------------------------------
 * Layer: Core
 * Description: Why a file that should be text is not read: it is text in UTF-16, or no text at all.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation

/// Graphite reads and writes UTF-8 alone, as Obsidian does, and converts no file. A note that Windows' Notepad saved as
/// “Unicode” is UTF-16: “not UTF-8 text” sounded as if it were damaged.
public enum TextEncodingProblem {
    /// What the bytes of a file that was not read are, after the file's name or “it”.
    public static func description(of data: Data) -> String {
        isUTF16(data) ? "is text in UTF-16, and Graphite reads only UTF-8" : "is not UTF-8 text"
    }

    /// Whether `data` is text in UTF-16: it starts with that encoding's byte order mark, or every other byte at its start is
    /// zero, as in Latin letters written without one. Such bytes are valid UTF-8 too, of letters with a zero after each.
    public static func isUTF16(_ data: Data) -> Bool {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return true }
        let start = Array(data.prefix(512))
        guard start.count >= 8, start.count.isMultiple(of: 2), start.contains(0) else { return false }
        let zerosAtEvenPlaces = stride(from: 0, to: start.count, by: 2).count { place in start[place] == 0 }
        let zerosAtOddPlaces = stride(from: 1, to: start.count, by: 2).count { place in start[place] == 0 }
        let mostOfThem = start.count * 3 / 8
        return (zerosAtEvenPlaces == 0 && zerosAtOddPlaces >= mostOfThem) || (zerosAtOddPlaces == 0 && zerosAtEvenPlaces >= mostOfThem)
    }
}
