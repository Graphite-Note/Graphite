/**
 * File: WorkspacePresentationInk.swift
 * ------------------------------------
 * Layer: UI
 * Description: Keeps the ink of a talk in its note: a drawing file for each slide written on, embedded under
 *              the slide by one edit of the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.31
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// The vault a talk is of.
    struct PresentedVault {
        let identifier: UUID
        /// Keeps the folder open for writing once the window has left the vault.
        let access: FolderAccess
        let store: VaultStore
    }

    /// Keeps a talk's ink in its note, in the vault open now, whichever the window shows by then (HUNT-1844); nil on the Mac,
    /// where no Pencil writes on slides.
    var presentationInkKeeper: (@MainActor (KeptPresentationInk) async -> UnkeptPresentationInk?)? {
        #if canImport(UIKit)
        let presentedVault = currentVaultIdentifier.flatMap { identifier in
            folderAccess.flatMap { access in store.map { store in PresentedVault(identifier: identifier, access: access, store: store) } }
        }
        return { [weak self] ink in await self?.keepPresentationInk(ink, of: presentedVault) }
        #else
        return nil
        #endif
    }

    #if canImport(UIKit)
    /// Saves the ink of each slide as a drawing where the note's attachments go, then embeds the drawings under their
    /// slides. A note presented from the file list opens for it, so the person sees where the ink went. When the note
    /// cannot take the embeds, the files stay and the message names them.
    /// - Parameter presentedVault: The vault of the note, which may have been left since; nil for the one open now.
    /// - Returns: The slides whose ink could not be saved; nil when all of it is.
    func keepPresentationInk(_ ink: KeptPresentationInk, of presentedVault: PresentedVault? = nil) async -> UnkeptPresentationInk? {
        guard !ink.slides.isEmpty else { return nil }
        // Open still, or again: at the place its folder has now.
        let isOpen = presentedVault == nil || presentedVault?.identifier == currentVaultIdentifier
        guard let store = isOpen ? store : presentedVault?.store, let root = isOpen ? folderAccess?.root : presentedVault?.access.root else {
            return UnkeptPresentationInk(ink: ink, message: "The vault of “\(ink.notePath.stem)” is closed. Open it and try again.")
        }
        do {
            let settings = try await store.settings()
            let directory = try resolver.directory(for: settings.attachmentLocation, note: ink.notePath)
            try await store.createDirectory(directory)
            let drawingService = DrawingFileService(writer: store.writer), format = preferences.drawingFormat
            var drawings: [(slide: KeptPresentationInk.Slide, path: VaultPath)] = []
            var unkept = ink, failure: (any Error)?
            unkept.slides = []
            for slide in ink.slides {
                do {
                    let stem = "\(ink.notePath.stem) Slide \(slide.number)"
                    let path = try await freeAttachmentPath(in: directory, stem: stem, fileExtension: format.fileExtension, store: store)
                    _ = try await drawingService.save(slide.drawing(createdAt: .now), format: format, to: path.url(in: root), expecting: .absent)
                    drawings.append((slide, path))
                } catch {
                    // The other slides' ink is still kept.
                    unkept.slides.append(slide)
                    failure = error
                }
            }
            await embed(drawings, of: ink, settings: settings, vault: store)
            if !drawings.isEmpty, self.store === store {
                refreshIndex(for: drawings.map(\.path))
                drawingVersion += 1
                await listings.listAgain()
            }
            return failure.flatMap { failure in Self.unkept(unkept, because: failure) }
        } catch {
            return Self.unkept(ink, because: error)
        }
    }

    private static func unkept(_ ink: KeptPresentationInk, because failure: any Error) -> UnkeptPresentationInk {
        var message: String?
        message.report(failure)
        return UnkeptPresentationInk(ink: ink, message: message ?? "The drawing could not be written.")
    }

    /// How long the note just opened may take to show its editor, through which the embeds are one step of its Undo.
    private static let longestWaitForEditor: Duration = .seconds(2)

    /// - Parameter vault: The vault the drawings are in. Another one opened meanwhile can have a note of the same path.
    private func embed(_ drawings: [(slide: KeptPresentationInk.Slide, path: VaultPath)], of ink: KeptPresentationInk,
                       settings: ObsidianSettings, vault: VaultStore) async {
        guard !drawings.isEmpty else { return }
        var blocks: [NoteSlideBlock] = []
        for drawing in drawings {
            let embedText = await embed(for: drawing.path, in: ink.notePath, settings: settings)
            blocks.append(NoteSlideBlock(slideRange: drawing.slide.noteRange, block: embedText))
        }
        if store === vault, openMarkdownSession(at: ink.notePath) == nil { await open(ink.notePath) }
        if let opened = openMarkdownSession(at: ink.notePath), opened.viewMode != .reading {
            await opened.waitForEditor(atMost: Self.longestWaitForEditor, clock: clock)
        }
        guard store === vault else {
            let names = drawings.map { drawing in "“\(drawing.path.name)”" }.formatted(.list(type: .and))
            messages.tell("The ink of the slides was saved as \(names), but another vault was opened meanwhile, so it was not embedded in "
                + "“\(ink.notePath.stem)”.", ofWrittenWork: true)
            return
        }
        guard let session = openMarkdownSession(at: ink.notePath), !session.hasExternalConflict,
              let edit = NoteSlides.edit(placing: blocks, ofSlidesIn: ink.noteText, into: session.text, selection: session.selection) else {
            let names = drawings.map { drawing in "“\(drawing.path.name)”" }.formatted(.list(type: .and))
            errorMessage = "The ink of the slides was saved as \(names), but “\(ink.notePath.stem)” is not open or was changed in another app, "
                + "so it was not embedded in the note."
            return
        }
        session.apply(edit)
        // In the reading view no editor saves the note, and another tab can have covered it meanwhile.
        await saveInsertion(in: session)
    }
    #endif
}

#if canImport(UIKit)
extension KeptPresentationInk.Slide {
    /// The slide's ink as a drawing without paper, as wide as the slide, so it stays where it was across it.
    func drawing(createdAt creationDate: Date) -> DrawingContent {
        let lines = ink.strokes.map { stroke in
            let (red, green, blue) = stroke.color.components
            return PenLine(points: stroke.points, widths: stroke.widths, red: red, green: green, blue: blue)
        }
        return DrawingContent(strokeData: PenLineStrokes.strokeData(of: lines, creationDate: creationDate),
                              canvasWidth: ink.slideWidth, background: .transparent)
    }
}
#endif
