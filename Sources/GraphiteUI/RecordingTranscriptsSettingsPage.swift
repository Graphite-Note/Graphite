/**
 * File: RecordingTranscriptsSettingsPage.swift
 * --------------------------------------------
 * Layer: UI
 * Description: Settings › Recording Transcripts: whether a transcript follows each recording, and the language spoken in them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteApple
import GraphiteCore

struct RecordingTranscriptsSettingsPage: View {
    @Bindable var preferences: RecordingTranscriptPreferences
    let transcriber: any RecordingTranscribing
    /// The languages the device can transcribe; nil while they are read.
    @State private var languages: [String]?

    var body: some View {
        Form {
            Section {
                Toggle("Transcribe After Stop", isOn: $preferences.transcribesAfterStop)
            } footer: {
                Text("Writes a transcript beside each recording once you stop it. Any recording can also be transcribed from its menu, "
                     + "with Transcribe Recording.")
                    .formFooterAlignment()
            }
            Section {
                Picker("Language", selection: $preferences.language) {
                    Text("This Device's (\(RecordingTranscriptWording.languageName(preferences.deviceLanguage)))").tag(String?.none)
                    ForEach(listedLanguages, id: \.self) { language in
                        Text(RecordingTranscriptWording.languageName(language)).tag(String?.some(language))
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let problem { Label(problem, systemImage: "exclamationmark.triangle") }
                    Text("The language spoken in the recordings. Recordings are transcribed on this device and are not sent anywhere. A language "
                         + "whose speech model is missing is offered for download when a transcript needs it.")
                }
                .formFooterAlignment()
            }
        }
        .formStyle(.grouped)
        .navigationTitle(CorePlugin.recordingTranscripts.title)
        .task {
            let available = await transcriber.languages()
            languages = available
        }
    }

    /// The chosen language stays listed while the device's list is read, and when the device no longer knows it.
    private var listedLanguages: [String] {
        Set((languages ?? []) + [preferences.language].compactMap(\.self)).sorted { first, second in
            RecordingTranscriptWording.languageName(first).localizedStandardCompare(RecordingTranscriptWording.languageName(second)) == .orderedAscending
        }
    }

    private var problem: String? {
        guard let languages else { return nil }
        if languages.isEmpty { return RecordingTranscriptWording.message(for: .transcriptionUnavailable) }
        guard SpokenLanguageChoice.closest(to: preferences.wantedLanguage, among: languages) == nil else { return nil }
        return "This device can't transcribe \(RecordingTranscriptWording.languageName(preferences.wantedLanguage)). Choose another language."
    }
}
