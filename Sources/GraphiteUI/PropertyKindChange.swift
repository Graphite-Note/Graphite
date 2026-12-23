/**
 * File: PropertyKindChange.swift
 * ------------------------------
 * Layer: UI
 * Description: Giving a property a kind in every note of the vault, as the phone's name menu and the Mac's do: the
 *              vault's type, the Select or Status choices, and this note's value converted when it can be.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import GraphiteCore

/// What changing a property's kind writes outside the note: `.obsidian/types.json` and the vault's choices.
struct PropertyKindChange {
    /// The vault's Select and Status choices; nil where none are kept.
    var choices: PropertyChoiceAccess?
    /// Gives the property's name a type in every note (`.obsidian/types.json`).
    var setVaultType: (@MainActor (String, PropertyType) -> Void)?
    /// The values the vault's notes give a property, which a new Select starts with.
    var vaultValues: (@MainActor (String, String, [String]) async -> [PropertySuggestions.Suggestion])?

    /// Gives the property `kind` in every note of the vault, as Obsidian's type menu does: `.obsidian/types.json` takes
    /// its type (Obsidian's own, text for a Select or Status), the choices file its choices, and this note's value is
    /// converted when it can be.
    @MainActor func apply(_ property: NoteProperty, to kind: PropertyKind, commit: @escaping (PropertyValue) -> Void) {
        if !PropertyKind.hasBuiltInType(property.key) { setVaultType?(property.key, kind.vaultType) }
        if let choices {
            if let style = kind.choiceStyle {
                Task {
                    let used = await vaultValues?(property.key, "", []).map(\.text) ?? []
                    var current = property.value.displayText
                    // The vault writes the number `007`, which stays in the note, and not the 7 it reads as.
                    if case .number(let number) = property.value, used.contains(where: { value in Double(value) == number }) { current = "" }
                    // A set the vault has keeps its choices and colours; nil when it is already this style.
                    if let set = PropertyChoiceSet.becoming(style, existing: choices.choices(property.key),
                                                            withValues: (current.isEmpty ? [] : [current]) + used) {
                        await choices.save(property.key, set)
                    }
                }
            } else if choices.choices(property.key) != nil {
                Task { await choices.save(property.key, nil) }
            }
        }
        if let convertedValue = Self.converted(property.value, to: kind), convertedValue != property.value { commit(convertedValue) }
    }

    /// `value` as `kind` holds it. Text that becomes Tags is the tags it names: `fiction, classic` is two, as the vault
    /// reads that text in its other notes, and no app reads one tag with a comma.
    @MainActor private static func converted(_ value: PropertyValue, to kind: PropertyKind) -> PropertyValue? {
        if kind == .tags, case .text(let text) = value { return NoteProperties.value(ofScalarText: text, isPlain: false, declaredType: .tags) }
        return PropertyValueKind.converted(value, to: kind.valueKind)
    }

    /// The kinds the value can take without losing it, the current one included; Select and Status only where the
    /// vault's choices are kept.
    @MainActor func kinds(of property: NoteProperty, currentKind: PropertyKind) -> [PropertyKind] {
        PropertyKind.changeable.filter { kind in
            if kind == currentKind { return true }
            if kind.choiceStyle != nil, choices == nil { return false }
            return PropertyValueKind.converted(property.value, to: kind.valueKind) != nil
        }
    }
}
