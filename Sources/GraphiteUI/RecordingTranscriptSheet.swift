/**
 * File: RecordingTranscriptSheet.swift
 * ------------------------------------
 * Layer: UI
 * Description: The Transcribe Recording sheet, and the card that shows a transcript being written.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Chooses the language of a recording and starts its transcript.
struct RecordingTranscriptSheet: View {
    @State var setup: RecordingTranscriptSetup
    let start: @MainActor (RecordingTranscripts.Request) -> Void
    let openNote: @MainActor (VaultPath) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                if let earlierTranscript = setup.earlierTranscript { earlierTranscriptSection(earlierTranscript) }
            }
            .formStyle(.grouped)
            .navigationTitle("Transcribe Recording")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(setup.request?.downloadsModel == true ? "Download and Transcribe" : "Transcribe") {
                        guard let request = setup.request else { return }
                        dismiss()
                        start(request)
                    }
                    .disabled(setup.request == nil)
                }
            }
        }
        .sheetMinimumSize(width: 440, height: 340)
        .task { await setup.load() }
        .task(id: setup.language) { await setup.readReadiness() }
    }

    private var languageSection: some View {
        Section {
            LabeledContent("Recording", value: setup.recording.name)
            if let languages = setup.languages {
                Picker("Language", selection: $setup.language) {
                    if setup.language == nil { Text("None").tag(String?.none) }
                    ForEach(languages, id: \.self) { language in
                        Text(RecordingTranscriptWording.languageName(language)).tag(String?.some(language))
                    }
                }
                .disabled(languages.isEmpty)
            } else {
                LabeledContent("Language") { ProgressView().controlSize(.small) }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let problem = setup.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                } else if let language = setup.language, setup.request?.downloadsModel == true {
                    Text(RecordingTranscriptWording.modelOffer(language: language))
                }
                Text("The recording is transcribed on this device, into a note beside it. Choose the language spoken in it.")
            }
            .explanatoryFooterText()
        }
    }

    private func earlierTranscriptSection(_ note: VaultPath) -> some View {
        Section {
            Button("Open “\(note.name)”", systemImage: "doc.text") {
                dismiss()
                openNote(note)
            }
            .frame(minHeight: GraphiteChrome.minimumTarget)
        } header: {
            Text("Earlier Transcript")
        } footer: {
            Text("It stays as it is. A new transcript gets another name.").explanatoryFooterText()
        }
    }
}

/// A transcript over the document area: its progress with Cancel, the offer of a speech model, or how it ended.
struct RecordingTranscriptCard: View {
    let transcripts: RecordingTranscripts
    let transcript: RecordingTranscripts.Transcript
    let openNote: @MainActor (VaultPath) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(RecordingTranscriptWording.title(of: transcript.stage)).font(.callout.weight(.semibold))
                progress
                Text(RecordingTranscriptWording.detail(of: transcript, waitingCount: transcripts.waiting.count))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(transcript.stage.isWorking ? 1 : 5).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            buttons.frame(minHeight: GraphiteChrome.minimumTarget)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: 520)
        .padding(16)
        .accessibilityElement(children: .contain)
        // A change of stage resizes the card and cross-fades its buttons; the progress within a stage is left alone.
        .animation(GraphiteMotion.animation(for: .control), value: transcript.stage.kind)
        .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: transcript.stage.kind) { _, kind in kind == .saved }
    }

    @ViewBuilder private var progress: some View {
        switch transcript.stage {
        case .preparing: ProgressView().progressViewStyle(.linear)
        case .downloading(let part), .transcribing(let part): ProgressView(value: part)
        case .needsModel, .saved, .failed: EmptyView()
        }
    }

    @ViewBuilder private var buttons: some View {
        switch transcript.stage {
        case .preparing, .downloading, .transcribing:
            Button("Cancel") { transcripts.cancelOrDismiss() }
        case .needsModel:
            Button("Download") { transcripts.downloadModelAndTranscribe() }
            Button("Not Now") { transcripts.cancelOrDismiss() }
        case .saved(let note):
            Button("Open") {
                transcripts.dismissSaved()
                openNote(note)
            }
            dismissButton
        case .failed:
            Button("Try Again") { transcripts.tryAgain() }
            dismissButton
        }
    }

    private var dismissButton: some View {
        Button("Dismiss", systemImage: "xmark") { transcripts.cancelOrDismiss() }
            .help("Dismiss")
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .tint(.secondary)
            .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
    }
}

/// The card of the window's transcript being written, or just written (`WindowActivityCards`).
struct RecordingTranscriptCardOfWindow: View {
    /// Nil while the Recording Transcripts core plugin is off.
    let transcripts: RecordingTranscripts?
    let openNote: @MainActor (VaultPath) -> Void

    var isShown: Bool { transcripts?.current != nil }

    var body: some View {
        if let transcripts, let transcript = transcripts.current {
            RecordingTranscriptCard(transcripts: transcripts, transcript: transcript, openNote: openNote)
                .transition(GraphiteMotion.slide(from: .top).combined(with: .opacity))
        }
    }
}

/// Shows the Transcribe Recording sheet for the recording chosen in a player's menu.
struct RecordingTranscriptPresentation: ViewModifier {
    /// Nil while the Recording Transcripts core plugin is off.
    let transcripts: RecordingTranscripts?
    let accentColor: Color
    let makeSetup: @MainActor (VaultPath) -> RecordingTranscriptSetup?
    let openNote: @MainActor (VaultPath) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { transcripts?.choosingRecording }, set: { recording in transcripts?.choosingRecording = recording })) { recording in
                if let transcripts, let setup = makeSetup(recording) {
                    RecordingTranscriptSheet(setup: setup, start: transcripts.transcribe, openNote: openNote)
                        .tint(accentColor)
                        .closesSheetWithCommandW()
                }
            }
    }
}
