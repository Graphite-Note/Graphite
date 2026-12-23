/**
 * File: TemplateLibraryModel.swift
 * --------------------------------
 * Layer: UI
 * Description: The open vault's Templates folder for a window: its covers, paper and note templates as listed last, the
 *              pictures of the ones on screen, and saving, renaming, moving and deleting them.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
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
    /// What the window says of a rename, move or deletion that was refused or left something undone.
    case fileChange(message: String)
}

/// Renames, moves and deletes a template's file as the file list does: open tabs and links follow it, what the windows
/// have not saved of it is saved first, and it can be undone. Each gives the problem to tell, if there was one.
struct TemplateFileChanges {
    /// Moves the file, or asks first when notes link to it; the answer goes to `answer`.
    let move: @MainActor (_ path: VaultPath, _ destination: VaultPath, _ ask: @escaping (PendingMove) -> Void) async -> String?
    /// Carries out the answer, then the moves asked for while the question was open, which can ask one of their own.
    let answer: @MainActor (_ question: PendingMove, _ answer: LinkUpdateQuestion.Answer, _ ask: @escaping (PendingMove) -> Void) async -> String?
    /// Deletes the file as the vault's "Deleted files" setting says.
    let delete: @MainActor (_ path: VaultPath) async -> String?
    /// Asks and tells in the window, once no sheet of the library covers it.
    let askInWindow: @MainActor (_ question: PendingMove) -> Void
    let tellInWindow: @MainActor (_ problem: String) -> Void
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
        let fileChanges: TemplateFileChanges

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
    /// A rename or move that changes links, until the person says whether to update them.
    var linkQuestion: PendingMove?
    /// Whether a sheet with the library is open, which asks and tells; otherwise the window does.
    @ObservationIgnored private var isShownInSheet = false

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
        linkQuestion = nil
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

    /// The New Notebook or Change Template sheet opened.
    func sheetOpened() {
        isShownInSheet = true
        refresh()
    }

    /// The sheet closed: its pictures go, and a question it leaves without an answer is asked by the window.
    func sheetClosed() {
        isShownInSheet = false
        forgetPreviews()
        guard let linkQuestion else { return }
        self.linkQuestion = nil
        source?.fileChanges.askInWindow(linkQuestion)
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
        guard name != template.name else { return }
        moveFile(of: template) { source in try source.store.destination(ofRenaming: template, to: name) }
    }

    func move(_ template: TemplateLibraryEntry, toGroup group: String) {
        guard let folder = contents?.folder, group != template.group else { return }
        moveFile(of: template) { source in try await source.store.destination(ofMoving: template, toGroup: group, in: folder) }
    }

    private func moveFile(of template: TemplateLibraryEntry, to destination: @escaping @MainActor (Source) async throws -> VaultPath) {
        guard let source else { return }
        startChange { model in
            do {
                let newPath = try await destination(source)
                guard newPath != template.path else { return }
                let problem = await source.fileChanges.move(template.path, newPath) { question in model.ask(question, from: source) }
                model.report(problem, from: source)
                if problem == nil, model.linkQuestion == nil { model.movePreview(from: template.path, to: newPath) }
                await model.list()
            } catch {
                model.failure = .couldNotChange(templateName: template.name)
            }
        }
    }

    /// Moves the template the question was about, with the links to it updated or not.
    func answer(_ question: PendingMove, _ answer: LinkUpdateQuestion.Answer) {
        guard let source else { return }
        startChange { model in
            let problem = await source.fileChanges.answer(question, answer) { nextQuestion in model.ask(nextQuestion, from: source) }
            model.report(problem, from: source)
            await model.list()
        }
    }

    /// Deletes the template's file as the vault's "Deleted files" setting says.
    func delete(_ template: TemplateLibraryEntry) {
        guard let source else { return }
        startChange { model in
            model.report(await source.fileChanges.delete(template.path), from: source)
            await model.list()
        }
    }

    private func movePreview(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let preview = previews.removeValue(forKey: oldPath) else { return }
        previews[newPath] = preview
        drawnPreviewOrder = drawnPreviewOrder.map { path in path == oldPath ? newPath : path }
    }

    /// Shows the question. One question is asked at a time: a move that needs another waits for the answer, as in the file list.
    private func ask(_ question: PendingMove, from source: Source) {
        guard source.place == self.source?.place else { return } // Another vault is open now, and the file keeps its name.
        guard isShownInSheet else { return source.fileChanges.askInWindow(question) }
        if let linkQuestion { linkQuestion.queuedMoves.append(question.path, to: question.destination) } else { linkQuestion = question }
    }

    private func report(_ problem: String?, from source: Source) {
        guard let problem else { return }
        if isShownInSheet { failure = .fileChange(message: problem) } else { source.fileChanges.tellInWindow(problem) }
    }
}
