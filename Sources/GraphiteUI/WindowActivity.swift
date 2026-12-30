/**
 * File: WindowActivity.swift
 * --------------------------
 * Layer: UI
 * Description: What a window tells while the person goes on working (a notice, an import's progress, a transcript being
 *              written), at the top of the column in front, and the sheets of the imports and transcripts, at the window's root.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import GraphiteCore
import SwiftUI

/// The window's notice and its cards for work that goes on, at the top of a column, below its bar: the Pencil palette takes
/// the bottom of an open notebook. The window lays it over the documents and, on a phone, over the file list while that is
/// in front, since a phone shows one of the two at a time (HUNT-1231).
struct WindowActivityCards: View {
    let notebookImport: NotebookImportSession?
    let noteAppImport: NoteAppImportSession?
    /// Nil while the Recording Transcripts core plugin is off.
    let transcripts: RecordingTranscripts?
    @Binding var notice: String?
    let openNote: @MainActor (VaultPath) -> Void

    /// Each card has this margin around it, and two cards one above the other share it.
    private static let cardMargin: CGFloat = 16

    var body: some View {
        let notebookCard = NotebookImportCard(session: notebookImport)
        let noteAppCard = NoteAppImportCard(session: noteAppImport)
        let transcriptCard = RecordingTranscriptCardOfWindow(transcripts: transcripts, openNote: openNote)
        VStack(spacing: -Self.cardMargin) {
            notebookCard
            noteAppCard
            transcriptCard
            NoticeBanner(notice: $notice)
        }
        // A card drops in from the top and leaves the same way. Keyed on which cards show, so their progress moves as before.
        .animation(GraphiteMotion.animation(for: .control), value: [notebookCard.isShown, noteAppCard.isShown, transcriptCard.isShown])
        .placedBesideDisplayFold(alignment: .top)
    }
}

/// The sheets of the imports and of the transcripts. At the window's root and not on the document column: a phone's file
/// list hides that column, and a sheet asked for there waited until a note was opened (HUNT-1231).
struct WindowActivitySheets: ViewModifier {
    let notebookImport: NotebookImportPresentation
    let noteAppImport: NoteAppImportPresentation
    let transcript: RecordingTranscriptPresentation

    func body(content: Content) -> some View {
        content.modifier(notebookImport).modifier(noteAppImport).modifier(transcript)
    }
}

extension WorkspaceModel {
    var windowActivityCards: WindowActivityCards {
        WindowActivityCards(notebookImport: notebookImport, noteAppImport: noteAppImport, transcripts: shownRecordingTranscripts,
                            notice: Binding(get: { [weak self] in self?.notice }, set: { [weak self] notice in self?.notice = notice }),
                            openNote: openInWindow)
    }

    var windowActivitySheets: WindowActivitySheets {
        let accentColor = self.accentColor
        let choice = Binding(get: { [weak self] in self?.noteAppImportChoice }, set: { [weak self] choice in self?.noteAppImportChoice = choice })
        return WindowActivitySheets(
            notebookImport: NotebookImportPresentation(session: notebookImport, accentColor: accentColor, openNotebook: openInWindow,
                                                       close: { [weak self] in self?.endNotebookImport() }),
            noteAppImport: NoteAppImportPresentation(choice: choice, session: noteAppImport, accentColor: accentColor,
                                                     makePluginOffer: { [weak self] in self?.makeNotionImporterPluginOffer() },
                                                     starts: noteAppImportStarts,
                                                     earlierImports: { [weak self] folder in self?.earlierNotionImports(in: folder) ?? [] },
                                                     openReport: openInWindow, close: { [weak self] in self?.endNoteAppImport() }),
            transcript: RecordingTranscriptPresentation(transcripts: shownRecordingTranscripts, accentColor: accentColor,
                                                        makeSetup: { [weak self] recording in self?.makeRecordingTranscriptSetup(for: recording) },
                                                        openNote: openInWindow))
    }

    private var openInWindow: @MainActor (VaultPath) -> Void {
        { [weak self] file in Task { _ = await self?.open(file) } }
    }
}
