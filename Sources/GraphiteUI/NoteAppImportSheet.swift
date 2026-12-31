/**
 * File: NoteAppImportSheet.swift
 * -----------------------------
 * Layer: UI
 * Description: Import from Another App's sheets: the app and its export, or Notion's API, to import from, the offer of
 *              the Notion importer as a plugin, the progress card while it is imported, and the summary when it ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 30/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore

/// The ways the sheet starts an import, each in the workspace (`WorkspaceModel.noteAppImportStarts`).
struct NoteAppImportStarts {
    let export: @MainActor (_ sources: [URL], _ app: ImportableNoteApp, _ directory: VaultPath) -> Void
    let notionAPI: @MainActor (_ token: String, _ directory: VaultPath, _ earlierImport: VaultPath?) -> Void
    let airtable: @MainActor (_ token: String, _ directory: VaultPath) -> Void
}

/// The sheet Import from Another App opens: the app to import from, how to get its export, the folder it goes into, and
/// Choose Export, whose file chooser takes the files, the zips or the folder the app gives. From Notion's API: the
/// integration's token and a new folder or an earlier import to update (`NotionAPIImportForm`). For Notion, below them,
/// the offer of the Notion Importer plugin (`NotionImporterPluginOffer`).
struct NoteAppImportSheet: View {
    let choice: NoteAppImportChoice
    /// The offer of the Notion Importer plugin, made once for the sheet; nil without a vault.
    let makePluginOffer: @MainActor () -> NotionImporterPluginOffer?
    let starts: NoteAppImportStarts
    let earlierImports: [VaultPath]
    @Environment(\.dismiss) private var dismiss
    @State private var showsChooser = false
    @State private var pluginOffer: NotionImporterPluginOffer?
    @State private var app = ImportableNoteApp.notion

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("From", selection: $app.animation(GraphiteMotion.animation(for: .control))) {
                        ForEach(ImportableNoteApp.allCases) { app in Text(app.choiceTitle).tag(app) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("note-app-import-source")
                }
                sourceSections
                if let pluginOffer, app == .notion || app == .notionAPI { NotionImporterPluginOfferSection(offer: pluginOffer) }
            }
            .onAppear { if pluginOffer == nil { pluginOffer = makePluginOffer() } }
            .formStyle(.grouped)
            .navigationTitle("Import from Another App")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .fileImporter(isPresented: $showsChooser, allowedContentTypes: app == .notion ? [.zip, .folder] : [.item, .folder], allowsMultipleSelection: true) { result in
                // A cancelled chooser leaves the sheet as it was.
                guard case .success(let sources) = result, !sources.isEmpty else { return }
                dismiss()
                starts.export(sources, app, choice.directory)
            }
        }
        .sheetMinimumSize(width: 460, height: 420)
    }

    /// How to import from the app chosen: through its API, or from the export it gives.
    @ViewBuilder private var sourceSections: some View {
        if app == .notionAPI {
            NotionAPIImportForm(directory: choice.directory, earlierImports: earlierImports) { token, directory, earlierImport in
                dismiss()
                starts.notionAPI(token, directory, earlierImport)
            }
        } else if app == .airtable {
            AirtableImportForm(directory: choice.directory) { token, directory in
                dismiss()
                starts.airtable(token, directory)
            }
        } else {
            exportSections
        }
    }

    @ViewBuilder private var exportSections: some View {
        Section {
            Text(app.exportSteps)
        } header: {
            Text(app.stepsHeading)
        }
        Section {
            LabeledContent("Into", value: NoteAppImportWording.destinationDescription(of: choice.directory, app: app))
        } footer: {
            Text(NoteAppImportWording.whatIsImported(from: app)).explanatoryFooterText()
        }
        Section {
            Button("Choose Export…", systemImage: "doc.zipper") { showsChooser = true }
                .frame(minHeight: GraphiteChrome.minimumTarget)
        }
    }
}

/// The import's progress while the vault stays usable: a small card at the top of the document area with the pages
/// written, a bar, Pause or Resume, and Cancel.
struct NoteAppImportProgressCard: View {
    let progress: NoteAppImportProgress
    let isPaused: Bool
    let isCancelling: Bool
    let session: NoteAppImportSession

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(NoteAppImportWording.progressTitle(of: progress.app, isPaused: isPaused, isCancelling: isCancelling)).font(.callout.weight(.semibold))
                if let fractionCompleted = progress.fractionCompleted {
                    ProgressView(value: fractionCompleted)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                Text(NoteAppImportWording.progressDetail(progress))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Button(isPaused ? "Resume" : "Pause") {
                if isPaused { session.resumeImport() } else { session.pauseImport() }
            }
            .disabled(isCancelling)
            .frame(minHeight: GraphiteChrome.minimumTarget)
            Button("Cancel") { session.cancelImport() }
                .disabled(isCancelling)
                .frame(minHeight: GraphiteChrome.minimumTarget)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: 520)
        .padding(16)
        .accessibilityElement(children: .contain)
    }
}

/// The summary shown when an import ends: what it wrote, how much its report lists, and the report note to open.
struct NoteAppImportSummarySheet: View {
    let summary: NoteAppImportSummary
    let openReport: @MainActor (VaultPath) -> Void
    let done: @MainActor () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(NoteAppImportWording.headline(of: summary))
                    ForEach(NoteAppImportWording.details(of: summary), id: \.self) { detail in
                        Text(detail).foregroundStyle(.secondary)
                    }
                }
                if let reportPath = summary.reportPath {
                    Section {
                        Button("Open the Import Report", systemImage: "doc.text") { openReport(reportPath) }
                    }
                }
            }
            .navigationTitle(NoteAppImportWording.title(of: summary))
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) }
            }
        }
        .sheetMinimumSize(width: 420, height: 320)
    }
}

/// The progress card of an import from another app, while it runs (`WindowActivityCards`).
struct NoteAppImportCard: View {
    let session: NoteAppImportSession?

    var isShown: Bool {
        if case .importing? = session?.state { true } else { false }
    }

    var body: some View {
        if let session, case .importing(let progress, let isPaused, let isCancelling) = session.state {
            NoteAppImportProgressCard(progress: progress, isPaused: isPaused, isCancelling: isCancelling, session: session)
                .transition(GraphiteMotion.slide(from: .top).combined(with: .opacity))
        }
    }
}

/// Shows Import from Another App: its sheet while the export is chosen, and its summary when the import ends.
struct NoteAppImportPresentation: ViewModifier {
    /// The sheet's folder while the sheet is on screen (`WorkspaceModel.noteAppImportChoice`).
    @Binding var choice: NoteAppImportChoice?
    let session: NoteAppImportSession?
    let accentColor: Color
    let makePluginOffer: @MainActor () -> NotionImporterPluginOffer?
    let starts: NoteAppImportStarts
    /// The earlier imports through the API in a folder, which the sheet offers to update.
    let earlierImports: @MainActor (VaultPath) -> [VaultPath]
    let openReport: @MainActor (VaultPath) -> Void
    /// Closes the summary; the workspace then lets the session go.
    let close: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $choice) { choice in
                NoteAppImportSheet(choice: choice, makePluginOffer: makePluginOffer, starts: starts,
                                  earlierImports: earlierImports(choice.directory))
                    .tint(accentColor)
            }
            .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: finishedSummary != nil) { _, isFinished in isFinished }
            .sheet(isPresented: Binding(get: { finishedSummary != nil }, set: { isPresented in if !isPresented { close() } })) {
                if let finishedSummary {
                    NoteAppImportSummarySheet(summary: finishedSummary, openReport: { path in
                        close()
                        openReport(path)
                    }, done: close)
                    .tint(accentColor)
                    .closesSheetWithCommandW()
                }
            }
    }

    private var finishedSummary: NoteAppImportSummary? {
        if case .finished(let summary)? = session?.state { summary } else { nil }
    }
}
