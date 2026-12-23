/**
 * File: WorkspaceTemplateLibrary.swift
 * ------------------------------------
 * Layer: UI
 * Description: The open vault's Templates folder for the window's library model, and notebooks made of its covers and paper.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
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
        return TemplateLibraryModel.Source(vaultIdentifier: vaultIdentifier, store: store, fileChanges: TemplateFileChanges(
            move: { [weak self] path, destination, ask in
                await self?.problem(ofChangingTemplatesIn: store) { window in
                    if case .refused(let refusal) = await window.move(path, to: destination, asking: ask) { return refusal.message }
                    return nil
                }
            },
            answer: { [weak self] question, answer, ask in
                await self?.problem(ofChangingTemplatesIn: store) { window in
                    await window.resolve(question, updatesLinks: answer != .leavesLinks, alwaysUpdates: answer == .alwaysUpdatesLinks, asking: ask)
                    return nil
                }
            },
            delete: { [weak self] path in
                await self?.problem(ofChangingTemplatesIn: store) { window in
                    await window.delete(path)
                    return nil
                }
            },
            askInWindow: { [weak self] question in
                if self?.store === store { self?.askInTurn(question) }
            },
            tellInWindow: { [weak self] problem in self?.errorMessage = problem }))
    }

    /// Asks a question the library's sheet left. One already asked goes first, and this move is planned again after it.
    private func askInTurn(_ question: PendingMove) {
        guard let pendingMove else { return pendingMove = question }
        for request in [(question.path, question.destination)] + question.queuedMoves.removeAll() {
            pendingMove.queuedMoves.append(request.0, to: request.1)
        }
    }

    /// Makes a change the library asked for, in the vault it was asked in, and gives what the window would say of it: the
    /// library's sheet covers the window, and says it itself.
    private func problem(ofChangingTemplatesIn store: VaultStore, _ change: (WorkspaceModel) async -> String?) async -> String? {
        guard self.store === store else { return nil } // Another vault is open, where the path can be another file's.
        let earlierProblem = errorMessage
        errorMessage = nil
        let refusal = await change(self)
        let problem = errorMessage ?? refusal
        errorMessage = earlierProblem
        return problem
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
    let source: TemplateLibraryModel.Source?
    /// Changes when the vault's folders change (`WorkspaceModel.directoryVersion`). Read here, not by the view that applies
    /// the modifier, so a change of a folder updates only this modifier and not the window's root.
    let directoryVersion: () -> Int

    func body(content: Content) -> some View {
        content
            .environment(model)
            .task(id: source?.place) { model.use(source) }
            .onChange(of: directoryVersion()) { if model.isListed { model.refresh() } }
    }
}
