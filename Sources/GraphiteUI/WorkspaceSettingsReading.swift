/**
 * File: WorkspaceSettingsReading.swift
 * ------------------------------------
 * Layer: UI
 * Description: Reads the open vault's settings files side by side: first those the note in front is drawn by, which it
 *              waits for a moment, and with them those it does not need.
 *
 * Authors: Bahey Shalash
 * Version: 0.61
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

/// A reading of the open vault's settings files under way.
struct VaultSettingsReadingUnderWay {
    /// The fonts, colors and editor settings a note is drawn by.
    let forDocuments: Task<Void, Never>
    /// Every settings file, `forDocuments` among them.
    let ofEveryFile: Task<Void, Never>
}

/// Each file is read on its own, and one that cannot be read replaces what the last vault's file said: its settings are
/// never used in this vault. Another vault may open while a file is read, and has its own.
extension WorkspaceModel {
    func reloadVaultSettings() async {
        await startReadingVaultSettings().ofEveryFile.value
    }

    /// Starts reading every settings file at once. Read one after another, the templates, daily notes, shortcuts and
    /// bookmarks used up the time the first note waits for its fonts (`settingsWaitBeforeFirstNote`).
    func startReadingVaultSettings() -> VaultSettingsReadingUnderWay {
        let store = store
        // Asked before any file is read, so that a change made while they are read is read again.
        let revisionTaking = Task { await rememberSettingsFilesRevision(of: store) }
        let forDocuments = Task {
            _ = await revisionTaking.value
            await reloadSettingsForDocuments(from: store)
        }
        let ofEveryFile = Task {
            let changesPropertySettings = await revisionTaking.value
            await reloadSettingsBesideDocuments(from: store, changesPropertySettings: changesPropertySettings)
            await forDocuments.value
        }
        return VaultSettingsReadingUnderWay(forDocuments: forDocuments, ofEveryFile: ofEveryFile)
    }

    /// - Returns: Whether the properties' types, choices or sets changed since the last reading. The first one of a vault
    ///   answers no: what shows them reads them itself.
    private func rememberSettingsFilesRevision(of store: VaultStore?) async -> Bool {
        guard let store else { return false }
        let filesRevision = await store.settingsFilesRevision()
        guard store === self.store else { return false }
        settingsFilesRevisionAtLastReading = filesRevision
        settingsReadingCount += 1
        let propertyFilesRevision = filesRevision.filter { file in VaultStore.propertySettingsFilePaths.contains(file.key) }
        defer { propertyFilesRevisionAtLastReading = propertyFilesRevision }
        return propertyFilesRevisionAtLastReading.map { earlierRevision in earlierRevision != propertyFilesRevision } ?? false
    }

    private func reloadSettingsForDocuments(from store: VaultStore?) async {
        guard let store, store === self.store else { return }
        async let appearanceReading: Void = appearance.reload()
        async let applicationSettingsReading: Void = reloadApplicationSettings(from: store)
        _ = await (appearanceReading, applicationSettingsReading)
    }

    private func reloadSettingsBesideDocuments(from store: VaultStore?, changesPropertySettings: Bool) async {
        guard let store, store === self.store else { return }
        async let templateReading: Void = reloadTemplateAndDailyNoteSettings(from: store)
        async let shortcutReading: Void = reloadKeyboardShortcuts(from: store)
        async let bookmarkReading: Void = reloadBookmarks()
        async let mediaReading: Void = reloadMediaSettings(from: store)
        if changesPropertySettings { await readPropertySettingsAgain() }
        _ = await (templateReading, shortcutReading, bookmarkReading, mediaReading)
    }

    /// Each shows as soon as it is read: kept until the other file was read as well, it replaced what was changed in
    /// Settings meanwhile.
    private func reloadTemplateAndDailyNoteSettings(from store: VaultStore) async {
        async let templateReading: Void = rereadTemplateSettings()
        async let dailyNoteReading: Void = rereadDailyNoteSettings()
        _ = await (templateReading, dailyNoteReading)
        guard store === self.store else { return }
        reportSettingsProblem(.templatesOrDailyNotes, message: unreadableSettingsMessage)
    }

    /// What the vault's settings folder names follows a renamed or moved folder or note: bookmarks, the looks given to
    /// folders, the stickers folder, and settings such as the daily notes' folder and template.
    func followMoveInSettings(from oldPath: VaultPath, to newPath: VaultPath) {
        followMoveInBookmarks(from: oldPath, to: newPath)
        followMoveInFolderStyles(from: oldPath, to: newPath)
        guard let store else { return }
        if let currentVaultIdentifier {
            preferences.stickers.followMove(from: oldPath, to: newPath, inVault: currentVaultIdentifier) { folder in
                (try? folder.url(in: store.root)).map { location in FileManager.default.fileExists(atPath: location.path) } == true // No such place: free.
            }
        }
        Task {
            do {
                guard try await store.followMoveInSettings(from: oldPath, to: newPath), store === self.store else { return }
                await reloadVaultSettings()
            } catch { errorMessage.report(error) }
        }
    }

    /// This window wrote a settings file. macOS's report of it, the only word the vault's other windows had, now and then
    /// never comes: they kept the setting as it was until they came to the front. One that comes as well is taken with this.
    func tellOtherWindows(ofSettingsFileWrittenAt location: URL) {
        guard let currentVaultIdentifier else { return }
        for window in processServices.openWindows.all where window !== openWindow && window.openVaultIdentifier() == currentVaultIdentifier {
            window.settingsFileWasWritten(location)
        }
    }

    /// Obsidian's own settings (`.obsidian/app.json`).
    func reloadApplicationSettings(from store: VaultStore) async {
        do {
            // On the phone "Automatically update internal links" is on while the vault's file does not say (nothing is written).
            let settings = try await store.settings(updatesLinksWhenKeyIsAbsent: SettingsDevice.current == .phone)
            guard store === self.store else { return }
            let sortOrderChanged = settings.fileSortOrder != vaultSettings.fileSortOrder
            vaultSettings = settings
            // While a vault opens the root is listed next, in this order.
            if sortOrderChanged, listings.hasListedRoot { await listings.listAgain() }
            reportSettingsProblem(.obsidianAppSettings, message: nil)
        } catch {
            guard store === self.store else { return }
            reportSettingsProblem(.obsidianAppSettings, message: "Graphite could not read the Obsidian settings in this vault. " + error.localizedDescription)
        }
    }
}
