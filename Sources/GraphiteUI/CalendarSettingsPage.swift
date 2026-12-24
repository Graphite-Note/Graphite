/**
 * File: CalendarSettingsPage.swift
 * --------------------------------
 * Layer: UI
 * Description: Settings › Calendar: whether Graphite may read Calendar and Reminders, the folder of each calendar's
 *              event notes, and the Reminders lists tasks are sent to and brought in from.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// What Settings › Calendar reads and changes.
struct CalendarSettingsActions {
    /// Whether a vault is open, whose settings the page shows.
    let hasVault: Bool
    /// The settings in the vault's file; nil while they cannot be read.
    let settings: @MainActor () async -> CalendarSettings?
    /// Changes when a settings file of the vault did, as by another window, another app or a sync.
    let settingsReadingCount: Int
    /// Writes what differs from the settings given second, and tells whether it could.
    let saveSettings: @MainActor (CalendarSettings, CalendarSettings) async -> Bool
    /// Calendar or Reminders access, asking the person when they never answered and the argument is true.
    let access: @MainActor (CalendarStoreEntity, _ asking: Bool) async -> CalendarAccess
    let lists: @MainActor (CalendarStoreEntity) -> [CalendarList]
    /// Saves the folders typed when Graphite quits with the page open.
    let typedSettings: TypedSettings
}

/// Settings › Calendar. The settings are the vault's (`.obsidian/graphite-calendar.json`); access is the device's, and
/// is asked here only when the person taps Allow.
struct CalendarSettingsPage: View {
    let actions: CalendarSettingsActions
    /// The vault's folder, for a phone's folder pickers; nil keeps the typed folders.
    var vaultRoot: URL? = nil
    @State private var draft = CalendarSettings()
    @State private var savedSettings = CalendarSettings()
    @State private var eventAccess = CalendarAccess.notAsked
    @State private var reminderAccess = CalendarAccess.notAsked
    @State private var calendars: [CalendarList] = []
    @State private var reminderLists: [CalendarList] = []
    /// The changes being written, which the file is read after.
    @State private var lastWrite: Task<Void, Never>?

    var body: some View {
        Form {
            if !actions.hasVault { SettingsNeedAVault(what: "calendar settings") }
            Section {
                accessRow("Calendars", access: eventAccess, entity: .events)
                accessRow("Reminders", access: reminderAccess, entity: .reminders)
            } header: {
                Text("Access")
            } footer: {
                Text("Graphite asks once, when you first use a feature. What it reads stays on this device, and goes into a note only "
                     + "when you ask.")
                    .formFooterAlignment()
            }
            eventNotesSection
            Section {
                Picker("Send Tasks To", selection: $draft.taskListTitle) {
                    Text("Default List").tag("")
                    ForEach(listTitles(including: draft.taskListTitle), id: \.self) { title in Text(title).tag(title) }
                }
                Picker("Insert Reminders From", selection: $draft.importedListTitle) {
                    Text("All Lists").tag("")
                    ForEach(listTitles(including: draft.importedListTitle), id: \.self) { title in Text(title).tag(title) }
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("“Reminders: Send task to Reminders” sends the task at the cursor with its 📅 due date, and links the two with a "
                     + "block ID such as ^reminder-k3j9x2ab at the end of the task's line. Ticking either one ticks the other when Graphite "
                     + "comes to the front or leaves it. Graphite never deletes a reminder.")
                    .formFooterAlignment()
            }
        }
        .disabled(!actions.hasVault)
        .navigationTitle("Calendar")
        .task(id: actions.settingsReadingCount) { await load() }
        .task { await readAccess(asking: nil) }
        // A list chosen here, and not one the file brought (`load()`), which would save a folder's name half typed.
        .onChange(of: draft.taskListTitle) { if draft.taskListTitle != savedSettings.taskListTitle { save() } }
        .onChange(of: draft.importedListTitle) { if draft.importedListTitle != savedSettings.importedListTitle { save() } }
        .savesWhatWasTyped(in: actions.typedSettings, with: save)
    }

    /// Where an event's note goes: one folder for every calendar, and one for each calendar. A phone picks them from the vault.
    private var eventNotesSection: some View {
        Section {
            if SettingsDevice.current == .phone, let vaultRoot {
                SettingsFolderRow(title: "Default Folder", folder: draft.defaultEventNoteFolder, vaultRoot: vaultRoot) { folder in
                    draft.defaultEventNoteFolder = folder
                    save()
                }
                ForEach(calendars) { calendar in
                    SettingsFolderRow(title: calendar.title, folder: draft.eventNoteFolders[calendar.title] ?? "", vaultRoot: vaultRoot,
                                      vaultFolderName: "Default Folder") { folder in
                        draft.eventNoteFolders[calendar.title] = folder
                        save()
                    }
                }
            } else {
                SettingsTextField(title: "Default Folder", prompt: "Location for new notes", text: $draft.defaultEventNoteFolder, submit: save)
                ForEach(calendars) { calendar in
                    SettingsTextField(title: calendar.title, prompt: "Default folder", text: folderBinding(forCalendarTitled: calendar.title),
                                      submit: save)
                }
            }
        } header: {
            Text("Event Notes")
        } footer: {
            Text("Choosing an event in the calendar panel opens its note, made the first time with the event's date, times, place "
                 + "and attendees as properties, and named by its day and title, as “2026-11-12 Lecture”.")
                .formFooterAlignment()
        }
    }

    private func accessRow(_ title: String, access: CalendarAccess, entity: CalendarStoreEntity) -> some View {
        LabeledContent(title) {
            switch access {
            case .notAsked:
                Button("Allow…") { Task { await allow(entity) } }
            case .granted: Text("Allowed")
            case .writeOnly, .refused: Text("Not Allowed")
            case .restricted: Text("Restricted")
            }
        }
    }

    /// The lists offered, with the chosen one kept while it is not among them, as before access is allowed.
    private func listTitles(including chosenTitle: String) -> [String] {
        let titles = reminderLists.map(\.title)
        return chosenTitle.isEmpty || titles.contains(chosenTitle) ? titles : titles + [chosenTitle]
    }

    private func folderBinding(forCalendarTitled calendarTitle: String) -> Binding<String> {
        Binding(get: { draft.eventNoteFolders[calendarTitle] ?? "" }, set: { folder in draft.eventNoteFolders[calendarTitle] = folder })
    }

    private func load() async {
        var writeBeforeReading: Task<Void, Never>?
        var loaded: CalendarSettings?
        // Never read over a choice still being saved, as when the page comes back from a folder picker.
        repeat {
            writeBeforeReading = lastWrite
            await writeBeforeReading?.value
            loaded = await actions.settings()
        } while lastWrite != writeBeforeReading
        guard let loaded, !Task.isCancelled else { return }
        // What is typed and not saved yet stays, and is written over nothing else. A folder saved without the slash typed at its
        // end is no change of the page's: kept as one, it went over the folder chosen elsewhere as the page closed.
        let isSaved = draftAsWritten == savedSettings && loaded != savedSettings
        draft = isSaved ? loaded : draft.carryingChanges(since: savedSettings, onto: loaded)
        savedSettings = loaded
    }

    private func allow(_ entity: CalendarStoreEntity) async {
        await readAccess(asking: entity)
    }

    private func readAccess(asking entity: CalendarStoreEntity?) async {
        eventAccess = await actions.access(.events, entity == .events)
        reminderAccess = await actions.access(.reminders, entity == .reminders)
        calendars = actions.lists(.events)
        reminderLists = actions.lists(.reminders)
    }

    /// The page's settings as the file holds them: a folder without slashes at its ends, and none for a calendar without one.
    private var draftAsWritten: CalendarSettings {
        var settings = draft
        settings.defaultEventNoteFolder = settings.defaultEventNoteFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        settings.eventNoteFolders = settings.eventNoteFolders.mapValues { folder in folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }
            .filter { _, folder in !folder.isEmpty }
        return settings
    }

    private func save() {
        let settings = draftAsWritten
        guard settings != savedSettings else { return }
        let settingsBeforeChange = savedSettings
        savedSettings = settings
        let write = Task {
            // Not written: the next save tries it again with its own change.
            if await !actions.saveSettings(settings, settingsBeforeChange) { savedSettings = settingsBeforeChange }
        }
        lastWrite = write
        actions.typedSettings.isBeingWritten(by: write)
    }
}
