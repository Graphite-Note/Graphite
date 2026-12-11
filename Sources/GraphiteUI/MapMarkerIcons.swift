/**
 * File: MapMarkerIcons.swift
 * --------------------------
 * Layer: UI
 * Description: What a map marker draws for a note's icon or a base's `markerIcon` text: a symbol, filled where the
 *              system has a filled form, or an emoji, read from a Maps plugin Lucide name, Iconize's name, an SF Symbol
 *              name or an emoji.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// Lucide icon names, as Obsidian and the Maps plugin write them (`map-pin`, `lucide-map-pin`), to SF Symbols: the
/// note icon's pairings first (`NoteIconSymbols`), then the names Graphite's map read before them, some drawn by a
/// near symbol (`pizza` as a fork and knife).
enum BaseIconMapping {
    private static let olderSymbolsByLucideName: [String: String] = [
        "map-pin": "mappin", "pin": "pin.fill", "map": "map.fill", "landmark": "building.columns.fill", "building": "building.fill",
        "building-2": "building.2.fill", "castle": "building.columns", "church": "building.columns", "home": "house.fill",
        "house": "house.fill", "hotel": "bed.double.fill", "bed": "bed.double.fill", "star": "star.fill", "heart": "heart.fill",
        "coffee": "cup.and.saucer.fill", "utensils": "fork.knife", "utensils-crossed": "fork.knife", "pizza": "fork.knife",
        "beer": "mug.fill", "wine": "wineglass.fill", "book": "book.fill", "book-open": "book.fill", "library": "books.vertical.fill",
        "school": "graduationcap.fill", "graduation-cap": "graduationcap.fill", "tree": "tree.fill", "trees": "tree.fill",
        "tree-pine": "tree.fill", "mountain": "mountain.2.fill", "mountain-snow": "mountain.2.fill", "tent": "tent.fill",
        "waves": "water.waves", "sun": "sun.max.fill", "moon": "moon.fill", "plane": "airplane", "train": "tram.fill",
        "train-front": "tram.fill", "tram-front": "tram.fill", "bus": "bus.fill", "car": "car.fill", "bike": "bicycle",
        "ship": "ferry.fill", "sailboat": "sailboat.fill", "fuel": "fuelpump.fill", "shopping-cart": "cart.fill",
        "shopping-bag": "bag.fill", "store": "storefront.fill", "camera": "camera.fill", "music": "music.note",
        "film": "film", "clapperboard": "film", "theater": "theatermasks.fill", "drama": "theatermasks.fill",
        "palette": "paintpalette.fill", "flag": "flag.fill", "user": "person.fill", "users": "person.2.fill",
        "briefcase": "briefcase.fill", "hospital": "cross.case.fill", "stethoscope": "stethoscope", "dumbbell": "dumbbell.fill",
        "globe": "globe", "compass": "safari.fill", "anchor": "ferry.fill", "gift": "gift.fill", "bookmark": "bookmark.fill",
        "lightbulb": "lightbulb.fill", "info": "info.circle.fill", "circle": "circle.fill", "square": "square.fill",
        "triangle": "triangle.fill", "check": "checkmark", "x": "xmark", "alert-triangle": "exclamationmark.triangle.fill",
        "triangle-alert": "exclamationmark.triangle.fill", "flower": "leaf.fill", "leaf": "leaf.fill", "dog": "dog.fill",
        "cat": "cat.fill", "fish": "fish.fill", "bird": "bird.fill", "trophy": "trophy.fill", "medal": "medal.fill",
        "microscope": "microscope", "flask-conical": "flask.fill", "cpu": "cpu", "laptop": "laptopcomputer",
        "phone": "phone.fill", "mail": "envelope.fill", "calendar": "calendar", "clock": "clock.fill", "zap": "bolt.fill",
        "parking-circle": "parkingsign.circle.fill", "square-parking": "parkingsign", "tower-control": "antenna.radiowaves.left.and.right",
        "university": "building.columns.fill", "museum": "building.columns.fill", "bridge": "road.lanes",
        // Food and drink, common on restaurant maps.
        "ice-cream-cone": "birthday.cake.fill", "ice-cream-bowl": "birthday.cake.fill", "ice-cream": "birthday.cake.fill",
        "cake": "birthday.cake.fill", "cake-slice": "birthday.cake.fill", "croissant": "birthday.cake.fill", "cookie": "birthday.cake.fill",
        "dessert": "birthday.cake.fill", "candy": "birthday.cake.fill", "cup-soda": "takeoutbag.and.cup.and.straw.fill",
        "sandwich": "takeoutbag.and.cup.and.straw.fill", "soup": "takeoutbag.and.cup.and.straw.fill", "salad": "leaf.fill",
        "carrot": "carrot.fill", "martini": "wineglass.fill", "glass-water": "waterbottle.fill", "chef-hat": "fork.knife",
    ]

    static func symbolName(forLucideIcon name: String) -> String? {
        let normalizedName = name.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "lucide-", with: "")
        guard let symbolName = NoteIconSymbols.systemName(forLucideIdentifier: normalizedName) ?? olderSymbolsByLucideName[normalizedName],
              MapMarkerGlyph.systemHasSymbol(symbolName) else { return nil }
        return symbolName
    }
}

/// What a map marker draws for an icon: a symbol, in its filled form where the system has one so it reads on the
/// marker's colour, or an emoji. A picture icon, which a marker's glyph cannot draw, and a symbol the system lacks
/// draw none, and the marker keeps its plain look.
enum MapMarkerGlyph: Hashable {
    case symbol(systemName: String)
    case emoji(String)

    /// The icon a base marker's text names: a Lucide name as the Maps plugin writes it (`map-pin`), else any icon a
    /// note's `icon` names (an emoji, Iconize's `LiMapPin`, an SF Symbol name). The symbol is the unfilled one, as the
    /// icon picker offers it.
    static func icon(forMarkerText text: String) -> NoteIcon? {
        if let systemName = BaseIconMapping.symbolName(forLucideIcon: text) { return .symbol(systemName: systemName) }
        return NoteIcon(propertyText: text)
    }

    init?(markerText: String) {
        self.init(icon: Self.icon(forMarkerText: markerText))
    }

    init?(icon: NoteIcon?) {
        switch icon {
        case .emoji(let emoji)?: self = .emoji(emoji)
        case .symbol(let systemName)?:
            guard Self.systemHasSymbol(systemName) else { return nil }
            let filledName = systemName.hasSuffix(".fill") ? systemName : systemName + ".fill"
            self = .symbol(systemName: Self.systemHasSymbol(filledName) ? filledName : systemName)
        case .picture?, nil: return nil
        }
    }

    /// Whether the system draws a symbol of this name. Asked once per marker when a map's notes are read or styled,
    /// as a base's cells asked it before.
    static func systemHasSymbol(_ systemName: String) -> Bool {
        #if canImport(UIKit)
        UIImage(systemName: systemName) != nil
        #else
        NSImage(systemSymbolName: systemName, accessibilityDescription: nil) != nil
        #endif
    }
}
