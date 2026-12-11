/**
 * File: PropertyKind.swift
 * ------------------------
 * Layer: UI
 * Description: The kinds a property can be given on the phone, with their icons: Obsidian's types (text, list, tags,
 *              number, checkbox, date, date and time), a link, and Graphite's Select and Status, whose values stay text.
 *              One kind is one meaning for every note of the vault, as Obsidian's types are.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a property holds, as offered when it is added and in its menu.
enum PropertyKind: CaseIterable, Hashable, Identifiable {
    case text, list, tags, number, checkbox, date, dateTime, link, select, status

    var id: Self { self }

    var title: String {
        switch self {
        case .text: "Text"
        case .list: "List"
        case .tags: "Tags"
        case .number: "Number"
        case .checkbox: "Checkbox"
        case .date: "Date"
        case .dateTime: "Date & Time"
        case .link: "Link"
        case .select: "Select"
        case .status: "Status"
        }
    }

    var systemImage: String {
        switch self {
        case .text: "text.alignleft"
        case .list: "list.bullet"
        case .tags: "tag"
        case .number: "number"
        case .checkbox: "checkmark.square"
        case .date: "calendar"
        case .dateTime: "clock"
        case .link: "link"
        case .select: "chevron.down.circle"
        case .status: "circle.lefthalf.filled"
        }
    }

    /// The type written in `.obsidian/types.json`: Obsidian has no Select or Status, so their values are text there.
    var vaultType: PropertyType {
        switch self {
        case .text, .link, .select, .status: .text
        case .list: .multitext
        case .tags: .tags
        case .number: .number
        case .checkbox: .checkbox
        case .date: .date
        case .dateTime: .datetime
        }
    }

    /// The value's shape in the note.
    var valueKind: PropertyValueKind {
        switch self {
        case .text, .link, .select, .status: .text
        case .list, .tags: .list
        case .number: .number
        case .checkbox: .checkbox
        case .date: .date
        case .dateTime: .dateTime
        }
    }

    /// Graphite's choices for a Select or a Status; nil for Obsidian's own types.
    var choiceStyle: PropertyChoiceStyle? {
        switch self {
        case .select: .select
        case .status: .status
        case .text, .list, .tags, .number, .checkbox, .date, .dateTime, .link: nil
        }
    }

    /// The kinds a property's menu changes it to: a link is text written as a link, which typing it makes.
    static let changeable: [PropertyKind] = allCases.filter { kind in kind != .link }

    /// The kind a property is now, from its value, the vault's type and its choices.
    @MainActor init?(value: PropertyValue, declaredType: PropertyType?, choiceStyle: PropertyChoiceStyle?) {
        switch value {
        case .unsupported: return nil
        case .list: self = declaredType == .tags ? .tags : .list
        case .number: self = .number
        case .checkbox: self = .checkbox
        case .date: self = .date
        case .dateTime: self = .dateTime
        case .empty, .text:
            switch choiceStyle {
            case .select: self = .select
            case .status: self = .status
            case .unknown, nil:
                if case .text(let text) = value, PropertyItems.linkTarget(in: text) != nil { self = .link; return }
                switch declaredType {
                case .date: self = .date
                case .datetime: self = .dateTime
                case .number: self = .number
                case .checkbox: self = .checkbox
                case .tags: self = .tags
                case .multitext, .aliases: self = .list
                case .text, nil: self = .text
                }
            }
        }
    }

    /// Whether the name's type is Obsidian's own by name (`tags`, `aliases`, `cssclasses`), which `types.json` does not
    /// change.
    static func hasBuiltInType(_ name: String) -> Bool {
        NoteProperties.defaultType(forKey: name.lowercased()) != nil
    }
}

extension PropertyChoiceColor {
    /// The colour a choice's chip is drawn in.
    var shownColor: Color {
        switch self {
        case .gray, .unknown: .gray
        case .brown: .brown
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .custom(let hex): Color(graphiteHex: hex) ?? .gray
        }
    }

    var title: String {
        switch self {
        case .unknown(let name): name.capitalized
        case .custom(let hex): "Color \(hex)"
        case .gray, .brown, .orange, .yellow, .green, .blue, .purple, .pink, .red: name.capitalized
        }
    }
}
