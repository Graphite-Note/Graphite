/**
 * File: RecordingIntents.swift
 * ----------------------------
 * Layer: App
 * Description: The Start Recording and Stop Recording shortcuts, for Siri, Shortcuts, Spotlight and the Action Button.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AppIntents
import GraphiteUI

/// Why the shortcut did nothing, in words the system shows and Siri says.
struct RecordingIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// Makes a note in the vault opened last and records in it, with Graphite in front and the recording's controls in view.
///
/// It is not an `AudioRecordingIntent`: on the iPhone and the iPad that promises a Live Activity for as long as the recording
/// runs, without which the system stops it, and Graphite has none. That protocol is for recording without the app in front;
/// this intent brings Graphite to the front first, where it records as it does from its own button.
struct StartRecordingNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Recording"
    static let description = IntentDescription("Makes a note in Graphite and starts recording in it.", categoryName: "Recordings")
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Name", description: "The new note's name. Without one it is named as any new note.")
    var name: String?

    @Parameter(title: "Existing Note", description: "The name or path of a note to record in, instead of a new one.")
    var note: String?

    @Parameter(title: "File Beside", description: "The name or path of a file to open beside the note.")
    var file: String?

    @Dependency private var shortcuts: RecordingShortcuts

    static var parameterSummary: some ParameterSummary {
        Summary("Start recording in a note named \(\.$name)") {
            \.$note
            \.$file
        }
    }

    func perform() async throws -> some IntentResult {
        do {
            try await shortcuts.start(name: name, note: note, file: file)
            // No dialog: Siri would say it over the start of the recording.
            return .result()
        } catch let failure as RecordingShortcutFailure {
            throw RecordingIntentError(message: failure.message)
        }
    }
}

/// Stops the recording and saves it into the vault. Graphite stays where it is: a recording keeps it running in the
/// background.
struct StopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Recording"
    static let description = IntentDescription("Stops the recording in Graphite and saves it into the vault.", categoryName: "Recordings")
    static var supportedModes: IntentModes { .background }

    @Dependency private var shortcuts: RecordingShortcuts

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            let fileName = try await shortcuts.stop()
            return .result(dialog: "Saved “\(fileName)”.")
        } catch let failure as RecordingShortcutFailure {
            throw RecordingIntentError(message: failure.message)
        }
    }
}
