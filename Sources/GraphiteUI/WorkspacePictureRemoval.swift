/**
 * File: WorkspacePictureRemoval.swift
 * -----------------------------------
 * Layer: UI
 * Description: Remove from Note and Delete Picture…: what a picture's menu and the viewer offer to take it away, the question
 *              before its file is deleted, and putting the picture back where it was in the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// How a picture is taken away from the note that shows it. Both commands stand last in a menu, never as a button of their
/// own, so that neither is hit by accident (Docs/Inline-images-todo.md section 3).
struct PictureRemovalActions {
    static let removeTitle = "Remove from Note", removeSymbol = "rectangle.badge.minus"
    static let deleteTitle = "Delete Picture…", deleteSymbol = "trash"

    /// Takes the picture embedded at a place of the note out of the note; its file stays.
    let remove: (VaultPath, _ embedLocation: Int) -> Void
    /// Asks, then moves the picture's file to the trash and takes it out of the note.
    let delete: (VaultPath) -> Void

    /// Both commands as the last items of a rendered block's menu.
    func menuItems(for path: VaultPath, embeddedAt location: Int) -> [RenderedBlockMenuItem] {
        [RenderedBlockMenuItem(title: Self.removeTitle, symbolName: Self.removeSymbol, action: { remove(path, location) }),
         RenderedBlockMenuItem(title: Self.deleteTitle, symbolName: Self.deleteSymbol, isDestructive: true, action: { delete(path) })]
    }
}

/// The question before a picture's file is deleted from a note.
struct PictureDeletionQuestion: Equatable {
    let picture: VaultPath
    let note: VaultPath
    /// How many other notes link to the picture or show it; nil while the index cannot say.
    let otherNoteCount: Int?

    /// What is said under the question: who else uses the picture, then what happens to the file.
    func message(for deletionMethod: DeletionMethod) -> String {
        let uses = switch otherNoteCount {
        case nil: "Other notes may use this picture."
        case 0?: "No other note uses this picture."
        case 1?: "1 other note uses this picture."
        case let count?: "\(count.formatted()) other notes use this picture."
        }
        return uses + " " + deletionMethod.confirmationExplanation(itemCount: 1)
    }
}

/// A picture taken out of a note, with what is needed to put it back.
struct RemovedPicture: Equatable {
    let picture: VaultPath
    let note: VaultPath
    let textBefore: String
    let textAfter: String

    /// `text` with the picture back where it was, the note's changes since kept; nil when the note was changed at that very
    /// place.
    func puttingBack(into text: String) -> String? {
        if text.isExactly(textAfter) || text.isExactly(textBefore) { return textBefore } // The latter: Undo in the note was first.
        let before = textBefore as NSString, after = textAfter as NSString, now = text as NSString
        guard let removal = TextDifference.changedRanges(from: before, to: after),
              let change = TextDifference.changedRanges(from: after, to: now) else { return nil }
        let place = removal.replacementRange
        let shift: Int
        if NSMaxRange(place) <= change.replacedRange.location {
            shift = 0
        } else if place.location >= NSMaxRange(change.replacedRange) {
            shift = change.replacementRange.length - change.replacedRange.length
        } else {
            return nil
        }
        return now.replacingCharacters(in: NSRange(location: place.location + shift, length: place.length), with: before.substring(with: removal.replacedRange))
    }
}

/// The note was changed at the very place a picture was removed from.
struct PictureNotPutBackError: LocalizedError {
    let removed: RemovedPicture

    var errorDescription: String? {
        "“\(removed.note.stem)” was changed where “\(removed.picture.name)” was, so the picture was not put back. "
            + "Undo in the note can bring it back."
    }
}

/// What the viewer's More menu does to the picture shown.
struct PictureViewerRemoval {
    /// Nil for a picture the note shows more than once: the viewer has it once, and cannot tell which one is meant.
    let remove: (() -> Void)?
    let delete: () -> Void
}

extension WorkspaceModel {
    func pictureRemovalActions(for session: MarkdownSession) -> PictureRemovalActions {
        // Weakly: a rendered block's menu keeps these, and a menu can outlive its note's tab.
        PictureRemovalActions(remove: { [weak self, weak session] path, location in
            guard let self, let session else { return }
            self.removePicture(path, embeddedAt: location, from: session)
        }, delete: { [weak self, weak session] path in
            guard let self, let session else { return }
            Task { await self.askToDeletePicture(path, shownIn: session) }
        })
    }

    /// What the viewer offers for the picture it shows; nil for a video, a picture that is not the note's own, and a note
    /// that is read rather than written.
    func removalOfViewedPicture() -> PictureViewerRemoval? {
        guard let note = viewedImageNote, let gallery = viewedImageGallery, !gallery.current.isVideo, let path = gallery.current.path,
              let location = gallery.current.noteLocation, let session = openNoteTakingChanges(at: note), session.viewMode != .reading else { return nil }
        let actions = pictureRemovalActions(for: session)
        let remove = {
            self.viewedImage = nil
            actions.remove(path, location)
        }
        return PictureViewerRemoval(remove: gallery.showsCurrentOnce ? remove : nil, delete: { actions.delete(path) })
    }

    /// Takes one embed of a picture out of the note, as one edit, and offers Undo over the note.
    func removePicture(_ path: VaultPath, embeddedAt location: Int, from session: MarkdownSession) {
        let textBefore = session.text
        guard let textAfter = PictureRemoval.removing(pictureNamed: path.name, at: location, from: textBefore as NSString) as String? else {
            errorMessage = "The note changed, so “\(path.name)” was not removed. Try again."
            return
        }
        replaceText(of: session, with: textAfter)
        fileUndo.present(.pictureRemoval(RemovedPicture(picture: path, note: session.path, textBefore: textBefore, textAfter: textAfter)))
    }

    /// Asks before a picture's file is deleted, whatever the vault's setting for asking: the file is not in sight here, and
    /// other notes may show it.
    func askToDeletePicture(_ path: VaultPath, shownIn session: MarkdownSession) async {
        let note = session.path
        let notesUsingPicture = try? await index?.backlinks(to: path, includesPropertyLinks: true) // Nil: the question says it cannot tell.
        deletionQuestions.picture = PictureDeletionQuestion(picture: path, note: note,
                                                         otherNoteCount: notesUsingPicture.map { notes in Set(notes).subtracting([note]).count })
    }

    /// Deletes the file, then takes the picture out of the note everywhere the note shows it. One Undo brings both back where
    /// the trash can be undone from; elsewhere a notice says where the file is.
    func deletePicture(_ question: PictureDeletionQuestion) async {
        viewedImage = nil
        let picture = question.picture
        let session = openNoteTakingChanges(at: question.note)
        let textBefore = session?.text ?? ""
        // Found first: once the file has gone, no link leads to it.
        let textAfter = await text(textBefore, of: question.note, withoutPicture: picture)
        await delete(picture)
        guard !isInVault(picture), let session else { return } // Refused, and said so.
        guard session.text.isExactly(textBefore) else {
            notice = "“\(picture.name)” was deleted. The note changed meanwhile, so it still names the picture."
            return
        }
        guard !textAfter.isExactly(textBefore) else { return }
        replaceText(of: session, with: textAfter)
        if case .deletion(picture, _, _)? = fileUndo.lastAction, let deletion = fileUndo.lastAction {
            let removal = RemovedPicture(picture: picture, note: question.note, textBefore: textBefore, textAfter: textAfter)
            fileUndo.present(.batch([.pictureRemoval(removal), deletion])) // Taken back last first: the file, then its place.
        }
    }

    private func text(_ text: String, of note: VaultPath, withoutPicture picture: VaultPath) async -> String {
        let frontmatterLength = FrontmatterLocator.length(in: text as NSString)
        var editedText = text as NSString
        // The last first, so that the places before it stay where they are.
        for embed in NotePictureEmbeds.pictures(inNoteText: text).reversed() where embed.location >= frontmatterLength {
            guard await resolveLink(embed.target, from: note, isWiki: embed.isWiki) == picture else { continue }
            editedText = PictureRemoval.removing(pictureNamed: picture.name, at: embed.location, from: editedText) ?? editedText
        }
        return editedText as String
    }

    /// Puts a picture back in its note.
    /// - Returns: Whether it is back, or was already.
    func putBack(_ removed: RemovedPicture) async -> Bool {
        guard let session = openNoteTakingChanges(at: removed.note) else {
            return await editText(ofNoteAt: removed.note, purpose: "put the picture back") { text, _, _ in
                guard let restoredText = removed.puttingBack(into: text) else { throw PictureNotPutBackError(removed: removed) }
                let length = (text as NSString).length
                return MarkdownTextEdit(range: NSRange(location: 0, length: length), replacement: restoredText,
                                        selectionAfter: NSRange(location: 0, length: 0))
            }
        }
        guard let restoredText = removed.puttingBack(into: session.text) else {
            errorMessage.report(PictureNotPutBackError(removed: removed))
            return false
        }
        if !restoredText.isExactly(session.text) { replaceText(of: session, with: restoredText) }
        return true
    }

    /// Changes an open note's text as one step of its Undo, the cursor and the scroll place kept: an insertion would scroll to
    /// the cursor, which can be far from the picture.
    private func replaceText(of session: MarkdownSession, with newText: String) {
        if session.viewMode == .reading {
            let length = (session.text as NSString).length
            session.apply(MarkdownTextEdit(range: NSRange(location: 0, length: length), replacement: newText, selectionAfter: NSRange(location: 0, length: 0)))
        } else {
            session.text = newText
        }
        Task { await saveInsertion(in: session) }
    }
}
