/**
 * File: TemplateLibraryModel.swift
 * --------------------------------
 * Layer: UI
 * Description: The open vault's Templates folder for a window: its covers, paper and note templates as listed last, the
 *              pictures of the ones on screen, and saving, renaming, moving and deleting them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation
import CoreGraphics
import Observation
import GraphiteCore
import GraphiteApple

/// What went wrong with the Templates folder, for the view to word.
enum TemplateLibraryFailure: Error, Equatable {
    /// The folder or Obsidian's Templates settings could not be read.
    case notListed
    /// The paper templates of `.obsidian/graphite-templates` could not be moved into the folder; they stay where they were.
    case legacyTemplatesNotMoved
    case couldNotKeep(templateName: String)
    case couldNotChange(templateName: String)
    case couldNotMakeGroup(groupName: String)
}

/// The open vault's Templates folder for a window (`TemplateLibraryLayout`): listed when the vault opens and again when
/// the vault's folders change, with a picture of each cover and paper drawn only for the tiles on screen. A new vault gets
/// a new listing.
@MainActor @Observable
final class TemplateLibraryModel {
    /// Where the templates are read from and kept; replaced when the vault changes.
    struct Source {
        let vaultIdentifier: UUID
        let store: VaultStore
        /// The vault's "Deleted files" setting, read when a template is deleted.
        let deletionMethod: @MainActor () -> DeletionMethod

        /// Which folder of which vault this is: a vault whose folder was moved or renamed is opened again at its new place
        /// under the same identifier.
        var place: Place { Place(vaultIdentifier: vaultIdentifier, root: store.root) }

        struct Place: Equatable {
            let vaultIdentifier: UUID
            let root: URL
        }
    }

    /// Pictures kept at once; the ones drawn first go first. A picture is about a megabyte.
    static let maximumPreviewCount = 40
    /// A picture's longer side in pixels: enough for the large first page of the New Notebook sheet.
    nonisolated static let previewPixels = 420

    /// What the folder held when last listed; nil until the first listing of this vault.
    private(set) var contents: TemplateLibraryContents?
    private(set) var previews: [VaultPath: MyPaperTemplatePreview] = [:]
    private(set) var failure: TemplateLibraryFailure?

    @ObservationIgnored private var source: Source?
    @ObservationIgnored private var waitingPreviews: [VaultPath] = []
    @ObservationIgnored private var drawnPreviewOrder: [VaultPath] = []
    @ObservationIgnored private var previewWorker: Task<Void, Never>?
    /// The last change of the templates; the next one waits for it, so changes happen in the order asked.
    @ObservationIgnored private var lastChange: Task<Void, Never>?
    /// Whether the templates Graphite kept in `.obsidian/graphite-templates` were looked for in this vault.
    @ObservationIgnored private var hasMovedLegacyTemplates = false

    var isListed: Bool { contents != nil }

    func groups(of kind: TemplateKind) -> [TemplateGroup] { contents?.groups(of: kind) ?? [] }

    func templates(of kind: TemplateKind) -> [TemplateLibraryEntry] { contents?.templates(of: kind) ?? [] }

    /// The folders templates of `kind` can be saved into, the top first (as the empty name).
    func groupNames(of kind: TemplateKind) -> [String] { [""] + (contents?.groupNames[kind] ?? []) }

    func use(_ newSource: Source?) {
        guard newSource?.place != source?.place else { return }
        source = newSource
        forgetPreviews()
        contents = nil
        failure = nil
        hasMovedLegacyTemplates = false
        guard newSource != nil else { return }
        startChange { model in await model.list() }
    }

    func dismissFailure() { failure = nil }

    /// Lists the folder again: templates may have been put there with Files, the Finder or a synced device.
    func refresh() {
        guard source != nil else { return }
        startChange { model in await model.list() }
    }

    /// Where a template's file is on this device; nil with no vault or for a path outside it.
    func location(of path: VaultPath) -> URL? {
        guard let source else { return nil }
        return try? path.url(in: source.store.root) // A path outside the vault has no place here.
    }

    private func startChange(_ change: @escaping @MainActor (TemplateLibraryModel) async -> Void) {
        let previousChange = lastChange
        lastChange = Task { [weak self] in
            await previousChange?.value
            guard let self else { return }
            await change(self)
        }
    }

    /// Waits for the changes asked so far, for tests and for a caller that needs the listing they make.
    func waitForChanges() async {
        await lastChange?.value
    }

    private func list() async {
        guard let source else { return }
        if !hasMovedLegacyTemplates {
            hasMovedLegacyTemplates = true
            do { try await source.store.moveLegacyPaperTemplatesIntoLibrary() } catch { failure = .legacyTemplatesNotMoved }
        }
        do {
            let folder = try await source.store.templateLibraryFolder()
            let listed = try await source.store.templateLibrary(in: folder)
            guard source.place == self.source?.place else { return }
            if listed != contents { contents = listed }
            forgetPreviews(ofTemplatesNotIn: listed)
        } catch {
            failure = .notListed
        }
    }

    // MARK: Pictures

    /// Draws a cover's or paper's picture when its tile comes on screen; the picture stays until the sheet closes or the
    /// budget is used.
    func requestPreview(of template: TemplateLibraryEntry) {
        guard template.kind != .note, previews[template.path] == nil, !waitingPreviews.contains(template.path) else { return }
        waitingPreviews.append(template.path)
        guard previewWorker == nil else { return }
        previewWorker = Task { [weak self] in await self?.drawWaitingPreviews() }
    }

    /// Gives the pictures back, as when the sheet closes.
    func forgetPreviews() {
        previewWorker?.cancel()
        previewWorker = nil
        waitingPreviews = []
        drawnPreviewOrder = []
        previews = [:]
    }

    private func forgetPreviews(ofTemplatesNotIn listed: TemplateLibraryContents) {
        let listedPaths = Set(listed.templates.map(\.path))
        for path in drawnPreviewOrder where !listedPaths.contains(path) { previews[path] = nil }
        drawnPreviewOrder.removeAll { path in !listedPaths.contains(path) }
    }

    private func drawWaitingPreviews() async {
        while !waitingPreviews.isEmpty {
            let path = waitingPreviews.removeFirst()
            guard let location = location(of: path) else { continue }
            let preview = await Task.detached(priority: .userInitiated) {
                TemplateLibraryPage.preview(ofTemplateAt: location, longerSidePixels: Self.previewPixels)
            }.value
            guard !Task.isCancelled else { return }
            if let preview { keep(preview, of: path) }
        }
        previewWorker = nil
    }

    private func keep(_ preview: MyPaperTemplatePreview, of path: VaultPath) {
        previews[path] = preview
        drawnPreviewOrder.append(path)
        while drawnPreviewOrder.count > Self.maximumPreviewCount { previews[drawnPreviewOrder.removeFirst()] = nil }
    }

    // MARK: Saving

    /// Keeps the chosen page or picture of a draft as a cover or paper in `group`, named `name`.
    func add(_ draft: MyTemplateDraft, as kind: TemplateKind, group: String, named name: String) {
        guard let source else { return }
        startChange { model in
            do {
                guard let templateData = await draft.templateData else { throw TemplateLibraryFailure.couldNotKeep(templateName: name) }
                _ = try await source.store.saveTemplate(templateData, kind: kind, group: group, named: name,
                                                        fileExtension: TemplateLibraryLayout.pdfFileExtension)
                await model.list()
            } catch {
                model.failure = .couldNotKeep(templateName: name)
            }
        }
    }

    /// Keeps a file's data as a template of `kind` in `group`: a one-page PDF for covers and paper, a note's text for a note
    /// template. Returns where it went; nil when it could not be kept, with the failure shown.
    func save(_ templateData: Data, as kind: TemplateKind, group: String, named name: String) async -> VaultPath? {
        guard let source else { return nil }
        let fileExtension = kind == .note ? TemplateLibraryLayout.noteFileExtension : TemplateLibraryLayout.pdfFileExtension
        // After the changes asked before, as `startChange` orders them.
        await waitForChanges()
        do {
            let savedPath = try await source.store.saveTemplate(templateData, kind: kind, group: group, named: name, fileExtension: fileExtension)
            await list()
            return savedPath
        } catch {
            failure = .couldNotKeep(templateName: name)
            return nil
        }
    }

    /// Makes an empty group for `kind`. Returns its name; nil when it could not be made, with the failure shown.
    func createGroup(named name: String, for kind: TemplateKind) async -> String? {
        guard let source else { return nil }
        await waitForChanges()
        do {
            let createdGroup = try await source.store.createTemplateGroup(named: name, kind: kind)
            await list()
            return createdGroup
        } catch {
            failure = .couldNotMakeGroup(groupName: name)
            return nil
        }
    }

    // MARK: Changing

    func rename(_ template: TemplateLibraryEntry, to name: String) {
        guard let source, name != template.name else { return }
        startChange { model in
            do {
                let renamed = try await source.store.renameTemplate(template, to: name)
                model.movePreview(from: template.path, to: renamed)
                await model.list()
            } catch {
                model.failure = .couldNotChange(templateName: template.name)
            }
        }
    }

    func move(_ template: TemplateLibraryEntry, toGroup group: String) {
        guard let source, let folder = contents?.folder, group != template.group else { return }
        startChange { model in
            do {
                let moved = try await source.store.moveTemplate(template, toGroup: group, in: folder)
                model.movePreview(from: template.path, to: moved)
                await model.list()
            } catch {
                model.failure = .couldNotChange(templateName: template.name)
            }
        }
    }

    /// Deletes the template's file as the vault's "Deleted files" setting says, as the file list deletes.
    func delete(_ template: TemplateLibraryEntry) {
        guard let source else { return }
        let deletionMethod = source.deletionMethod()
        startChange { model in
            do {
                _ = try await source.store.delete(template.path, method: deletionMethod)
                await model.list()
            } catch {
                model.failure = .couldNotChange(templateName: template.name)
            }
        }
    }

    private func movePreview(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let preview = previews.removeValue(forKey: oldPath) else { return }
        previews[newPath] = preview
        drawnPreviewOrder = drawnPreviewOrder.map { path in path == oldPath ? newPath : path }
    }
}
