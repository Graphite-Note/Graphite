/**
 * File: IndexingProgressWording.swift
 * -----------------------------------
 * Layer: UI
 * Description: What the file list and the vault menu say while the vault's search index is being built: how many files
 *              the scan has looked at, of how many it expects, in a small line under the list, and the status lines at the
 *              bottom of the iPhone's file list and of the iPad's sidebar.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The words for a scan's progress. The count of files is what the index looks at (notes, pictures, PDFs), so it says
/// "files", not "notes".
enum IndexingProgressWording {
    /// "Indexing 3,412 of 8,000 files…", or "Indexing 3,412 files…" when the vault's size is not known, as in a vault the
    /// index has not seen before, or when the scan has found more than was expected.
    static func message(for progress: IndexingProgress) -> String {
        let examined = progress.examinedFiles.formatted()
        if let expected = progress.expectedFiles, expected > progress.examinedFiles {
            return "Indexing \(examined) of \(expected.formatted()) files…"
        }
        return "Indexing \(examined) files…"
    }

    /// How far along the bar is, from 0 to 1; nil when the vault's size is not known or has been passed.
    static func fraction(of progress: IndexingProgress) -> Double? {
        guard let expected = progress.expectedFiles, expected > progress.examinedFiles else { return nil }
        return Double(progress.examinedFiles) / Double(expected)
    }
}

/// The small line at the bottom of a phone's file list and of the iPad's sidebar while the vault is indexed: the words and a thin bar. Search works
/// meanwhile with what is indexed, which the line says.
struct IndexingProgressLine: View {
    let progress: IndexingProgress?

    var body: some View {
        if let progress {
            VStack(alignment: .leading, spacing: 4) {
                Text(IndexingProgressWording.message(for: progress)).font(.caption).foregroundStyle(GraphiteChrome.explanatoryText)
                if let fraction = IndexingProgressWording.fraction(of: progress) {
                    ProgressView(value: fraction).progressViewStyle(.linear)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                Text("Search works with what is indexed so far.").font(.caption2).foregroundStyle(GraphiteChrome.explanatoryText)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("indexingProgress")
        }
    }
}

extension VaultSidebar {
    /// The lines at the bottom of the file list: the last file action with Undo, and the index's progress while it is built.
    /// A phone shows them above its search field, the iPad at the bottom of the sidebar, above the vault switcher.
    var fileStatusBars: some View {
        VStack(spacing: 0) {
            FileUndoBar(model: workspace.fileUndo, shows: { offer in offer.action.noteOfRemovedPicture == nil }) {
                    Task { await workspace.undoLastFileAction() }
                }
            IndexingProgressLine(progress: workspace.indexingProgress)
        }
    }

    /// The sidebar's bottom bar: the status lines where the device has them, above the vault switcher where it is there (a
    /// phone's list switches vaults from its bar's title, `VaultSwitcherPlace`), with Settings at its end on the iPad.
    /// `roomUnderVaultName` is what the system's search field covers of the bar on iPhone Duo's open display, nil elsewhere.
    func bottomBar(showsStatusBars: Bool, vaultSwitcherPlace: VaultSwitcherPlace, roomUnderVaultName: CGFloat?, openSettings: (() -> Void)? = nil,
                   manageVaults: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            if showsStatusBars { fileStatusBars }
            if vaultSwitcherPlace == .bottomOfTheSidebar {
                VaultSwitcherBar(workspace: workspace, showsIndexingProgressAbove: showsStatusBars, openSettings: openSettings, manageVaults: manageVaults)
                    .padding(.bottom, roomUnderVaultName ?? 0)
                    .modifier(StandingAsideForKeyboard(isEnabled: roomUnderVaultName != nil))
            }
        }
    }
}
