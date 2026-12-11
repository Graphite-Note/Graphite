/**
 * File: WorkspaceTemplateLibrary.swift
 * ------------------------------------
 * Layer: UI
 * Description: The open vault's Templates folder for the window's library model, and notebooks made of its covers and paper.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import Foundation
import SwiftUI
import GraphiteCore
import GraphiteApple

/// The Templates folder of the open vault, and notebooks made of it.
extension WorkspaceModel {
    /// Where the open vault's templates are kept; nil with no vault open.
    var templateLibrarySource: TemplateLibraryModel.Source? {
        guard let vaultIdentifier = currentVaultIdentifier, let store else { return nil }
        return TemplateLibraryModel.Source(vaultIdentifier: vaultIdentifier, store: store) { [weak self] in
            self?.vaultSettings.deletionMethod ?? .systemTrash
        }
    }

    /// Writes a new notebook of the sheet's options at `path`: `options.pageCount` pages of the chosen paper or paper
    /// template, with the chosen cover first. The templates' pages are made and the PDF is built off the main actor.
    func writeNotebook(_ options: NewNotebookOptions, titled name: String, at path: VaultPath, store: VaultStore, root: URL) async throws {
        let paperTemplateLocation = try options.paperTemplatePath?.url(in: root)
        var coverTemplateLocation: URL?
        if case .template(let coverPath)? = options.cover { coverTemplateLocation = try coverPath.url(in: root) }
        let notebookData = try await Task.detached(priority: .userInitiated) {
            let paperPageData = try paperTemplateLocation.map(TemplateLibraryPage.pageData(ofTemplateAt:))
            let coverPageData = try coverTemplateLocation.map(TemplateLibraryPage.pageData(ofTemplateAt:))
            return try NewNotebookDocument.data(for: options, titled: name, paperTemplatePageData: paperPageData, coverTemplatePageData: coverPageData)
        }.value
        _ = try await PDFFileService(writer: store.writer).create(documentData: notebookData, at: path.url(in: root))
    }
}

/// Gives the views below the window's Templates folder and keeps it on the open vault, listed again when the vault's
/// folders change: the New Notebook sheets, a PDF's Add Page menus and the note template lists read it.
struct TemplateLibraryEnvironment: ViewModifier {
    let model: TemplateLibraryModel
    let vaultIdentifier: UUID?
    let source: TemplateLibraryModel.Source?
    /// Changes when the vault's folders change (`WorkspaceModel.directoryVersion`). Read here, not by the view that applies
    /// the modifier, so a change of a folder updates only this modifier and not the window's root.
    let directoryVersion: () -> Int

    func body(content: Content) -> some View {
        content
            .environment(model)
            .task(id: vaultIdentifier) { model.use(source) }
            .onChange(of: directoryVersion()) { if model.isListed { model.refresh() } }
    }
}
