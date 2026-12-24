/**
 * File: VaultStoreSettingsAfterMoves.swift
 * ----------------------------------------
 * Layer: Core
 * Description: The folders and notes the vault's settings name, such as the daily notes' folder and template, follow them
 *              when they are renamed or moved.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation

extension VaultStore {
    /// A member of a settings file that names an item of the vault.
    private struct SettingNamingItem {
        /// The member's names from the outside in, `*` for any.
        let names: [String]
        /// Whether it names a note, whose `.md` it may leave out. A folder `Journal` and a note `Journal.md` often stand
        /// beside each other, and one does not move with the other.
        var namesNote = false
    }

    private static let settingsNamingItems: [(file: String, members: [SettingNamingItem])] = [
        (applicationConfigurationPath, [SettingNamingItem(names: [ObsidianSettings.attachmentFolderPathKey]),
                                        SettingNamingItem(names: [ObsidianSettings.newFileFolderPathKey])]),
        (TemplateSettings.configurationPath, [SettingNamingItem(names: ["folder"])]),
        (DailyNoteSettings.configurationPath, [SettingNamingItem(names: ["folder"]), SettingNamingItem(names: ["template"], namesNote: true)]),
        (CalendarSettings.configurationPath, [SettingNamingItem(names: ["defaultEventNoteFolder"]), SettingNamingItem(names: ["eventNoteFolders", "*"]),
                                              SettingNamingItem(names: [CalendarCopySettings.key, "file"])]),
    ]

    /// Writes the new place of a moved folder or note where a setting names it, or a folder above. Left as it was, the
    /// daily notes went on in a new folder under the old name, attachments and templates as well, and a daily note whose
    /// template had been renamed was not made at all.
    /// - Returns: Whether a setting changed.
    public func followMoveInSettings(from oldPath: VaultPath, to newPath: VaultPath) throws -> Bool {
        var changedASetting = false
        for (file, members) in Self.settingsNamingItems {
            // A vault without the file names nothing there, and one that is no JSON object is told of when it is read.
            guard let written = try configurationData(at: file) else { continue }
            guard (try? ApplicationConfigurationObject(data: written)) != nil else { continue } // Its reader reports what is wrong with it.
            do {
                try saveFollowingMove(from: oldPath, to: newPath, at: file, members: members, changedASetting: &changedASetting)
            } catch GraphiteError.conflict { // Changed since it was read, as by another window following the same move: read once more.
                try saveFollowingMove(from: oldPath, to: newPath, at: file, members: members, changedASetting: &changedASetting)
            }
        }
        return changedASetting
    }

    private func saveFollowingMove(from oldPath: VaultPath, to newPath: VaultPath, at file: String, members: [SettingNamingItem],
                                   changedASetting: inout Bool) throws {
        var changesFile = false
        try saveConfiguration(at: file) { existingData in
            let configuration = try ApplicationConfigurationObject(data: existingData)
            var changedValues: [String: JSONValue] = [:]
            for member in members {
                guard let valueText = configuration.valueText(named: member.names[0]) else { continue }
                let value = try JSONDecoder().decode(JSONValue.self, from: Data(valueText.utf8))
                let moved = Self.following(value, under: member.names.dropFirst()) { setting in
                    Self.placeAfterMove(of: setting, namesNote: member.namesNote, from: oldPath, to: newPath) { place in
                        (try? fileExists(VaultPath(place))) == true // Cannot be a place in the vault: nothing is there.
                    }
                }
                if moved != value { changedValues[member.names[0]] = moved }
            }
            changesFile = !changedValues.isEmpty
            return try PluginConfiguration.merged(existingData: existingData, values: changedValues)
        }
        changedASetting = changedASetting || changesFile
    }

    private static func following(_ value: JSONValue, under members: ArraySlice<String>, move: (String) -> String?) -> JSONValue {
        guard let member = members.first else { return value.stringValue.flatMap(move).map(JSONValue.string) ?? value }
        guard case .object(var fields) = value else { return value }
        for (name, field) in fields where member == "*" || name == member { fields[name] = following(field, under: members.dropFirst(), move: move) }
        return .object(fields)
    }

    /// The place of what a setting names, when it moved: nil for anything else, such as `./attachments`, which names a
    /// folder beside each note.
    /// - Parameter isThere: Whether the vault has an item at a place now. A setting may be written in other capitals than the
    ///   folder, but a disk that tells capitals apart can have the folder written so as well, which did not move.
    static func placeAfterMove(of setting: String, namesNote: Bool, from oldPath: VaultPath, to newPath: VaultPath,
                               isThere: (String) -> Bool) -> String? {
        let writtenPlace = setting.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !writtenPlace.isEmpty, !oldPath.rawValue.isEmpty, !setting.hasPrefix(".") else { return nil }
        let leavesOutExtension = namesNote && !writtenPlace.lowercased().hasSuffix(".md")
        let place = leavesOutExtension ? writtenPlace + ".md" : writtenPlace
        let start = String(place.prefix(oldPath.rawValue.count)), remainder = place.dropFirst(oldPath.rawValue.count)
        guard remainder.isEmpty || remainder.hasPrefix("/"), start.compare(oldPath.rawValue, options: .caseInsensitive) == .orderedSame,
              start == oldPath.rawValue || !isThere(start) else { return nil }
        let newPlace = newPath.rawValue + remainder
        return leavesOutExtension && newPlace.lowercased().hasSuffix(".md") ? String(newPlace.dropLast(3)) : newPlace
    }
}
