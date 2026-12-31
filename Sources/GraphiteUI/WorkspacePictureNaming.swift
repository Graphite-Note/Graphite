/**
 * File: WorkspacePictureNaming.swift
 * ----------------------------------
 * Layer: UI
 * Description: What a picture's name offers in the viewer and in a picture's menu: copying the name or a link, Rename… and Use as
 *              Cover; and the viewer following a picture whose file moved.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a picture's menu does with its name, for the pictures of one note or canvas.
struct PictureNameActions {
    let copyLink: (VaultPath) -> Void
    let copyName: (VaultPath) -> Void
    /// Opens the viewer with the name in its field.
    let rename: (VaultPath) -> Void
    /// Makes the picture the note's cover; nil where the cover cannot be edited.
    let useAsCover: ((VaultPath) -> Void)?
}

extension WorkspaceModel {
    /// The name's commands for the pictures of the note open in `session`.
    func pictureNameActions(for session: MarkdownSession) -> PictureNameActions {
        // Weakly: a rendered block's menu keeps these, and a menu can outlive its note's tab.
        pictureNameActions(view: { [weak self, weak session] path in
            guard let self, let session else { return }
            pictureActions(for: session).viewImage(path)
        }, useAsCover: canEditCover(of: session) ? { [weak self, weak session] path in
            guard let self, let session else { return }
            useAsCover(path, of: session)
        } : nil)
    }

    /// - Parameter view: Shows a picture in the viewer.
    func pictureNameActions(view: @escaping (VaultPath) -> Void, useAsCover: ((VaultPath) -> Void)? = nil) -> PictureNameActions {
        PictureNameActions(copyLink: { [weak self] path in self?.copyLink(toPicture: path) }, copyName: { path in Pasteboard.copy(path.name) },
                           rename: { [weak self] path in
            view(path)
            self?.viewedPicture?.naming.begin(renaming: path)
        }, useAsCover: useAsCover)
    }

    /// What the name at the top of the viewer offers; nil while no picture is shown.
    func namingOfViewedPicture() -> PictureViewerNaming? {
        guard let viewedPicture else { return nil }
        let path = viewedPicture.path, naming = viewedPicture.naming
        let note = viewedImageNote.flatMap { note in openNoteTakingChanges(at: note) }
        let coveredNote = note.flatMap { session in canEditCover(of: session) ? session : nil }
        // A video's file is being played, and a cover is a picture.
        let commands: [PictureCommand] = DocumentKind(path: path) == .image
            ? [.rename, .copyName, .copyLink] + (coveredNote == nil ? [] : [.useAsCover]) : [.copyName, .copyLink]
        return PictureViewerNaming(path: path, model: naming, commands: commands, perform: { command in
            switch command {
            case .rename: naming.begin(renaming: path)
            case .copyName: Pasteboard.copy(path.name)
            case .copyLink: self.copyLink(toPicture: path)
            case .useAsCover: if let coveredNote { self.useAsCover(path, of: coveredNote) }
            case .zoomIn, .openInNewTab, .openOnOtherSide, .saveToPhotos: break // The viewer's menu has only the name's own.
            }
        }, finishRenaming: { Task { await self.finishRenamingViewedPicture() } },
           fileMoves: viewedPicture.fileMoves, notice: Binding { self.notice } set: { notice in self.notice = notice },
           fileUndo: fileUndo, undo: { Task { await self.undoLastFileAction() } })
    }

    private func copyLink(toPicture path: VaultPath) {
        Task { Pasteboard.copy(await linkToCopy(for: path)) }
    }

    /// Whether a note's cover can be changed: while it is written rather than read, with properties and covers turned on.
    private func canEditCover(of session: MarkdownSession) -> Bool {
        session.viewMode != .reading && preferences.isEnabled(.properties) && preferences.isEnabled(.pageLook)
    }

    /// Makes the picture the note's cover, which the note's own Undo takes back, and says so: the cover itself is out of sight.
    private func useAsCover(_ path: VaultPath, of session: MarkdownSession) {
        let textBefore = session.text
        usePicture(path, for: session)
        guard !session.text.isExactly(textBefore) else { return } // Refused, and said so, or the cover already.
        commitFeedback.play()
        let message = "“\(path.name)” is now the banner of “\(session.path.stem)”."
        notice = message
        AccessibilityNotification.Announcement(message).post()
        readNoteOfViewedPictureAgain() // The new property moved the pictures below it.
    }

    // MARK: Renaming

    /// Renames the picture in the viewer to the name typed there, as the file list renames a file: links follow the vault's
    /// "Automatically update internal links".
    func finishRenamingViewedPicture() async {
        guard let viewedPicture else { return }
        let path = viewedPicture.path
        await viewedPicture.naming.finish(renaming: path, problem: { name in pictureNameProblem(name, renaming: path) }, rename: { name in
            guard let destination = Self.path(of: path, renamedTo: name) else { return false }
            guard await moveAndAwaitAnswer(path, to: destination, answerDeadline: Self.pictureRenameAnswerDeadline) == .moved else { return false }
            // The places of the note's pictures are known again before the buttons that act on them are back.
            await viewedPicture.gallery?.reading?.value
            return true
        })
    }

    /// How long the viewer waits for a rename neither asked about nor under way: the question was dismissed. An answer starts
    /// the rename as the question closes.
    private static let pictureRenameAnswerDeadline = Duration.milliseconds(500)

    /// Why `name`, without its extension, cannot be the name of the picture at `path`, said under the field; nil when it can.
    func pictureNameProblem(_ name: String, renaming path: VaultPath) -> String? {
        if let problem = FileNameRules.problem(with: name, isNote: false) { return problem }
        if FileNameRules.breaksLinks(name) { return "A picture's name cannot contain # ^ [ ] or |, which would break links to it." }
        guard let destination = Self.path(of: path, renamedTo: name), isTakenByAnotherItem(destination, movingFrom: path) else { return nil }
        return "A file named “\(destination.name)” is already in this folder."
    }

    private static func path(of path: VaultPath, renamedTo name: String) -> VaultPath? {
        let fileExtension = (path.name as NSString).pathExtension
        return try? path.parent.appending(fileExtension.isEmpty ? name : name + "." + fileExtension) // Nil: refused by `FileNameRules` before.
    }

    // MARK: Following a move

    /// The viewer goes on showing a picture whose file, or whose folder, got another place, and its note's.
    func followMoveInViewedPicture(from oldPath: VaultPath, to newPath: VaultPath) {
        guard viewedPicture != nil, let root = folderAccess?.root else { return }
        if let note = viewedImageNote,
           let movedNote = try? note.replacingPrefix(oldPath, with: newPath) { // No place for it: it keeps the path it had.
            viewedImageNote = movedNote
        }
        viewedPicture?.followMove(from: oldPath, to: newPath, root: root)
    }

    /// Offers Undo for a move that is over: that of the picture in the viewer also over the note it is viewed from, whose text
    /// may name it anew.
    func offerUndoOfMove(_ move: FileUndoAction, to destination: VaultPath) {
        fileUndo.present(move, overNote: viewedPicture?.path == destination ? viewedImageNote : nil)
        readNoteOfViewedPictureAgain()
    }

    /// Finds the pictures of the viewed picture's note again after Graphite changed its text, as their places moved with it.
    func readNoteOfViewedPictureAgain() {
        guard let gallery = viewedImageGallery, let note = viewedImageNote, let root = folderAccess?.root,
              let session = openNoteTakingChanges(at: note) else { return }
        gallery.readNotePictures(noteText: session.text, root: root) { [weak self] embed in
            await self?.resolveLink(embed.target, from: note, isWiki: embed.isWiki)
        }
    }
}
