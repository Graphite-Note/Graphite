/**
 * File: VaultStoreObsidianSettings.swift
 * --------------------------------------
 * Layer: Core
 * Description: The vault's Obsidian settings files in `.obsidian`: `app.json`, property types, bookmarks, Templates,
 *              Daily notes and appearance, each read as Obsidian writes it and saved by merging only what changed.
 *              They are read beside the store's actor (VaultStoreSettingsReading.swift) and saved on it.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 25/12/2026
 */

import Foundation

/// The vault's Obsidian settings files. Each save reads the file again and fails instead of overwriting when it changes
/// meanwhile, so a setting Obsidian changed since Graphite read it is kept.
extension VaultStore {
    public static let applicationConfigurationPath = ".obsidian/app.json"

    /// - Parameter updatesLinksWhenKeyIsAbsent: The value of "Automatically update internal links" while the file does not
    ///   say; see `ObsidianSettings.init(applicationConfigurationData:updatesLinksWhenKeyIsAbsent:)`.
    public nonisolated func settings(updatesLinksWhenKeyIsAbsent: Bool = false) async throws -> ObsidianSettings {
        try await readSettingsFile(at: Self.applicationConfigurationPath, as: { configurationData in
            guard let configurationData else {
                var settings = ObsidianSettings()
                settings.updatesLinksAutomatically = updatesLinksWhenKeyIsAbsent
                return settings
            }
            return try ObsidianSettings(applicationConfigurationData: configurationData, updatesLinksWhenKeyIsAbsent: updatesLinksWhenKeyIsAbsent)
        }, keeping: { record, settings in record.settings = settings })
    }

    /// Property types assigned in Obsidian (`.obsidian/types.json`). Missing or unreadable
    /// files mean no assignments, and types are then inferred from values.
    public nonisolated func propertyTypes() async -> [String: PropertyType] {
        let assignedTypes = try? await readSettingsFile(at: Self.propertyTypesPath, as: Self.propertyTypes) // Unreadable: none, as above.
        return assignedTypes ?? [:]
    }

    /// The property types the contents of `.obsidian/types.json` assign, none without the file.
    public static func propertyTypes(configurationData: Data?) throws -> [String: PropertyType] {
        guard let configurationData, let configuration = try JSONSerialization.jsonObject(with: configurationData) as? [String: Any],
              let assignedTypes = configuration["types"] as? [String: Any] else { return [:] }
        // One assignment that is not a name, as another program may write, leaves the others their types.
        return assignedTypes.compactMapValues { assignedType in (assignedType as? String).flatMap(PropertyType.init(rawValue:)) }
    }

    /// Assigns a type to a property in `.obsidian/types.json`, as Obsidian's Properties view
    /// does, keeping the rest of the file. The values in notes are not converted.
    public func setPropertyType(_ type: PropertyType, forKey key: String) throws {
        try updatePropertyTypeAssignments { assignments in
            let existingKey = assignments.keys.first { assignedKey in assignedKey.caseInsensitiveCompare(key) == .orderedSame } ?? key
            assignments[existingKey] = type.rawValue
        }
    }

    /// Moves a property's assigned type to its new name after a rename.
    public func movePropertyType(from oldKey: String, to newKey: String) throws {
        try updatePropertyTypeAssignments { assignments in
            guard let assignedKey = assignments.keys.first(where: { assignedKey in assignedKey.caseInsensitiveCompare(oldKey) == .orderedSame }),
                  let type = assignments.removeValue(forKey: assignedKey) else { return }
            // Names are one whatever their capitals: a type the new name had as "Deadline" would stand beside "deadline".
            for otherKey in assignments.keys where otherKey.caseInsensitiveCompare(newKey) == .orderedSame { assignments[otherKey] = nil }
            assignments[newKey] = type
        }
    }

    public static var propertyTypesPath: String { ".obsidian/types.json" }

    /// Changes the property type assignments of `.obsidian/types.json` and keeps the rest of the file; unchanged
    /// assignments leave the file as it was.
    func updatePropertyTypeAssignments(_ update: (inout [String: Any]) -> Void) throws {
        try saveConfiguration(at: Self.propertyTypesPath) { existingData in
            var configuration: [String: Any] = [:]
            if let existingData, !existingData.isEmpty {
                guard let existing = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] else { // The message below says why.
                    throw GraphiteError.invalidFile("“.obsidian/types.json” is not a JSON object, so Graphite leaves it unchanged.")
                }
                configuration = existing
            }
            let writtenAssignments = configuration["types"] as? [String: Any]
            if let writtenTypes = configuration["types"], !(writtenTypes is NSNull), writtenAssignments == nil {
                throw GraphiteError.invalidFile("The property types in “.obsidian/types.json” are not a JSON object, so Graphite leaves them unchanged.")
            }
            var assignments = writtenAssignments ?? [:]
            let original = assignments as NSDictionary
            update(&assignments)
            // Unchanged assignments leave the file as it was, formatting included.
            if let existingData, original.isEqual(to: assignments) { return existingData }
            let types = try JSONDecoder().decode(JSONValue.self, from: JSONSerialization.data(withJSONObject: assignments))
            return try PluginConfiguration.merged(existingData: existingData, values: ["types": types])
        }
    }

    /// Obsidian's bookmarks (`.obsidian/bookmarks.json`); none when missing, an error when
    /// the file exists and cannot be read.
    public nonisolated func bookmarks() async throws -> BookmarkList {
        try await readSettingsFile(at: BookmarkList.configurationPath, as: BookmarkList.init(configurationData:))
    }

    /// Applies `change` to the bookmarks as they are in the file now, so a change made
    /// elsewhere meanwhile is kept, and returns the result.
    @discardableResult
    public func updateBookmarks(_ change: (inout BookmarkList) -> Void) throws -> BookmarkList {
        var updated = BookmarkList()
        // A vault without bookmarks gets a file only once there is one to keep.
        if try configurationData(at: BookmarkList.configurationPath) == nil {
            change(&updated)
            if updated.items.isEmpty { return updated }
            updated = BookmarkList()
        }
        try saveConfiguration(at: BookmarkList.configurationPath) { existingData in
            let existing = try BookmarkList(configurationData: existingData)
            updated = existing
            change(&updated)
            // Unchanged bookmarks leave the file as it was, formatting included.
            if updated == existing, let existingData { return existingData }
            return updated.configurationData()
        }
        return updated
    }

    /// Obsidian's Templates settings (`.obsidian/templates.json`); defaults when missing, an
    /// error when the file exists and cannot be read.
    public nonisolated func templateSettings() async throws -> TemplateSettings {
        try await readSettingsFile(at: TemplateSettings.configurationPath, as: Self.templateSettings(in:))
    }

    /// The same, read in turn with the store's other work: for a step on the actor that goes on to write by them.
    func templateSettingsInTurn() throws -> TemplateSettings {
        try Self.templateSettings(in: configurationData(at: TemplateSettings.configurationPath))
    }

    private static func templateSettings(in configurationData: Data?) throws -> TemplateSettings {
        try PluginConfiguration.settings(in: configurationData, ofFileAt: TemplateSettings.configurationPath, as: TemplateSettings.init(configurationData:))
    }

    /// Writes what differs from `previous`, the settings the caller changed; the rest stays as the file has it now.
    public func saveTemplateSettings(_ settings: TemplateSettings, changedFrom previous: TemplateSettings) throws {
        try saveConfiguration(at: TemplateSettings.configurationPath) { existingData in
            try settings.carryingChanges(since: previous, onto: TemplateSettings(configurationData: existingData))
                .mergedConfigurationData(existingData: existingData)
        }
    }

    /// Obsidian's Daily notes settings (`.obsidian/daily-notes.json`); defaults when missing,
    /// an error when the file exists and cannot be read. The folder for new notes stands in for a folder of their own
    /// only while the vault has it, as in Obsidian.
    public nonisolated func dailyNoteSettings() async throws -> DailyNoteSettings {
        var settings = try await readSettingsFile(at: DailyNoteSettings.configurationPath, as: { data in
            try PluginConfiguration.settings(in: data, ofFileAt: DailyNoteSettings.configurationPath, as: DailyNoteSettings.init(configurationData:))
        })
        settings.folder = (try? folderAsStored(VaultPath(settings.folder)).rawValue) ?? settings.folder // No path of the vault: as written.
        let applicationSettings = try? await readSettingsFile(at: Self.applicationConfigurationPath, as: { data in // Told of by `settings()`.
            try data.map { data in try ObsidianSettings(applicationConfigurationData: data) }
        })
        if let applicationSettings,
           case .specifiedFolder(let folder) = applicationSettings.newNoteLocation {
            settings.folderForNewNotes = folderAsStored(folder) ?? ""
        }
        return settings
    }

    /// A folder of the vault spelled as the file system has it, nil when the vault has none there. A disk finds `Daily` by
    /// `daily`, but the vault's own paths are compared letter by letter.
    private nonisolated func folderAsStored(_ folder: String) -> String? {
        guard !folder.isEmpty, let location = try? VaultPath(folder).url(in: root), // A path outside the vault is no folder of it.
              let values = try? location.resourceValues(forKeys: [.isDirectoryKey, .canonicalPathKey]), // Not there: the vault has none.
              values.isDirectory == true else { return nil }
        guard let canonicalPath = values.canonicalPath,
              let canonicalRoot = try? root.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath, // Unreadable: the name as typed.
              canonicalPath.hasPrefix(canonicalRoot + "/"),
              let storedFolder = try? VaultPath(String(canonicalPath.dropFirst(canonicalRoot.count + 1))).rawValue, // The same.
              storedFolder.caseInsensitiveCompare(folder) == .orderedSame else { return folder } // A symbolic link keeps the name it has in the vault.
        return storedFolder
    }

    /// `folder` as the file system spells it. Of one that is still to be made, as `media/2026` in a folder called `Media`,
    /// the folders the vault has already.
    nonisolated func folderAsStored(_ folder: VaultPath) throws -> VaultPath {
        guard !folder.rawValue.isEmpty else { return folder }
        if let storedFolder = folderAsStored(folder.rawValue) { return try VaultPath(storedFolder) }
        return try folderAsStored(folder.parent).appending(folder.name)
    }

    /// The path of a file to be made, with its folder as the file system spells it: a file made at `inbox/New.md` in a
    /// folder called `Inbox` is known to the index as `Inbox/New.md` only.
    public func pathInFolderAsStored(_ path: VaultPath) throws -> VaultPath {
        try folderAsStored(path.parent).appending(path.name)
    }

    /// As `saveTemplateSettings(_:changedFrom:)`.
    public func saveDailyNoteSettings(_ settings: DailyNoteSettings, changedFrom previous: DailyNoteSettings) throws {
        try saveConfiguration(at: DailyNoteSettings.configurationPath) { existingData in
            try settings.carryingChanges(since: previous, onto: DailyNoteSettings(configurationData: existingData))
                .mergedConfigurationData(existingData: existingData)
        }
    }

    /// Obsidian's appearance settings (`.obsidian/appearance.json`); Obsidian's defaults
    /// when the file is missing. Throws when the file is there but is not a JSON object.
    public nonisolated func appearance() async throws -> ObsidianAppearance {
        try await readSettingsFile(at: ObsidianAppearance.configurationPath, as: { configurationData in
            try configurationData.map(ObsidianAppearance.init(configurationData:)) ?? ObsidianAppearance()
        }, keeping: { record, appearance in record.appearance = appearance })
    }

    /// Writes the appearance settings that changed into `.obsidian/appearance.json`,
    /// keeping every other key and its layout. Fails instead of overwriting when the file
    /// changes during the merge.
    /// - Parameter previousAppearance: The settings the caller changed. Only keys that
    ///   differ from them are written, so a key Obsidian changed since keeps its new value.
    ///   Without them, the settings Graphite last read or saved are the starting point.
    public func saveAppearance(_ appearance: ObsidianAppearance, changedFrom previousAppearance: ObsidianAppearance? = nil) throws {
        let startingAppearance = previousAppearance ?? settingsFilesRecord.withLock { record in record.appearance }
        // Without a file, a save that changes nothing has nothing to write.
        if try !fileExists(VaultPath(ObsidianAppearance.configurationPath)), appearance == (startingAppearance ?? ObsidianAppearance()) {
            settingsFilesRecord.withLock { record in record.appearance = appearance }
            return
        }
        try saveConfiguration(at: ObsidianAppearance.configurationPath) { existingData in
            try appearance.mergedConfigurationData(existingData: existingData, changedFrom: startingAppearance)
        }
        settingsFilesRecord.withLock { record in record.appearance = appearance }
    }

    /// Internal so other Obsidian settings files in Core (community plugins) read the same way.
    /// Nil only when the file does not exist: a file that is too large or cannot be read
    /// throws, so a settings screen never shows an unreadable file as an empty one.
    func configurationData(at relativePath: String) throws -> Data? {
        let path = try VaultPath(relativePath)
        guard try fileExists(path) else { return nil }
        return try readInTurn(path, maximumBytes: Self.maximumConfigurationBytes).data
    }

    /// How often a settings file is read again for a change made in it between its reading and its writing.
    private static let maximumSaveAttempts = 5

    /// Rewrites an Obsidian settings file with `merge`. A file that changes in the meantime is not written over: it is read
    /// again and `merge` is asked again. Two windows on the vault both follow a rename in the bookmarks and the folder
    /// colors at the same moment, and the later one's change failed with a message.
    func saveConfiguration(at relativePath: String, merge: (Data?) throws -> Data) throws {
        let path = try VaultPath(relativePath)
        let url = try path.url(in: root)
        try createDirectory(path.parent)
        for attempt in 1...Self.maximumSaveAttempts {
            let existingSnapshot = try fileExists(path) ? try readInTurn(path, maximumBytes: Self.maximumConfigurationBytes) : nil
            let mergedConfiguration = try merge(existingSnapshot?.data)
            guard mergedConfiguration != existingSnapshot?.data else { return }
            do {
                try writer.write(mergedConfiguration, to: url, expecting: existingSnapshot.map { snapshot in .revision(snapshot.revision) } ?? .absent)
                settingsFilesRecord.withLock { record in record.countSave() }
                return
            } catch GraphiteError.conflict where attempt < Self.maximumSaveAttempts {
                continue
            }
        }
    }

    /// Writes the Graphite settings that changed into `.obsidian/app.json`, preserving
    /// everything else in the file. Fails instead of overwriting when the file changes
    /// during the merge.
    /// - Parameter previousSettings: The settings the caller changed, such as the copy a
    ///   settings screen shows. Only keys that differ from them are written, so a key
    ///   Obsidian changed since the caller's copy was read keeps its new value. Without
    ///   them, the settings Graphite last read or saved are the starting point.
    public func saveSettings(_ settings: ObsidianSettings, changedFrom previousSettings: ObsidianSettings? = nil) throws {
        let path = try VaultPath(Self.applicationConfigurationPath)
        let url = try path.url(in: root)
        let fileIsThere = try fileExists(path)
        let startingSettings = previousSettings ?? settingsFilesRecord.withLock { record in record.settings }
        // Without a file, a save that changes nothing has nothing to write.
        guard fileIsThere || settings != (startingSettings ?? ObsidianSettings()) else {
            settingsFilesRecord.withLock { record in record.settings = settings }
            return
        }
        try createDirectory(path.parent)
        let existingSnapshot = fileIsThere ? try writer.read(url, maximumBytes: Self.maximumConfigurationBytes) : nil
        let mergedConfiguration = try settings.mergedApplicationConfigurationData(existingData: existingSnapshot?.data, changedFrom: startingSettings)
        if mergedConfiguration != existingSnapshot?.data {
            try writer.write(mergedConfiguration, to: url, expecting: existingSnapshot.map { snapshot in .revision(snapshot.revision) } ?? .absent)
        }
        settingsFilesRecord.withLock { record in
            record.settings = settings
            record.countSave()
        }
    }
}
