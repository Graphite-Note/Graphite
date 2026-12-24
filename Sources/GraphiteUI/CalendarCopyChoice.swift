/**
 * File: CalendarCopyChoice.swift
 * ------------------------------
 * Layer: UI
 * Description: The base and calendar view chosen in Settings › Calendar Copy: read when the page opens, and saved so
 *              that of quick choices the last one stays, whichever base is read first.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation
import Observation
import GraphiteCore

/// The choice of Settings › Calendar Copy. A base is read for its calendar views before it is saved, which takes a
/// moment (longer for one still in iCloud): a choice made meanwhile replaces the one before, whose answer is dropped.
/// It outlives the page (`WorkspaceModel.calendarCopyChoice()`), which may close before the answer comes and open again.
@MainActor @Observable
final class CalendarCopyChoice {
    /// The vault's saved choice, which the page shows.
    private(set) var settings = CalendarCopySettings()
    private(set) var baseFiles: [VaultPath] = []
    /// The calendar views of the base in `settings`; they change together, so a view is never saved with another base.
    private(set) var viewNames: [String] = []
    private(set) var saveError: String?
    @ObservationIgnored let actions: CalendarCopySettingsActions
    /// How many choices were made; an answer that belongs to an earlier one is dropped.
    @ObservationIgnored private var choiceCount = 0
    /// How many choices were saved: settings read before a save say nothing after it.
    @ObservationIgnored private var saveCount = 0
    /// The last save, which the next one waits for.
    @ObservationIgnored private var lastSave: Task<Void, Never>?

    init(actions: CalendarCopySettingsActions) {
        self.actions = actions
    }

    /// Reads the vault's choice, its bases and the views of the chosen one, as the page opens.
    func load() async {
        await lastSave?.value // The page may come back while its last choice is being saved.
        let formerSaveCount = saveCount
        let savedSettings = await actions.settings()
        if saveCount == formerSaveCount, let savedSettings, savedSettings != settings {
            if savedSettings.basePath != settings.basePath { viewNames = [] }
            settings = savedSettings
        }
        var foundFiles = await actions.baseFiles()
        if let basePath = settings.basePath, !foundFiles.contains(basePath) { foundFiles.insert(basePath, at: 0) }
        baseFiles = foundFiles
        guard let basePath = settings.basePath else { return }
        let foundNames = await actions.calendarViewNames(basePath)
        // A choice made meanwhile that was saved brought its own views; one that failed left this base.
        if settings.basePath == basePath { viewNames = foundNames }
    }

    /// Chooses the base at `path` with its first calendar view, or no base.
    func chooseBase(_ path: VaultPath?) async {
        guard !baseFiles.isEmpty else { return } // Not read yet, or no base to choose: "None" is all the page offers.
        choiceCount += 1
        let choice = choiceCount
        var foundNames: [String] = []
        if let path { foundNames = await actions.calendarViewNames(path) }
        await save(CalendarCopySettings(basePath: path, viewName: foundNames.first ?? ""), viewNames: foundNames, choice: choice)
    }

    /// Chooses another calendar view of the base shown. The base is taken at once, not when the save begins: the page may
    /// show another by then, saved a moment before.
    @discardableResult
    func chooseView(_ name: String) -> Task<Void, Never> {
        choiceCount += 1
        let choice = choiceCount
        let chosenSettings = CalendarCopySettings(basePath: settings.basePath, viewName: name)
        let shownViewNames = viewNames
        return Task { await save(chosenSettings, viewNames: shownViewNames, choice: choice) }
    }

    /// Saves a choice and copies it, after the save before it and unless another choice was made meanwhile.
    private func save(_ newSettings: CalendarCopySettings, viewNames newViewNames: [String], choice: Int) async {
        let previousSave = lastSave
        let save = Task {
            await previousSave?.value
            guard choice == choiceCount else { return }
            let isUnchanged = newSettings == settings
            saveError = isUnchanged ? nil : await actions.saveSettings(newSettings)
            guard saveError == nil else { return }
            saveCount += 1
            settings = newSettings
            viewNames = newViewNames
            if !isUnchanged, newSettings.isChosen { actions.copyNow() }
        }
        lastSave = save
        await save.value
    }
}
