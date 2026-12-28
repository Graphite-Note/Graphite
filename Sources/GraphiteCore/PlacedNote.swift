/**
 * File: PlacedNote.swift
 * ----------------------
 * Layer: Core
 * Description: A note the map places, with its icon, and the properties a vault places notes by.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

import Foundation

/// A note placed on the map by one of its properties.
public struct PlacedNote: Hashable, Sendable, Identifiable {
    public let path: VaultPath
    public let coordinate: BaseCoordinate
    /// The icon the note's `icon` property names, which its marker draws; nil draws the plain marker.
    public let icon: NoteIcon?
    /// Which of the note's places this is, counted from 0: a note with several has a marker for each.
    public let placeIndex: Int
    public var id: Identifier { Identifier(path: path, placeIndex: placeIndex) }

    /// One place of one note.
    public struct Identifier: Hashable, Sendable {
        public let path: VaultPath
        public let placeIndex: Int

        public init(path: VaultPath, placeIndex: Int = 0) {
            self.path = path
            self.placeIndex = placeIndex
        }
    }

    public init(path: VaultPath, coordinate: BaseCoordinate, icon: NoteIcon? = nil, placeIndex: Int = 0) {
        self.path = path
        self.coordinate = coordinate
        self.icon = icon
        self.placeIndex = placeIndex
    }

    /// The property that places a note in any vault: `coordinates`, which Bases' map view and
    /// Obsidian's Maps plugin read. It holds `[lat, lng]` or `"lat, lng"`.
    public static let defaultPropertyNames = ["coordinates"]
    /// The property the Map View community plugin reads when its settings name none.
    static let mapViewDefaultPropertyName = "location"

    /// A plugin's settings file larger than this is not read: it is untrusted input.
    static let maximumSettingsBytes = 1_048_576

    /// The properties this vault places notes with, in the order they are read: the one the
    /// Geocoding Properties plugin is set to write coordinates into, the one the Map View
    /// plugin reads when it is installed (`location` unless its settings name another), then
    /// `defaultPropertyNames`. A vault whose plugins write `Coordonnées` is placed by
    /// `Coordonnées`, as in Obsidian; a vault without Map View is not placed by `location`.
    /// Reads two small files, so it is called off the main thread.
    public static func propertyNames(vaultRoot: URL) -> [String] {
        var names: [String] = []
        func add(_ name: String?) {
            guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty,
                  !names.contains(where: { listedName in listedName.caseInsensitiveCompare(name) == .orderedSame }) else { return }
            names.append(name)
        }
        let pluginsFolder = vaultRoot.appendingPathComponent(CommunityPluginList.pluginsFolderPath, isDirectory: true)
        if let settings = settingsObject(at: pluginsFolder.appendingPathComponent("geocoding-properties/data.json")),
           let location = (settings["properties"] as? [String: Any])?["location"] as? [String: Any],
           location["enabled"] as? Bool != false {
            add(location["frontmatterKey"] as? String)
        }
        let mapViewFolder = pluginsFolder.appendingPathComponent("obsidian-map-view", isDirectory: true)
        if (try? mapViewFolder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { // Unreadable: no Map View.
            add(settingsObject(at: mapViewFolder.appendingPathComponent("data.json"))?["frontMatterKey"] as? String ?? mapViewDefaultPropertyName)
        }
        for name in defaultPropertyNames { add(name) }
        return names
    }

    private static func settingsObject(at location: URL) -> [String: Any]? {
        guard let size = try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maximumSettingsBytes,
              let data = try? Data(contentsOf: location) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// The icon a note's `icon` property names among `properties`, as the rest of Graphite reads it (`NoteIcon`): a
    /// scalar only, so a list or a mapping names none. A picture icon is kept, and drawn as the plain marker.
    public static func icon(in properties: [BaseFrontmatterEntry]) -> NoteIcon? {
        for entry in properties where entry.key.caseInsensitiveCompare(NoteIcon.propertyKey) == .orderedSame {
            if case .scalar(let text, _) = entry.node, let icon = NoteIcon(propertyText: text) { return icon }
        }
        return nil
    }

    /// The first place a note's properties give, or nil (`coordinates(in:propertyNames:source:calendar:)`).
    public static func coordinate(in properties: [BaseFrontmatterEntry], propertyNames: [String], source: VaultPath,
                                  calendar: Calendar = .current) -> BaseCoordinate? {
        coordinates(in: properties, propertyNames: propertyNames, source: source, calendar: calendar).first
    }

    /// The places a note's properties give. The first of `propertyNames` that reads
    /// as a place, or as several, wins; a value that is none, such as an address or a city written as
    /// text, places nothing rather than being guessed at.
    public static func coordinates(in properties: [BaseFrontmatterEntry], propertyNames: [String], source: VaultPath,
                                   calendar: Calendar = .current) -> [BaseCoordinate] {
        for name in propertyNames {
            for entry in properties where entry.key.caseInsensitiveCompare(name) == .orderedSame {
                let value = BaseFrontmatter.value(of: entry.node, declaredType: nil, source: source, calendar: calendar)
                let places = BaseCoordinate.places(in: value)
                if !places.isEmpty { return places }
            }
        }
        return []
    }
}
