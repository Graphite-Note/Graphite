/**
 * File: TodaysNoteShortcut.swift
 * ------------------------------
 * Layer: UI
 * Description: Adds a line to today's daily note of the vault last opened, for a shortcut that runs without Graphite's
 *              windows (Action Button, Lock Screen control, Siri): it opens the vault's folder, reads the Daily Notes
 *              settings and writes, and starts nothing else.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// What the Add to Today's Note shortcut does. The device's vault list and preferences are read where the windows keep them
/// (`UserDefaults.standard`), so a shortcut run while Graphite is closed finds the same vault and settings; nothing is read
/// until the shortcut runs.
public enum TodaysNoteShortcut {
    /// Why a line could not be added, in words a shortcut can show.
    public enum Failure: Error, Equatable, Sendable {
        case noVault
        case dailyNotesTurnedOff
        /// The line was refused, with the reason the note's own wording gives.
        case refused(reason: String)
        /// The vault or the note could not be opened or written; nothing was added.
        case notAdded

        public var message: String {
            switch self {
            case .noVault: "Open a vault in Graphite first, then try again."
            case .dailyNotesTurnedOff: "Turn on Daily Notes in Graphite's Settings › Core Plugins to add to today's note."
            case .refused(let reason): reason
            case .notAdded: "Graphite could not add to today's note. Open the vault in Graphite once, then try again."
            }
        }
    }

    /// What was written, for the shortcut's answer.
    public struct Outcome: Equatable, Sendable {
        public let vaultName: String
        public let noteName: String
    }

    /// Adds `text` as a line to the daily note of the day `date` in the vault Graphite had open last, made from the daily
    /// note template when the day has no note yet. The note is not opened. It starts on the main actor, where the
    /// preferences are read, and the folder's reading and writing run off it.
    @MainActor @discardableResult
    public static func add(_ text: String, defaults: UserDefaults = .standard, date: Date) async throws -> Outcome {
        guard CorePluginSwitches(storedIn: defaults).isEnabled(.dailyNotes) else { throw Failure.dailyNotesTurnedOff }
        guard let vault = mostRecentlyOpenedVault(in: defaults) else { throw Failure.noVault }
        let languages = DateNamePreferences(defaults: defaults).readingLanguages
        do {
            // Held until the line is written: it keeps the vault's folder readable.
            let (folderAccess, _) = try await VaultLocator.accessInBackground(vault.location)
            let store = VaultStore(root: folderAccess.root)
            let dailyNotes = try await store.dailyNoteSettings()
            let templates = try await store.templateSettings()
            let path = try await existingNote(for: date, dailyNotes: dailyNotes, languages: languages, store: store)
            let notePath = try await DailyNoteCapture.append(text, to: store, date: date, dailyNotes: dailyNotes, templates: templates,
                                                             language: languages.first ?? .english, path: path)
            withExtendedLifetime(folderAccess) {}
            return Outcome(vaultName: vault.name, noteName: notePath.stem)
        } catch let failure as Failure {
            throw failure
        } catch let refusal as DailyNoteCaptureError {
            throw Failure.refused(reason: refusal.errorDescription ?? Failure.notAdded.message)
        } catch {
            throw Failure.notAdded
        }
    }

    /// The vault opened most recently of the list the windows saved (`VaultLibrary`, which passes over an entry this build
    /// cannot decode), or nil when none was saved.
    @MainActor
    static func mostRecentlyOpenedVault(in defaults: UserDefaults) -> KnownVault? {
        VaultLibrary(defaults: defaults).vaults.max { first, second in first.lastOpenedDate < second.lastOpenedDate }
    }

    /// The note the day already has under another language's name (a language chosen earlier), so the line goes into it
    /// rather than into a second note; nil when none is there, and then the chosen language names the note.
    private static func existingNote(for date: Date, dailyNotes: DailyNoteSettings, languages: [MomentDateLanguage],
                                     store: VaultStore) async throws -> VaultPath? {
        guard let chosen = languages.first, try await !store.fileExists(dailyNotes.notePath(for: date, language: chosen)) else { return nil }
        for language in languages.dropFirst() {
            let path = try dailyNotes.notePath(for: date, language: language)
            if try await store.fileExists(path) { return path }
        }
        return nil
    }
}
