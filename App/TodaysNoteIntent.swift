/**
 * File: TodaysNoteIntent.swift
 * ----------------------------
 * Layer: App
 * Description: The Add to Today's Note shortcut: a line of text goes to the end of today's daily note without Graphite's
 *              windows opening. It is an App Shortcut, so it is on the Action Button, the Lock Screen's controls, Spotlight
 *              and Siri's phrases without the person making it in Shortcuts first.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import AppIntents
import GraphiteUI

/// Why the shortcut did not add the line, in words the system shows. Only an error that can say what it is shows its message.
struct AddToTodaysNoteError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// Adds the text it is given to today's daily note of the vault Graphite had open last, in the folder, name format and
/// template of the Daily Notes core plugin, and does not open the note. It runs in the background: nothing of Graphite's
/// interface starts, and nothing is read until the shortcut runs.
struct AddToTodaysNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Today's Note"
    static let description = IntentDescription("Adds a line of text to the end of today's daily note without opening Graphite.",
                                               categoryName: "Notes")
    static var supportedModes: IntentModes { .background }

    /// What Graphite's windows share, with the notes they have open; the app gives it at launch.
    @Dependency private var processServices: ProcessServices

    @Parameter(title: "Text", requestValueDialog: "What do you want to add to today's note?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to today's note")
    }

    init() {}

    init(text: String) {
        self.text = text
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Everything the person can still be asked for comes first: the write is the last thing, so a restart of perform()
        // never writes twice.
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw $text.needsValueError("What do you want to add to today's note?")
        }
        do {
            // The hop to the main actor is explicit: perform() itself is not isolated, and `add` reads the preferences there.
            let outcome = try await TodaysNoteShortcut.add(text, in: processServices, date: .now)
            return .result(dialog: "\(outcome.confirmation(adding: text))")
        } catch let failure as TodaysNoteShortcut.Failure {
            throw AddToTodaysNoteError(message: failure.message)
        }
    }
}

/// The shortcut's phrases and tile. Each phrase names the app, as Siri requires.
struct GraphiteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToTodaysNoteIntent(),
            phrases: [
                "Add to today's note in \(.applicationName)",
                "Capture in \(.applicationName)",
            ],
            shortTitle: "Add to Today's Note",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: AskVaultIntent(),
            phrases: [
                "Ask \(.applicationName)",
                "Ask \(.applicationName) a question",
                "Ask my notes in \(.applicationName)",
            ],
            shortTitle: "Ask Graphite",
            systemImageName: "questionmark.bubble"
        )
        AppShortcut(
            intent: StartRecordingNoteIntent(),
            phrases: [
                "Start recording in \(.applicationName)",
                "Start a recording in \(.applicationName)",
            ],
            shortTitle: "Start Recording",
            systemImageName: "record.circle"
        )
        AppShortcut(
            intent: StopRecordingIntent(),
            phrases: [
                "Stop recording in \(.applicationName)",
                "Stop the recording in \(.applicationName)",
            ],
            shortTitle: "Stop Recording",
            systemImageName: "stop.circle"
        )
    }
}
