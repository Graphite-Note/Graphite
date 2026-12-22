/**
 * File: WorkspaceNoteSharing.swift
 * --------------------------------
 * Layer: UI
 * Description: Share for a note of the open vault: the request its menus make, the button they show, and what sharing
 *              reads of the vault.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// A note asked to be shared, whose choices the window shows (`NoteShareSheet`).
struct NoteShareRequest: Identifiable {
    let id = UUID()
    let note: VaultPath
    /// Whether the system's share sheet has the file: a message may be being written there.
    var isWithSystemShareSheet = false
    /// Whether another vault opened meanwhile. The choices close with the system's share sheet: made now, a PDF would be
    /// of the next vault's note.
    var isOfVaultLeft = false
}

/// Share… of a file in a menu: a note offers its forms first, any other file goes to the system's share sheet at once.
struct FileShareMenuButton: View {
    let path: VaultPath
    /// Nil while no vault is open.
    let vaultRoot: URL?
    let shareNote: (VaultPath) -> Void

    var body: some View {
        if let vaultRoot, let location = try? path.url(in: vaultRoot) { // Outside the vault: nothing to share.
            if DocumentKind(path: path) == .markdown {
                Button("Share…", menuSymbol: "square.and.arrow.up") { shareNote(path) }
            } else {
                ShareLink(item: location) { Label("Share…", systemImage: "square.and.arrow.up") }
            }
        }
    }
}

extension WorkspaceModel {
    /// Asks which form of the note to share.
    func shareNote(at path: VaultPath) {
        noteShareRequest = NoteShareRequest(note: path)
    }

    /// Closes Share with the vault its note is in, but not under the system's share sheet, which would take what is being
    /// written there with it.
    func closeNoteShareOfVaultBeingLeft() {
        if noteShareRequest?.isWithSystemShareSheet == true { noteShareRequest?.isOfVaultLeft = true } else { noteShareRequest = nil }
    }

    /// What a note's PDF is drawn with, the same for Export to PDF…, Print… and Share.
    var notePDFAppearance: NotePDFAppearance {
        NotePDFAppearance(typography: noteTypography, codeColorTheme: preferences.codeColorTheme, accent: preferences.accentColor)
    }

    /// What sharing `note` reads of the open vault; nil while none is open.
    func noteShareSource(for note: VaultPath) -> NoteShareSource? {
        guard let root = folderAccess?.root, let store else { return nil }
        return NoteShareSource(
            note: note, vaultRoot: root,
            saveOpenDocuments: { [weak self] in
                try await self?.openMarkdownSession(at: note)?.save()
                try? await self?.saveOpenDocuments() // Another document's failed save is shown in its own pane.
            },
            noteText: {
                do {
                    return String(data: try await store.read(note, maximumBytes: NotePDFExportPresentation.maximumNoteBytes).data, encoding: .utf8)
                } catch GraphiteError.oversized { return nil }
            },
            embeddedText: { path in
                do {
                    return String(data: try await store.read(path, maximumBytes: NotePDFExportPresentation.maximumNoteBytes).data, encoding: .utf8)
                } catch { return nil } // The file itself still goes, or is named as left out, when it is copied.
            },
            linkedFile: { [weak self] link, source in await self?.resolveLink(link.target, from: source, isWiki: link.isWiki) },
            makePDF: { [weak self] reportProgress in
                guard let self, let vault = ReadingVault(folderAccess?.root, index, store: store) else { throw CancellationError() }
                let pdfSource = try await NotePDFExportPresentation.source(
                    ofNoteAt: note, in: vault, focusedNote: openMarkdownSession(at: note), preferences: preferences,
                    usesStrictLineBreaks: vaultSettings.usesStrictLineBreaks, appearance: notePDFAppearance)
                return try await NotePDFRenderer(source: pdfSource, options: preferences.notePDFExport.options).render(reportProgress: reportProgress).data
            })
    }
}
