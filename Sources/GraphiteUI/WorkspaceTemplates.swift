/**
 * File: WorkspaceTemplates.swift
 * ------------------------------
 * Layer: UI
 * Description: Obsidian's Templates and Daily notes core plugins, with the vault's own settings files.
 *
 * Authors: Bahey Shalash
 * Version: 0.18
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

/// A vault settings file that can fail to read, for `reportSettingsProblem`.
enum SettingsProblem {
    case templatesOrDailyNotes, obsidianAppSettings, appearance, bookmarks
}

/// Obsidian's Templates and Daily notes core plugins, with the vault's own settings files.
extension WorkspaceModel {
    /// The Templates settings shown in Settings; Obsidian's defaults while the file cannot be read.
    var templateSettings: TemplateSettings { templateSettingsReading.settings ?? TemplateSettings() }
    /// The Daily notes settings shown in Settings; Obsidian's defaults while the file cannot be read.
    var dailyNoteSettings: DailyNoteSettings { dailyNoteSettingsReading.settings ?? DailyNoteSettings() }

    /// What the person is told when the Templates or Daily notes settings file of the open
    /// vault cannot be read, or nil when both were read.
    var unreadableSettingsMessage: String? {
        let reasons = [templateSettingsReading.unreadableReason, dailyNoteSettingsReading.unreadableReason].compactMap { reason in reason }
        guard !reasons.isEmpty else { return nil }
        return "Graphite could not read the Templates or Daily notes settings in this vault, so templates and daily notes "
            + "are not used until it can. " + reasons.joined(separator: " ")
    }

    /// Lets go of what the settings files of the vault being left said. The next vault's documents show before its own
    /// files are read, which can wait for iCloud: meanwhile its daily note went into the folder the last vault names,
    /// and the last vault's bookmarks and shortcuts showed.
    func forgetSettingsOfVaultBeingLeft() {
        templateSettingsReading = .unreadable(reason: "Its Templates settings are still being read.")
        dailyNoteSettingsReading = .unreadable(reason: "Its Daily notes settings are still being read.")
        bookmarks = BookmarkList()
        keyboardShortcuts.show(.read(HotkeyFile()))
        appearance.forgetUnsavedChanges()
    }

    /// Tells the person that a settings file cannot be read, once: the same message is not
    /// shown again while the problem lasts, as the window comes to the front or the files
    /// are read again. A message of nil says the file reads fine, so a later failure is new.
    /// The files are read again when the window next comes to the front: one iCloud could not download
    /// keeps its date, so nothing else would tell that it can be read by now.
    func reportSettingsProblem(_ problem: SettingsProblem, message: String?) {
        guard let message else {
            reportedSettingsProblems[problem] = nil
            return
        }
        settingsFilesRevisionAtLastReading = nil
        guard reportedSettingsProblems[problem] != message else { return }
        reportedSettingsProblems[problem] = message
        errorMessage = message
    }

    /// What `read` gives for one settings file: its settings, or why it could not be read.
    static func settingsReading<Settings>(_ read: () async throws -> Settings) async -> VaultSettingsReading<Settings> {
        do {
            return .read(try await read())
        } catch {
            return .unreadable(reason: error.localizedDescription)
        }
    }

    /// Notes in the Templates folder, by name; none while the Templates settings cannot be read.
    func templateFiles() -> [VaultPath] { templateFiles(atMost: Self.maximumTemplateCount) }

    /// Whether the Templates folder holds a template: looks no further than the first one.
    var hasTemplateFile: Bool { !templateFiles(atMost: 1).isEmpty }

    private func templateFiles(atMost maximumCount: Int) -> [VaultPath] {
        guard let root = folderAccess?.root, let folder = templateSettingsReading.settings?.folderPath,
              let location = try? folder.url(in: root) else { return [] }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: location, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        var templates: [VaultPath] = []
        while let fileLocation = enumerator.nextObject() as? URL, templates.count < maximumCount {
            guard let values = try? fileLocation.resourceValues(forKeys: Set(keys)) else { continue } // Gone meanwhile.
            if values.isDirectory == true, ClosedPackage.isAt(fileLocation) { enumerator.skipDescendants() }
            guard values.isRegularFile == true, // Not a symbolic link or a named pipe.
                  fileLocation.pathExtension.lowercased() == "md", let path = vaultPath(for: fileLocation) else { continue }
            templates.append(path)
        }
        return templates.sorted { leftPath, rightPath in leftPath.rawValue.localizedStandardCompare(rightPath.rawValue) == .orderedAscending }
    }

    private static var maximumTemplateCount: Int { 500 }

    /// Inserts a template at the cursor of `session`'s note, as Obsidian's "Insert template":
    /// `{{title}}`, `{{date}}` and `{{time}}` are filled in, and the template's properties
    /// are added to the note's.
    /// From the reading view, where no cursor shows, the template goes at the note's end on a line of its
    /// own (`TemplateInsertion.endOfNoteEdit`), and the note switches to editing (the default editing mode),
    /// so the inserted text is where it can be changed at once.
    /// `placesCursorAtTextStart` puts the cursor at the start of the note's text instead of after the template, for a note
    /// made from it (`createNote(fromTemplate:)`), so it opens at its top.
    func insertTemplate(_ template: VaultPath, into session: MarkdownSession, placesCursorAtTextStart: Bool = false) async {
        guard let store else { return }
        guard let settings = templateSettingsReading.settings else {
            errorMessage = unreadableSettingsMessage
            return
        }
        do {
            let snapshot = try await store.read(template, maximumBytes: MarkdownSession.maximumEditableBytes)
            guard let templateText = NoteTextEncoding.decode(snapshot.data)?.text else {
                throw NoteTextEncoding.unreadableText(of: "“\(template.name)”", snapshot.data)
            }
            let rendered = await fillingCalendarEvents(
                in: TemplateRenderer.render(templateText, title: session.path.stem, date: .now, dateFormat: settings.dateFormat, timeFormat: settings.timeFormat,
                                            language: preferences.dateNames.language),
                on: dailyNoteDay(of: session.path) ?? CalendarDay(.now, in: personalCalendar), note: session.path)
            let declaredTypes = await store.propertyTypes()
            let propertiesLeftOut = TemplateInsertion.propertiesLeftOut(inserting: rendered, into: session.text)
            if session.viewMode == .reading {
                session.apply(TemplateInsertion.endOfNoteEdit(inserting: rendered, into: session.text, declaredTypes: declaredTypes))
                session.toggleReadingView(editingMode: defaultEditingMode)
            } else {
                let edit = TemplateInsertion.edit(inserting: rendered, into: session.text, at: session.selection, declaredTypes: declaredTypes)
                session.apply(placesCursorAtTextStart ? TemplateInsertion.placingCursorAtTextStart(edit, in: session.text) : edit)
            }
            // Another note can have opened in the tab while the calendars were read: then nothing else saves this one.
            try await saveChange(in: session)
            if !propertiesLeftOut.isEmpty { throw TemplateInsertionProblem.notePropertiesUnreadable(leftOut: propertiesLeftOut) }
        } catch { errorMessage.report(error) }
    }

    /// Opens the daily note of `date`, creating it from the daily note template first when
    /// it does not exist yet. Refused while the Daily notes settings cannot be read.
    func openDailyNote(for date: Date = .now, placement: TabPlacement = .currentTab) async {
        guard let (path, isNew) = await dailyNoteMadeIfMissing(for: date) else { return }
        await open(path, placement: placement)
        if isNew { await showInListings(path) }
    }

    /// The daily note of `date`, made from its template when there is none, and whether it was made now. Nil, with the
    /// reason shown, when it can be neither found nor made.
    func dailyNoteMadeIfMissing(for date: Date) async -> (path: VaultPath, isNew: Bool)? {
        guard let store, let settings = await currentDailyNoteSettings(of: store) else { return nil }
        do {
            let existingPath = try await existingDailyNote(for: date, settings: settings, store: store)
            if let existingPath { return (existingPath, false) }
            let path = try await store.pathInFolderAsStored(settings.notePath(for: date, language: preferences.dateNames.language))
            guard try await !store.fileExists(path) else { return (path, false) }
            let content = try await newDailyNoteContent(at: path, date: date, settings: settings, store: store)
            try await store.createDirectory(path.parent)
            do {
                _ = try await store.save(Data(content.utf8), at: path, expecting: .absent)
            } catch GraphiteError.conflict {
                return (path, false) // Made meanwhile, as when Daily Note is pressed twice: that note opens.
            }
            refreshIndex(for: [path])
            return (path, true)
        } catch {
            errorMessage.report(error)
            return nil
        }
    }

    /// What a new daily note for `date` starts with: its template rendered, with `{{events}}` filled in while the Calendar
    /// core plugin is on.
    private func newDailyNoteContent(at path: VaultPath, date: Date, settings: DailyNoteSettings, store: VaultStore) async throws -> String {
        let day = CalendarDay(date, in: personalCalendar)
        return try await DailyNoteCapture.newNoteContent(at: path, date: date, dailyNotes: settings, templates: templateSettings,
                                                         language: preferences.dateNames.language, store: store) { [weak self] rendered, path in
            await self?.fillingCalendarEvents(in: rendered, on: day, note: path) ?? rendered
        }
    }

    /// Adds `text` as a line to today's daily note without opening it, made from the daily note template when today has
    /// none (the Capture field of the Daily Notes tab), the note of the day `date`. True when the line was written;
    /// otherwise the person is told why.
    @discardableResult
    func captureIntoTodaysNote(_ text: String, on date: Date) async -> Bool {
        guard let store else { return false }
        guard preferences.isEnabled(.dailyNotes) else {
            errorMessage = "Turn on Daily Notes in Settings › Core Plugins to add to today's note."
            return false
        }
        guard let settings = await currentDailyNoteSettings(of: store) else { return false }
        let day = CalendarDay(date, in: personalCalendar)
        do {
            let existingPath = try await existingDailyNote(for: date, settings: settings, store: store)
            let expectedPath = try existingPath ?? settings.notePath(for: date, language: preferences.dateNames.language)
            // An open note takes the line in its own text: written into the file under it, its next save would find the
            // file changed, and what is typed and not saved yet would be a conflict.
            if let session = openNoteTakingChanges(at: expectedPath) {
                try await captureLine(text, at: date, into: session)
                return true
            }
            let path = try await DailyNoteCapture.append(text, to: store, date: date, dailyNotes: settings, templates: templateSettings,
                                                         language: preferences.dateNames.language, path: existingPath) { [weak self] rendered, path in
                await self?.fillingCalendarEvents(in: rendered, on: day, note: path) ?? rendered
            }
            refreshIndex(for: [path])
            await showInListings(path)
            return true
        } catch {
            errorMessage.report(error)
            return false
        }
    }

    /// The captured line at the end of an open daily note, whose cursor stays where it is.
    private func captureLine(_ text: String, at date: Date, into session: MarkdownSession) async throws {
        guard let line = DailyNoteCapture.line(for: text, at: date, timeFormat: templateSettings.timeFormat,
                                               language: preferences.dateNames.language) else { throw DailyNoteCaptureError.nothingToAdd }
        await session.checkExternalChange() // Another device can have written the day's note a moment ago.
        session.addCapturedLine(line)
        // An editor autosaves the edit like typing; a tab out of sight has none. A save refused leaves the line in the
        // note, so it is told and the line not asked for again.
        do { try await saveChange(in: session) } catch { errorMessage.report(error) }
    }

    func dailyNotesFolder(of settings: DailyNoteSettings) -> VaultPath {
        settings.folder.isEmpty ? .root : ((try? VaultPath(settings.folder)) ?? .root) // A folder no path can name: the whole vault.
    }

    /// The note `date` already has: where it would be made now, at the vault's top level, or under another name, when its
    /// name can be written in more than one way: in a language chosen earlier, or with Obsidian's abbreviation where
    /// Foundation's differs. Nil when nothing is there.
    private func existingDailyNote(for date: Date, settings: DailyNoteSettings, store: VaultStore) async throws -> VaultPath? {
        let languages = preferences.dateNames.readingLanguages
        for language in languages {
            for path in try settings.notePathsToLookFor(for: date, language: language) where try await store.fileExists(path) { return path }
        }
        guard languages != [.english] else { return nil }
        guard let index, let reader = MomentDateReader(format: settings.format, languages: languages), reader.readsNames else { return nil }
        let candidates = try await index.paths(inside: dailyNotesFolder(of: settings))
        return await Task.detached(priority: .userInitiated) {
            let calendar = Calendar(identifier: .gregorian)
            return candidates.first { path in
                settings.date(ofNoteAt: path, using: reader).map { noteDate in calendar.isDate(noteDate, inSameDayAs: date) } ?? false
            }
        }.value
    }

    /// The daily note before or after the one open, or before or after today when the open
    /// file is not a daily note, skipping days without a note, as Obsidian does.
    func openAdjacentDailyNote(forward: Bool) async {
        guard let index else { return }
        guard let settings = dailyNoteSettingsReading.settings else {
            errorMessage = unreadableSettingsMessage
            return
        }
        guard let reader = MomentDateReader(format: settings.format, languages: preferences.dateNames.readingLanguages) else {
            errorMessage = forward ? "There is no later daily note." : "There is no earlier daily note."
            return
        }
        let reference = selection.flatMap { path in settings.date(ofNoteAt: path, using: reader) } ?? Calendar(identifier: .gregorian).startOfDay(for: .now)
        let folder = dailyNotesFolder(of: settings)
        do {
            let candidates = try await index.paths(inside: folder)
            // Every path of the vault is read against the format: off the main actor, with the format prepared once.
            let adjacent = await Task.detached(priority: .userInitiated) { () -> (VaultPath, Date)? in
                let dated = candidates.compactMap { path in settings.date(ofNoteAt: path, using: reader).map { date in (path, date) } }
                return forward
                    ? dated.filter { _, date in date > reference }.min { first, second in first.1 < second.1 }
                    : dated.filter { _, date in date < reference }.max { first, second in first.1 < second.1 }
            }.value
            guard let (path, _) = adjacent else {
                errorMessage = forward ? "There is no later daily note." : "There is no earlier daily note."
                return
            }
            await open(path)
        } catch { errorMessage.report(error) }
    }

    /// Reads the Templates settings again, as after saving the first template of a vault names its Templates folder there.
    func rereadTemplateSettings() async {
        guard let store else { return }
        let reading = await Self.settingsReading { try await store.templateSettings() }
        guard store === self.store else { return } // Another vault opened meanwhile.
        templateSettingsReading = reading
    }

    /// Reads the Daily notes settings again, as after the vault's folder for new notes changed, where the daily notes go
    /// while they have no folder of their own.
    func rereadDailyNoteSettings() async {
        guard let store else { return }
        let reading = await Self.settingsReading { try await store.dailyNoteSettings() }
        guard store === self.store else { return } // Another vault opened meanwhile.
        dailyNoteSettingsReading = reading
    }

    /// The Daily notes settings as the vault has them now. Obsidian, Siri or another window may have made the folder for new
    /// notes since the vault opened, and today's note in it: with the settings read then, the day got a second note. Settings
    /// that cannot be read again stay as they were read. Nil, with the reason shown, when they never were.
    private func currentDailyNoteSettings(of store: VaultStore) async -> DailyNoteSettings? {
        guard let settingsReadBefore = dailyNoteSettingsReading.settings else {
            errorMessage = unreadableSettingsMessage
            return nil
        }
        let reading = await Self.settingsReading { try await store.dailyNoteSettings() }
        guard store === self.store else { return nil } // Another vault opened meanwhile.
        guard let settings = reading.settings else { return settingsReadBefore }
        if settings != settingsReadBefore { dailyNoteSettingsReading = reading }
        return settings
    }

    /// - Parameters:
    ///   - vaultStore: Of the vault the settings were typed for, which may have been left since.
    ///   - previous: What the change was made to, so that only the change is written over what another device wrote meanwhile.
    func updateTemplateSettings(_ settings: TemplateSettings, in vaultStore: VaultStore, changedFrom previous: TemplateSettings) async {
        guard vaultStore !== store || settings != templateSettings else { return }
        // Until the file is read the page shows Obsidian's defaults, which would be written over the vault's own settings.
        guard vaultStore !== store || templateSettingsReading.settings != nil else { return errorMessage = unreadableSettingsMessage }
        do {
            try await vaultStore.saveTemplateSettings(settings, changedFrom: previous)
            if vaultStore === store { await rereadTemplateSettings() }
        } catch { errorMessage.report(error) }
    }

    /// As `updateTemplateSettings(_:in:changedFrom:)`.
    func updateDailyNoteSettings(_ settings: DailyNoteSettings, in vaultStore: VaultStore, changedFrom previous: DailyNoteSettings) async {
        guard vaultStore !== store || settings != dailyNoteSettings else { return }
        // As for the Templates settings.
        guard vaultStore !== store || dailyNoteSettingsReading.settings != nil else { return errorMessage = unreadableSettingsMessage }
        do {
            try await vaultStore.saveDailyNoteSettings(settings, changedFrom: previous)
            // Read again: the folder typed is spelled as the vault has it.
            if vaultStore === store { await rereadDailyNoteSettings() }
        } catch { errorMessage.report(error) }
    }
}

extension MarkdownSession {
    /// Adds a captured line at the end of the note; the cursor stays where it is.
    func addCapturedLine(_ line: String) {
        let (noteText, _) = insertionTarget(for: nil)
        let addedText = (DailyNoteCapture.text(appending: line, to: noteText as String) as NSString).substring(from: noteText.length)
        apply(MarkdownTextEdit(range: NSRange(location: (text as NSString).length, length: 0), replacement: addedText, selectionAfter: selection))
    }
}

extension TemplateInsertion {
    /// The template inserted at the note's end, after a line break when the note's last line has text.
    static func endOfNoteEdit(inserting renderedTemplate: String, into text: String, declaredTypes: [String: PropertyType]) -> MarkdownTextEdit {
        let end = NSRange(location: (text as NSString).length, length: 0)
        let startsALine = text.isEmpty || NoteLineBreaks.endsWithLineBreak(text)
        return edit(inserting: renderedTemplate, into: text, at: end, declaredTypes: declaredTypes,
                    bodyPrefix: startsALine ? "" : NoteLineBreaks.lineBreak(in: text, adding: renderedTemplate))
    }
}
