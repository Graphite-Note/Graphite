/**
 * File: BaseMarkerIconTarget.swift
 * --------------------------------
 * Layer: Core
 * Description: Which property a base's map draws a marker's icon from, where an icon chosen on the map is written for
 *              a note, and as what text: Iconize's name in `icon`, the Maps plugin's Lucide name in any other property.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation

/// Where the icon chosen for a note on a base's map goes (Docs/Map-view-todo.md section 2, decision 3).
public enum BaseMarkerIconTarget: Equatable, Sendable {
    /// The note property written for the note: the view's `markerIcon`, or the note's own `icon` when it names none.
    case noteProperty(key: String)
    /// The view draws icons from a formula or a file property, which no note's property changes.
    case derived(BasePropertyIdentifier)

    public init(markerIconProperty: BasePropertyIdentifier?) {
        switch markerIconProperty {
        case .note(let key)?: self = .noteProperty(key: key)
        case let derivedProperty?: self = .derived(derivedProperty)
        case nil: self = .noteProperty(key: NoteIcon.propertyKey)
        }
    }

    /// The property a map view draws its markers' icons from: its `markerIcon`, else each note's own `icon`, so an icon
    /// chosen for a note anywhere in Graphite shows on a map that names no icon property of its own.
    public static func drawnProperty(of options: BaseMapOptions) -> BasePropertyIdentifier {
        options.markerIconProperty ?? .note(NoteIcon.propertyKey)
    }

    /// The text written into `key` for `icon`: in `icon`, what More › Icon… writes (Iconize's `LiMapPin`, which the
    /// rest of Graphite reads); in another property, Lucide's own name (`map-pin`), which the Maps plugin draws in
    /// Obsidian. An emoji, an SF Symbol without a Lucide twin and a picture are written as they are in both.
    public static func propertyText(for icon: NoteIcon, key: String) -> String {
        guard key.caseInsensitiveCompare(NoteIcon.propertyKey) != .orderedSame,
              case .symbol(let systemName) = icon,
              let lucideIdentifier = NoteIconSymbols.lucideIdentifier(forSystemName: systemName) else { return icon.propertyText }
        return lucideIdentifier
    }
}
