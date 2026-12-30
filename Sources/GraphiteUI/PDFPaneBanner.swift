/**
 * File: PDFPaneBanner.swift
 * -------------------------
 * Layer: UI
 * Description: The one banner a PDF's pane shows above its pages: password, digital signature, a change made in another
 *              app, or the last error with its ways out.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import SwiftUI

/// Chooses the banner the session's state calls for (`SRP-LECTURE-05`: moved out of `PDFPaneContent`); the pane keeps the
/// confirmations the buttons ask for.
struct PDFPaneBanner: View {
    let session: PDFSession
    let saveSeparateCopy: () -> Void
    let confirmEditingSigned: () -> Void
    let confirmReload: () -> Void

    var body: some View {
        if session.isPasswordProtected && session.errorMessage == nil {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                Text("This PDF is protected by a password, so Graphite shows it without changing it: ink, markup and page changes are off.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.quaternary.opacity(0.5))
            .arrivesAsWarningStrip()
        } else if session.isProtected && session.errorMessage == nil {
            HStack(spacing: 10) {
                Image(systemName: "signature").foregroundStyle(.secondary)
                Text("This PDF is digitally signed. Changing it would invalidate the signature, so ink, markup and page changes are off.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Edit Anyway", action: confirmEditingSigned)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.quaternary.opacity(0.5))
            .arrivesAsWarningStrip()
        } else if session.hasExternalConflict {
            ExternalChangeBanner(message: "This PDF changed in another window or app. Your annotations are still here.",
                                 saveCopy: saveSeparateCopy, useOtherVersion: confirmReload)
                .arrivesAsWarningStrip()
        } else if let errorMessage = session.errorMessage {
            errorStrip(errorMessage).arrivesAsWarningStrip()
        }
    }

    private func errorStrip(_ errorMessage: String) -> some View {
        HStack {
            Label(errorMessage, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.red)
            Spacer()
            // A save that keeps failing would otherwise hold the tab: opening another
            // file or vault saves first and stops when that fails.
            if session.hasFailedSave && session.hasUnsavedChanges {
                Button("Save a Copy", action: saveSeparateCopy)
                Button("Discard Edits", action: confirmReload)
            }
            Button("Dismiss", systemImage: "xmark") { session.errorMessage = nil }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Dismiss")
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.red.opacity(0.08))
    }
}
