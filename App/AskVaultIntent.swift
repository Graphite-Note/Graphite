/**
 * File: AskVaultIntent.swift
 * --------------------------
 * Layer: App
 * Description: The Ask Graphite shortcut: a question is answered from the notes of the vault opened last, by voice and without
 *              Graphite's windows, with the notes the answer is from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import AppIntents
import GraphiteUI
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Why the shortcut gave no answer, in words the system shows and says.
struct AskVaultError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// Answers a question from the notes, on the device. A phrase cannot hold the question itself, so the system asks for it.
/// It needs the device unlocked: an answer is what a private note says.
struct AskVaultIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Graphite"
    static let description = IntentDescription("Answers a question from your notes and names the notes the answer is from.", categoryName: "Notes")
    static var supportedModes: IntentModes { .background }
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    /// What Graphite's windows share, with the indexes they have open; the app gives it at launch.
    @Dependency private var processServices: ProcessServices

    @Parameter(title: "Question", requestValueDialog: "What do you want to know?")
    var question: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask Graphite \(\.$question)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw $question.needsValueError("What do you want to know?")
        }
        do {
            let outcome = try await AskGraphiteShortcut.answer(question, in: processServices)
            return .result(value: outcome.spokenAnswer, dialog: "\(outcome.spokenAnswer)", view: AnswerSourcesSnippet(sources: outcome.sources))
        } catch let failure as AskGraphiteShortcut.Failure {
            throw AskVaultError(message: failure.message)
        }
    }
}

/// Opens a note an answer is from. Only the answer's own buttons run it.
struct OpenAnswerSourceIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Note of an Answer"
    static let isDiscoverable = false
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Link") var link: URL

    init() {}

    init(link: URL) { self.link = link }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await OwnLink.open(link)
        return .result()
    }
}

/// The notes under an answer; each opens in Graphite.
struct AnswerSourcesSnippet: View {
    let sources: [AskGraphiteShortcut.Outcome.Source]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(sources, id: \.self) { source in
                if let link = source.link {
                    Button(intent: OpenAnswerSourceIntent(link: link)) { row(for: source) }.buttonStyle(.plain)
                } else {
                    row(for: source)
                }
            }
        }
        .padding()
    }

    private func row(for source: AskGraphiteShortcut.Outcome.Source) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(source.noteName, systemImage: "doc.text").font(.headline).lineLimit(1)
            Text(source.excerpt).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Opens Graphite's own links in this copy of Graphite, which waits for the window and the vault when the link starts it.
@MainActor
enum OwnLink {
    static func open(_ link: URL) async throws {
        #if os(macOS)
        // To this app by its place: with two copies of Graphite on the Mac, the system would pick one for the scheme.
        _ = try await NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        #else
        await UIApplication.shared.open(link)
        #endif
    }
}
