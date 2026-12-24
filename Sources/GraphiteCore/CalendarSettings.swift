/**
 * File: CalendarSettings.swift
 * ----------------------------
 * Layer: Core
 * Description: The Calendar core plugin's settings of a vault, kept in `.obsidian/graphite-calendar.json`: where each
 *              calendar's event notes go, and the Reminders lists tasks are sent to and brought in from.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation

/// The Calendar core plugin's settings of a vault, in `.obsidian/graphite-calendar.json`, which Obsidian ignores.
/// Calendars and lists are named by their titles, which are the same on every device of the person, where EventKit's
/// identifiers are not. Keys this build does not know are kept when the file is written.
public struct CalendarSettings: SettingsCarryingChanges, Sendable {
    public static let configurationPath = ".obsidian/graphite-calendar.json"

    /// The folder of each calendar's event notes, by the calendar's title.
    public var eventNoteFolders: [String: String]
    /// The folder of event notes whose calendar has none of its own; empty for the vault's default location for new notes.
    public var defaultEventNoteFolder: String
    /// The Reminders list tasks are sent to; empty for the list Reminders adds new reminders to.
    public var taskListTitle: String
    /// The Reminders list brought into notes; empty for every list.
    public var importedListTitle: String

    public init(eventNoteFolders: [String: String] = [:], defaultEventNoteFolder: String = "", taskListTitle: String = "", importedListTitle: String = "") {
        self.eventNoteFolders = eventNoteFolders
        self.defaultEventNoteFolder = defaultEventNoteFolder
        self.taskListTitle = taskListTitle
        self.importedListTitle = importedListTitle
    }

    /// Reads the file; a missing file, a missing key or a value of another type takes the default.
    public init(configurationData: Data?) {
        // A file that is not JSON reads as the defaults, and is never written over (`mergedConfigurationData`).
        let decoded = configurationData.flatMap { data in try? JSONDecoder().decode(JSONValue.self, from: data) } // Not JSON: the defaults.
        guard case .object(let fields) = decoded else {
            self.init()
            return
        }
        func text(_ key: String) -> String {
            if case .string(let text) = fields[key] { return text }
            return ""
        }
        var folders: [String: String] = [:]
        if case .object(let folderFields) = fields["eventNoteFolders"] {
            for (calendarTitle, folderValue) in folderFields {
                guard case .string(let folder) = folderValue else { continue }
                let trimmedFolder = PluginConfiguration.folder(folder)
                if !trimmedFolder.isEmpty { folders[calendarTitle] = trimmedFolder }
            }
        }
        self.init(eventNoteFolders: folders, defaultEventNoteFolder: PluginConfiguration.folder(text("defaultEventNoteFolder")),
                  taskListTitle: text("taskList"), importedListTitle: text("importedList"))
    }

    /// The file with these settings, keeping any other keys it has; throws for a file that is not a JSON object, which
    /// is then left as it is.
    public func mergedConfigurationData(existingData: Data?) throws -> Data {
        try PluginConfiguration.merged(existingData: existingData, values: [
            "eventNoteFolders": .object(eventNoteFolders.mapValues(JSONValue.string)), "defaultEventNoteFolder": .string(defaultEventNoteFolder),
            "taskList": .string(taskListTitle), "importedList": .string(importedListTitle),
        ])
    }

    /// `current` with what differs here from `previous`, folder by folder: what a page changed goes over what the file holds,
    /// not what it showed before it had read the file, or while it could not.
    public func carryingChanges(since previous: CalendarSettings, onto current: CalendarSettings) -> CalendarSettings {
        var merged = current
        for calendarTitle in Set(eventNoteFolders.keys).union(previous.eventNoteFolders.keys)
        where eventNoteFolders[calendarTitle] != previous.eventNoteFolders[calendarTitle] {
            merged.eventNoteFolders[calendarTitle] = eventNoteFolders[calendarTitle]
        }
        if defaultEventNoteFolder != previous.defaultEventNoteFolder { merged.defaultEventNoteFolder = defaultEventNoteFolder }
        if taskListTitle != previous.taskListTitle { merged.taskListTitle = taskListTitle }
        if importedListTitle != previous.importedListTitle { merged.importedListTitle = importedListTitle }
        return merged
    }

    /// The folder for a note of an event of `calendarTitle`: the calendar's own, else the default; nil when neither is
    /// set, for the vault's default location for new notes.
    public func eventNoteFolder(forCalendarTitled calendarTitle: String) -> VaultPath? {
        let folder = eventNoteFolders[calendarTitle].flatMap { folder in folder.isEmpty ? nil : folder } ?? defaultEventNoteFolder
        return folder.isEmpty ? nil : try? VaultPath(folder) // A folder no path can name: the vault's location for new notes.
    }
}

extension VaultStore {
    /// The Calendar core plugin's settings (`.obsidian/graphite-calendar.json`); defaults when the file is missing, an error
    /// when it is there and cannot be read.
    public nonisolated func calendarSettings() async throws -> CalendarSettings {
        try await readSettingsFile(at: CalendarSettings.configurationPath, as: { data in
            try PluginConfiguration.settings(in: data, ofFileAt: CalendarSettings.configurationPath, as: CalendarSettings.init(configurationData:))
        })
    }

    /// Writes what differs from `previous`, the settings the caller changed; the rest stays as the file has it now.
    public func saveCalendarSettings(_ settings: CalendarSettings, changedFrom previous: CalendarSettings) throws {
        try saveConfiguration(at: CalendarSettings.configurationPath) { existingData in
            try settings.carryingChanges(since: previous, onto: CalendarSettings(configurationData: existingData))
                .mergedConfigurationData(existingData: existingData)
        }
    }
}
