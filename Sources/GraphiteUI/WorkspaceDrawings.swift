/**
 * File: WorkspaceDrawings.swift
 * -----------------------------
 * Layer: UI
 * Description: Opens the drawing editor for a new or an existing drawing, and saves what is drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

#if canImport(UIKit)
import Foundation
import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    func beginNewDrawing(in session: MarkdownSession) {
        // The drawing goes after selected text rather than replacing it: the embed is
        // inserted only when the full-screen editor closes, where a deletion goes unseen.
        let location = NSMaxRange(session.selection)
        let request = DrawingEditorRequest(
            target: .newDrawing(notePath: session.path, insertionRange: NSRange(location: location, length: 0)),
            title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil,
            background: preferences.drawingBackground, format: preferences.drawingFormat, paper: preferences.drawingPaper,
            insertionSurroundings: InsertionSurroundings(of: location, in: session.text))
        drawingBeingEdited.beginNew(request, inNoteWith: session.text)
    }

    func beginEditingDrawing(at path: VaultPath) async {
        guard let store, let root = folderAccess?.root else { return }
        do {
            let location = try path.url(in: root)
            let drawing = try await DrawingFileService(writer: store.writer).openForEditing(location)
            drawingBeingEdited.sourceFrame = DrawingZoom.frameOnScreen(ofPictureAt: path)
            drawingBeingEdited.request = DrawingEditorRequest(
                target: .existingDrawing(path: path, location: location, revision: drawing.revision),
                title: path.name, initialStrokeData: drawing.payload.strokes, canvasWidth: drawing.payload.width,
                background: drawing.payload.background, format: drawing.format, backgroundImage: drawing.payload.backgroundImage,
                pictures: drawing.payload.pictures, paper: drawing.payload.paper, initialMonolineStrokeIndexes: drawing.payload.monolineStrokeIndexes,
                recordedWriting: DrawingRecordedWriting(recordings: drawing.payload.inkRecordings))
        } catch { errorMessage.report(error) }
    }

    /// Saves the drawing in the file it goes to, and shows it wherever it is embedded.
    func saveDrawing(_ content: DrawingContent, format: DrawingFormat, for request: DrawingEditorRequest) async throws {
        guard let store, let root = folderAccess?.root else { throw GraphiteError.unavailable("Open a vault first.") }
        let drawingService = DrawingFileService(writer: store.writer)
        switch request.target {
        case .newDrawing(let notePath, let insertionRange):
            try await saveNewDrawing(content, format: format, for: request, inNoteAt: notePath, insertionRange: insertionRange, of: store, in: root,
                                     service: drawingService)
        case .existingDrawing(let path, let location, let revision):
            try await saveDrawingFile(content, format: format, to: location, replacing: revision, for: request, service: drawingService)
            refreshIndex(for: [path])
        case .drawingOnImage(let imagePath, let notePath):
            try await saveDrawingOnImage(content, format: format, imagePath: imagePath, notePath: notePath, for: request, service: drawingService)
        }
        drawingVersion += 1
        await listings.listAgain()
    }

    /// Saves the drawing file first, then inserts its embed. If the note cannot take the
    /// embed, the drawing file remains in the attachment folder rather than being lost.
    private func saveNewDrawing(_ content: DrawingContent, format: DrawingFormat, for request: DrawingEditorRequest, inNoteAt notePath: VaultPath,
                                insertionRange: NSRange, of store: VaultStore, in root: URL,
                                service: DrawingFileService) async throws {
        let settings = try await store.settings()
        let directory = try resolver.directory(for: settings.attachmentLocation, note: notePath)
        try await store.createDirectory(directory)
        let path = try await store.uniquePath(directory: directory, stem: resolver.drawingFileStem(createdAt: .now), extension: format.fileExtension)
        try await saveDrawingFile(content, format: format, to: path.url(in: root), replacing: nil, for: request, service: service)
        let embedText = await embed(for: path, in: notePath, settings: settings)
        await insertEmbed(embedText, ofNewDrawingAt: path, for: request, inNoteAt: notePath, insertionRange: insertionRange)
        drawingBeingEdited.forgetNoteText(of: request)
        refreshIndex(for: [path])
    }

    private func insertEmbed(_ embedText: String, ofNewDrawingAt path: VaultPath, for request: DrawingEditorRequest, inNoteAt notePath: VaultPath,
                             insertionRange: NSRange) async {
        guard let session = openMarkdownSession(at: notePath) else {
            messages.tell("The drawing was saved as “\(path.rawValue)”, but its note is no longer open, so no embed was inserted.", ofWrittenWork: true)
            return
        }
        guard !session.hasExternalConflict else {
            // Choosing the other app's version would drop an embed made now, leaving
            // the drawing unreferenced without a word.
            messages.tell("The drawing was saved as “\(path.rawValue)”, but its note was changed in another app, so no embed was inserted. "
                + "Resolve the note's conflict, then embed the drawing.", ofWrittenWork: true)
            return
        }
        session.insertBlock(embedText, at: placeOfNewDrawing(for: request, chosenAs: insertionRange, in: session))
        if !session.hasExternalConflict { await saveInsertion(in: session) }
    }

    /// Where a new drawing goes in its note as it is now.
    private func placeOfNewDrawing(for request: DrawingEditorRequest, chosenAs insertionRange: NSRange, in session: MarkdownSession) -> NSRange {
        if let noteText = drawingBeingEdited.noteTextAtStart(of: request) {
            // The note may have been reloaded from another app's version while the
            // drawing was made; the embed follows the text it was placed in.
            return Self.insertionRange(insertionRange, chosenIn: noteText, in: session)
        }
        if request.isRecoveredDraft { return NSRange(location: request.recoveredInsertionLocation(in: session.text), length: 0) }
        return insertionRange
    }

    /// Keeps a drawing whose file changed elsewhere in a new file beside it, and tells the
    /// person its name, since the notes keep embedding the original.
    func saveDrawingAsNewFile(_ content: DrawingContent, format: DrawingFormat, for request: DrawingEditorRequest) async throws {
        guard let store, let root = folderAccess?.root, case .existingDrawing(let path, _, _) = request.target else {
            throw SeparateCopyRefusal.drawingHasNoFile
        }
        let newPath = try await store.separateCopyPath(of: path, fileExtension: format.fileExtension)
        try await saveDrawingFile(content, format: format, to: try newPath.url(in: root), replacing: nil, for: request,
                                  service: DrawingFileService(writer: store.writer))
        refreshIndex(for: [newPath])
        drawingVersion += 1
        await listings.listAgain()
        notice = "Your drawing is saved as “\(newPath.name)”. The notes still embed “\(path.name)”, which has the other app's version."
    }

    /// Encodes a copy for sharing; nothing is written into the vault.
    func exportDrawingCopy(_ content: DrawingContent, format: DrawingFormat, title: String) async throws -> URL {
        let fileData = try await DrawingFileService().fileData(for: content, format: format)
        let exportDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("Graphite Exports", isDirectory: true)
        let stem = (title as NSString).deletingPathExtension
        let exportLocation = exportDirectory.appendingPathComponent(stem.isEmpty ? "Drawing" : stem).appendingPathExtension(format.fileExtension)
        // A large drawing's file takes a while to write; the main actor stays free meanwhile.
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
            try fileData.write(to: exportLocation, options: .atomic)
        }.value
        return exportLocation
    }
}
#endif
