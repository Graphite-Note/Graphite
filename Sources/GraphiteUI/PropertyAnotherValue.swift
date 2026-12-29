/**
 * File: PropertyAnotherValue.swift
 * --------------------------------
 * Layer: UI
 * Description: A second value for a property that holds one, which makes it a list: which properties take one, what the
 *              command is called, how the new item's field starts, and the + that adds a value.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// Adding a value beside a property's only one, from the + of the phone's open row, the property's menu on every device
/// and a link's own menu. The note changes once something is added: the value and the new one are a list then.
@MainActor
enum PropertyAnotherValue {
    /// The command as a menu lists it.
    struct Action {
        let title: String
        let begin: () -> Void
    }

    static let linkTitle = "Add Another Link"
    static let pictureTitle = "Add Another Picture"
    static let placeTitle = "Add Another Place"

    /// Whether a property can hold a value beside `value`: text of one line, a link or a number. Not where the vault gives
    /// the name a type of one value (a number, a date, a checkbox), nor the note's icon and cover, which are one each.
    static func canBeAdded(to value: PropertyValue, ofPropertyNamed name: String, declaredType: PropertyType?) -> Bool {
        guard declaredType == nil || declaredType == .text, ![NoteIcon.propertyKey, NoteBanner.propertyKey].contains(name.lowercased()) else { return false }
        return switch value {
        case .text(let text): !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !PropertyFieldLines.holdsSeveral(text)
        case .number: true
        case .empty, .list, .checkbox, .date, .dateTime, .unsupported: false
        }
    }

    static func title(for items: [String]) -> String { areLinks(items) ? linkTitle : "Add Another Value" }

    /// What the field of the next item starts with: `[[` beside links, which lists the notes to link to.
    static func startingText(for items: [String]) -> String { areLinks(items) ? PropertyLinkTyping.startingText : "" }

    private static func areLinks(_ items: [String]) -> Bool {
        !items.isEmpty && items.allSatisfy { item in PropertyItems.linkTarget(in: item) != nil }
    }

    /// Whether `name` is one of the properties that place a note, whatever its capitals.
    static func isPlace(_ name: String, among placePropertyNames: [String]) -> Bool {
        placePropertyNames.contains { placeName in placeName.caseInsensitiveCompare(name) == .orderedSame }
    }
}

/// The + after a property's values.
struct PropertyAddValueButton: View {
    let title: String
    let add: () -> Void

    var body: some View {
        Button(action: add) {
            Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                .frame(width: Self.width, height: Self.height).contentShape(Rectangle().inset(by: Self.touchInset))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    // A finger's 44 points on the iPhone and the iPad, the 30 points of a chip's row growing by the touch area.
    #if os(macOS)
    private static let width: CGFloat = 24
    private static let height: CGFloat = 22
    private static let touchInset: CGFloat = 0
    #else
    private static let width: CGFloat = 44
    private static let height: CGFloat = 30
    private static let touchInset: CGFloat = -7
    #endif
}
