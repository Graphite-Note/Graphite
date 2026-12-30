/**
 * File: NotebookImportPresentation.swift
 * --------------------------------------
 * Layer: UI
 * Description: A notebook import's progress card while it runs, and its report when it ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// The progress card of a notebook import, while it runs (`WindowActivityCards`).
struct NotebookImportCard: View {
    let session: NotebookImportSession?

    var isShown: Bool {
        if case .importing? = session?.state { true } else { false }
    }

    var body: some View {
        if case .importing(let progress, let isCancelling)? = session?.state {
            NotebookImportProgressCard(progress: progress, isCancelling: isCancelling) { session?.cancelImport() }
                .transition(GraphiteMotion.slide(from: .top).combined(with: .opacity))
        }
    }
}

/// Shows a notebook import's report when it ends.
struct NotebookImportPresentation: ViewModifier {
    let session: NotebookImportSession?
    let accentColor: Color
    let openNotebook: @MainActor (VaultPath) -> Void
    /// Closes the report; the workspace then lets the session go.
    let close: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(HapticMoment.commit.sensoryFeedback, trigger: finishedSummary != nil) { _, isFinished in isFinished }
            .sheet(isPresented: Binding(get: { finishedSummary != nil }, set: { isPresented in if !isPresented { close() } })) {
                if let finishedSummary {
                    NotebookImportReportSheet(summary: finishedSummary, openNotebook: { path in
                        close()
                        openNotebook(path)
                    }, done: close)
                    .tint(accentColor)
                    .closesSheetWithCommandW()
                }
            }
    }

    private var finishedSummary: NotebookImportSummary? {
        if case .finished(let summary)? = session?.state { summary } else { nil }
    }
}
