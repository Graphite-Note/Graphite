/**
 * File: TodaysNoteShortcut.swift
 * ------------------------------
 * Layer: UI
 * Description: Adds a line to today's daily note of the vault last opened, for a shortcut that runs without Graphite's
 *              windows (Action Button, Lock Screen control, Siri): it opens the vault's folder, reads the Daily Notes
 *              settings and writes, and starts nothing else.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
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
        /// The vault's folder could not be reached (Graphite's iCloud Drive folder without iCloud, a folder moved or
        /// deleted), with the reason the folder access gives.
        case vaultUnreachable(reason: String)
        /// The note changed while the line was being added, again after it was read once more; nothing was added.
        case noteChangedMeanwhile
        /// The vault or the note could not be opened or written; nothing was added.
        case notAdded

        public var message: String {
            switch self {
            case .noVault: "Open a vault in Graphite first, then try again."
            case .dailyNotesTurnedOff: "Turn on Daily Notes in Graphite's Settings › Core Plugins to add to today's note."
            case .refused(let reason), .vaultUnreachable(let reason): reason
            case .noteChangedMeanwhile: "Today's note changed while Graphite was adding to it, so nothing was added. Try again."
            case .notAdded: "Graphite could not add to today's note. Open the vault in Graphite once, then try again."
            }
        }
    }

    /// What was written, for the shortcut's answer.
    public struct Outcome: Equatable, Sendable {
        public let vaultName: String
        public let noteName: String
        /// False when the line is only in the text of the note that is open in Graphite, which could not be saved.
        var isSaved = true

        /// What the shortcut answers once the line is written: the text added, the note and the vault, so a person who
        /// ran it from the Action Button or the Lock Screen sees what went where without opening Graphite. A text of
        /// several lines is named by its first.
        public func confirmation(adding text: String) -> String {
            let firstLine = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).first ?? ""
            let answer = "Added “\(firstLine)” to \(noteName) in \(vaultName)."
            return isSaved ? answer : answer + " Graphite could not save the note yet. Open it to see why."
        }
    }

    /// `add(_:defaults:openNotes:date:)` in the vault and with the settings the windows of the process use.
    @MainActor @discardableResult
    public static func add(_ text: String, in processServices: ProcessServices, date: Date) async throws -> Outcome {
        try await add(text, defaults: processServices.defaults, openNotes: processServices.openNotes, date: date)
    }

    /// Adds `text` as a line to the daily note of the day `date` in the vault Graphite had open last, made from the daily
    /// note template when the day has no note yet. The note is not opened. It starts on the main actor, where the
    /// preferences are read, and the folder's reading and writing run off it.
    /// - Parameter openNotes: The notes the windows have open. An open note takes the line in its own text: written into the
    ///   file under it, words typed and not saved yet would be a conflict.
    @MainActor @discardableResult
    static func add(_ text: String, defaults: UserDefaults, openNotes: OpenNoteFiles, date: Date) async throws -> Outcome {
        guard CorePluginSwitches(storedIn: defaults).isEnabled(.dailyNotes) else { throw Failure.dailyNotesTurnedOff }
        guard let vault = mostRecentlyOpenedVault(in: defaults) else { throw Failure.noVault }
        let languages = DateNamePreferences(defaults: defaults).readingLanguages
        do {
            // Held until the line is written: it keeps the vault's folder readable.
            let folderAccess = try await accessFolder(of: vault)
            let store = VaultStore(root: folderAccess.root)
            let dailyNotes = try await store.dailyNoteSettings()
            let templates = try await store.templateSettings()
            let path = try await existingNote(for: date, dailyNotes: dailyNotes, languages: languages, store: store)
            let openSessions = try path.map { path in openNotes.sessions(ofFile: OpenNoteFiles.key(for: try path.url(in: folderAccess.root))) } ?? []
            // Another device can have changed the file while Graphite was in the background: the line goes under its text.
            for note in openSessions { await note.checkExternalChange() }
            if let path, let openNote = openSessions.first(where: { note in !note.hasExternalConflict }) {
                guard let line = DailyNoteCapture.line(for: text, at: date, timeFormat: templates.timeFormat, language: languages.first ?? .english)
                else { throw DailyNoteCaptureError.nothingToAdd }
                openNote.addCapturedLine(line)
                // A save refused leaves the line in the open note: asked for again, it would be there twice.
                let isSaved: Bool
                do { try await openNote.save(); isSaved = true } catch { isSaved = false } // The note says why.
                return Outcome(vaultName: vault.name, noteName: path.stem, isSaved: isSaved)
            }
            let notePath = try await DailyNoteCapture.append(text, to: store, date: date, dailyNotes: dailyNotes, templates: templates,
                                                             language: languages.first ?? .english, path: path)
            withExtendedLifetime(folderAccess) {}
            return Outcome(vaultName: vault.name, noteName: notePath.stem)
        } catch let failure as Failure {
            throw failure
        } catch let refusal as DailyNoteCaptureError {
            throw Failure.refused(reason: refusal.errorDescription ?? Failure.notAdded.message)
        } catch GraphiteError.conflict {
            throw Failure.noteChangedMeanwhile
        } catch {
            throw Failure.notAdded
        }
    }

    /// Access to the vault's folder. A folder that cannot be reached says why, in the folder access's own words where it
    /// has them (iCloud Drive off or signed out, a folder of Graphite's moved or deleted), else by the vault's name (a
    /// picked folder whose bookmark no longer resolves). Seen in the simulator on 2026-12-04: an iCloud Drive vault without
    /// an iCloud account was answered with "Open the vault in Graphite once", which opening it does not mend.
    private static func accessFolder(of vault: KnownVault) async throws -> FolderAccess {
        do {
            return try await VaultLocator.accessInBackground(vault.location).access
        } catch let unreachable as GraphiteError {
            throw Failure.vaultUnreachable(reason: unreachable.errorDescription ?? Failure.notAdded.message)
        } catch {
            throw Failure.vaultUnreachable(reason: "Graphite can't find the vault “\(vault.name)”. It may have been moved, renamed or deleted. "
                                               + "Open it in Graphite, then try again.")
        }
    }

    /// The vault opened most recently of the list the windows saved (`VaultLibrary`, which passes over an entry this build
    /// cannot decode), or nil when none was saved.
    @MainActor
    static func mostRecentlyOpenedVault(in defaults: UserDefaults) -> KnownVault? {
        VaultLibrary(defaults: defaults).vaults.max { first, second in first.lastOpenedDate < second.lastOpenedDate }
    }

    /// The note the day already has, also under another language's name (a language chosen earlier) or at the vault's top
    /// level, so the line goes into it rather than into a second note; nil when none is there, and then the chosen
    /// language names the note.
    private static func existingNote(for date: Date, dailyNotes: DailyNoteSettings, languages: [MomentDateLanguage],
                                     store: VaultStore) async throws -> VaultPath? {
        for language in languages {
            for path in try dailyNotes.notePathsToLookFor(for: date, language: language) where try await store.fileExists(path) { return path }
        }
        return nil
    }
}
