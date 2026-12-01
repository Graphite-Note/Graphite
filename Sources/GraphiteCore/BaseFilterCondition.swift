/**
 * File: BaseFilterCondition.swift
 * -------------------------------
 * Layer: Core
 * Description: One filter of a base built from pickers (a property, a condition and a value), written as the
 *              expression Obsidian reads, and read back from such an expression.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// What a property holds, which decides the conditions a filter offers for it.
public enum BaseFilterValueKind: Hashable, Sendable {
    case text, number, date, checkbox, list
    /// `file.folder`: a condition names a folder.
    case folder
    /// `file.tags`: a condition names a tag.
    case tag

    /// The kind of a property, from its declared type when it is a note property.
    public static func of(_ property: BasePropertyIdentifier, declaredType: PropertyType?) -> BaseFilterValueKind {
        switch property {
        case .note, .formula:
            switch declaredType {
            case .number?: return .number
            case .checkbox?: return .checkbox
            case .date?, .datetime?: return .date
            case .multitext?, .tags?, .aliases?: return .list
            case .text?, nil: return .text
            }
        case .file(let name):
            switch name {
            case "folder": return .folder
            case "tags": return .tag
            case "size": return .number
            case "ctime", "mtime": return .date
            case "links", "embeds", "backlinks": return .list
            default: return .text
            }
        }
    }
}

/// How a condition compares its property, in the words the filter's pickers show.
public enum BaseFilterOperator: String, CaseIterable, Hashable, Sendable {
    case isEqual, isNotEqual, contains, doesNotContain, startsWith, endsWith
    case isEmpty, isNotEmpty
    case isGreater, isLess, isGreaterOrEqual, isLessOrEqual
    case isChecked, isNotChecked
    case isInFolder, isNotInFolder
    case hasTag, doesNotHaveTag
    case hasProperty, doesNotHaveProperty

    /// The conditions offered for a kind of property, most used first.
    public static func operators(for kind: BaseFilterValueKind, isNoteProperty: Bool) -> [BaseFilterOperator] {
        switch kind {
        case .text:
            let shared: [BaseFilterOperator] = [.isEqual, .isNotEqual, .contains, .doesNotContain, .startsWith, .endsWith, .isEmpty, .isNotEmpty]
            return isNoteProperty ? shared + [.hasProperty, .doesNotHaveProperty] : shared
        case .number: return [.isEqual, .isNotEqual, .isGreater, .isLess, .isGreaterOrEqual, .isLessOrEqual, .isEmpty, .isNotEmpty]
        case .date: return [.isEqual, .isLess, .isGreater, .isLessOrEqual, .isGreaterOrEqual, .isEmpty, .isNotEmpty]
        case .checkbox: return [.isChecked, .isNotChecked]
        case .list:
            let shared: [BaseFilterOperator] = [.contains, .doesNotContain, .isEmpty, .isNotEmpty]
            return isNoteProperty ? shared + [.hasProperty, .doesNotHaveProperty] : shared
        case .folder: return [.isInFolder, .isNotInFolder]
        case .tag: return [.hasTag, .doesNotHaveTag]
        }
    }

    /// The words between the property and the value: "status is done", "due is before 1 Dec".
    public func title(for kind: BaseFilterValueKind) -> String {
        switch self {
        case .isEqual: kind == .number ? "is equal to" : "is"
        case .isNotEqual: kind == .number ? "is not equal to" : "is not"
        case .contains: "contains"
        case .doesNotContain: "does not contain"
        case .startsWith: "starts with"
        case .endsWith: "ends with"
        case .isEmpty: "is empty"
        case .isNotEmpty: "is not empty"
        case .isGreater: kind == .date ? "is after" : "is more than"
        case .isLess: kind == .date ? "is before" : "is less than"
        case .isGreaterOrEqual: kind == .date ? "is on or after" : "is at least"
        case .isLessOrEqual: kind == .date ? "is on or before" : "is at most"
        case .isChecked: "is checked"
        case .isNotChecked: "is not checked"
        case .isInFolder: "is in"
        case .isNotInFolder: "is not in"
        case .hasTag: "has"
        case .doesNotHaveTag: "does not have"
        case .hasProperty: "is present"
        case .doesNotHaveProperty: "is missing"
        }
    }

    /// Whether the condition compares with a value the person gives.
    public var needsValue: Bool {
        switch self {
        case .isEmpty, .isNotEmpty, .isChecked, .isNotChecked, .hasProperty, .doesNotHaveProperty: false
        case .isEqual, .isNotEqual, .contains, .doesNotContain, .startsWith, .endsWith, .isGreater, .isLess, .isGreaterOrEqual, .isLessOrEqual,
             .isInFolder, .isNotInFolder, .hasTag, .doesNotHaveTag: true
        }
    }

    /// The condition that is true exactly when this one is false, as `!` writes it; nil when the expression has none.
    var negated: BaseFilterOperator? {
        switch self {
        case .contains: .doesNotContain
        case .isEmpty: .isNotEmpty
        case .isInFolder: .isNotInFolder
        case .hasTag: .doesNotHaveTag
        case .hasProperty: .doesNotHaveProperty
        case .isEqual, .isNotEqual, .doesNotContain, .startsWith, .endsWith, .isNotEmpty, .isGreater, .isLess, .isGreaterOrEqual, .isLessOrEqual,
             .isChecked, .isNotChecked, .isNotInFolder, .doesNotHaveTag, .doesNotHaveProperty: nil
        }
    }
}

/// The value a condition compares with.
public enum BaseFilterValue: Hashable, Sendable {
    case none
    case text(String)
    case number(Double)
    /// A day as `yyyy-MM-dd`, written `date("2026-12-01")`.
    case date(String)

    /// The value as a field shows it.
    public var fieldText: String {
        switch self {
        case .none: ""
        case .text(let text), .date(let text): text
        case .number(let number): BaseValue.formatted(number)
        }
    }
}

/// One filter built from pickers: `status is "done"`, `due is before 1 Dec 2026`, `file in folder Books`.
public struct BaseFilterCondition: Hashable, Sendable {
    public var property: BasePropertyIdentifier
    public var filterOperator: BaseFilterOperator
    public var value: BaseFilterValue

    public init(property: BasePropertyIdentifier, filterOperator: BaseFilterOperator, value: BaseFilterValue = .none) {
        self.property = property
        self.filterOperator = filterOperator
        self.value = value
    }

    /// The expression Obsidian reads for the condition.
    public var expressionText: String {
        let subject = Self.reference(to: property)
        let literal = Self.literal(value)
        switch filterOperator {
        case .isEqual: return subject + " == " + literal
        case .isNotEqual: return subject + " != " + literal
        case .contains: return subject + ".contains(" + literal + ")"
        case .doesNotContain: return "!" + subject + ".contains(" + literal + ")"
        case .startsWith: return subject + ".startsWith(" + literal + ")"
        case .endsWith: return subject + ".endsWith(" + literal + ")"
        case .isEmpty: return subject + ".isEmpty()"
        case .isNotEmpty: return "!" + subject + ".isEmpty()"
        case .isGreater: return subject + " > " + literal
        case .isLess: return subject + " < " + literal
        case .isGreaterOrEqual: return subject + " >= " + literal
        case .isLessOrEqual: return subject + " <= " + literal
        case .isChecked: return subject + " == true"
        case .isNotChecked: return subject + " != true"
        case .isInFolder: return "file.inFolder(" + literal + ")"
        case .isNotInFolder: return "!file.inFolder(" + literal + ")"
        case .hasTag: return "file.hasTag(" + literal + ")"
        case .doesNotHaveTag: return "!file.hasTag(" + literal + ")"
        case .hasProperty: return "file.hasProperty(" + Self.quoted(property.name) + ")"
        case .doesNotHaveProperty: return "!file.hasProperty(" + Self.quoted(property.name) + ")"
        }
    }

    // MARK: Writing

    /// Names Obsidian's formulas give a meaning of their own, so a note property with such a name is written `note["…"]`.
    private static let reservedNames: Set<String> = ["file", "note", "formula", "this", "true", "false", "null", "undefined"]

    /// How an expression names a property: `status`, `note["due date"]`, `file.name`, `formula.total`.
    public static func reference(to property: BasePropertyIdentifier) -> String {
        switch property {
        case .note(let name):
            isPlainIdentifier(name) && !reservedNames.contains(name) ? name : "note[" + quoted(name) + "]"
        case .file(let name):
            "file." + name
        case .formula(let name):
            isPlainIdentifier(name) ? "formula." + name : "formula[" + quoted(name) + "]"
        }
    }

    private static func isPlainIdentifier(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first.isASCII, CharacterSet.letters.contains(first) || first == "_" else { return false }
        return name.unicodeScalars.allSatisfy { scalar in scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "_") }
    }

    static func literal(_ value: BaseFilterValue) -> String {
        switch value {
        case .none: "\"\""
        case .text(let text): quoted(text)
        case .number(let number): BaseValue.formatted(number)
        case .date(let day): "date(" + quoted(day) + ")"
        }
    }

    /// Text as a double-quoted string the expression reader takes back unchanged.
    static func quoted(_ text: String) -> String {
        var written = "\""
        for character in text {
            switch character {
            case "\\": written += "\\\\"
            case "\"": written += "\\\""
            case "\n": written += "\\n"
            case "\t": written += "\\t"
            case "\r": written += "\\r"
            default: written.append(character)
            }
        }
        return written + "\""
    }
}
