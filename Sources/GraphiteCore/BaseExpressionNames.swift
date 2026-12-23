/**
 * File: BaseExpressionNames.swift
 * -------------------------------
 * Layer: Core
 * Description: The functions, records and file properties of Bases as Graphite spells them, whatever capitals a formula has.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

/// Obsidian looks the names of functions, of `file`, `note`, `formula` and `this`, and of a file's own properties up without
/// regard to capitals, so `file.hastag("book")` and `File.Name` work there. Written once in the parser, everything that reads an expression
/// sees one spelling. A name that is not listed keeps its capitals: it is a property's or a formula's, or a mistake.
enum BaseExpressionNames {
    private static let functions = byLowercasedName(["now", "today", "date", "duration", "number", "list", "min", "max", "link", "file", "image", "icon",
                                                     "escapeHTML", "html", "random"])
    private static let methods = byLowercasedName([
        "isTruthy", "isEmpty", "isType", "toString", "keys", "values", "matches", "contains", "containsAll", "containsAny", "startsWith", "endsWith", "lower",
        "upper", "title", "trim", "reverse", "repeat", "slice", "replace", "split", "abs", "ceil", "floor", "round", "toFixed", "join", "sort", "unique",
        "flat", "sum", "mean", "average", "median", "min", "max", "stddev", "earliest", "latest", "date", "format", "time", "relative", "asFile", "asLink",
        "hasTag", "hasProperty", "inFolder", "hasLink", "linksTo",
    ])
    private static let fileFields: Set<String> = ["name", "fullname", "basename", "path", "folder", "ext", "file", "size", "ctime", "mtime", "tags", "links",
                                                  "embeds", "backlinks", "properties"]

    private static let records: Set<String> = ["file", "note", "formula", "this"]

    /// `File` as `file`, and so `note`, `formula` and `this`: what a formula reads its names from.
    static func record(_ name: String) -> String {
        let lowercasedName = name.lowercased()
        return records.contains(lowercasedName) ? lowercasedName : name
    }

    static func function(_ name: String) -> String { functions[name.lowercased()] ?? name }

    static func method(_ name: String) -> String { methods[name.lowercased()] ?? name }

    static func fileField(_ name: String) -> String {
        let lowercasedName = name.lowercased()
        return fileFields.contains(lowercasedName) ? lowercasedName : name
    }

    private static func byLowercasedName(_ names: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: names.map { name in (name.lowercased(), name) })
    }
}
