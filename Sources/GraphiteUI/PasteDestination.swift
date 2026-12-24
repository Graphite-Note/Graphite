/**
 * File: PasteDestination.swift
 * ----------------------------
 * Layer: UI
 * Description: The note a paste or a drop was made in, kept until its contents are read: a web page being converted, a
 *              picture being encoded or a plugin being asked can end after another note opened in the tab, and what was
 *              pasted then goes into its own note without the editor, or the person is told that it did not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore

/// Where a paste or drop goes once it is read, when its note's editor has left the screen by then. A text view holds one
/// only while it reads, so the note is let go right after.
@MainActor
struct PasteDestination {
    let session: MarkdownSession
    /// The note when the paste was asked for: its places are in this text.
    let textWhenPasted: String
    var saveAttachment: ((_ data: Data, _ stem: String, _ fileExtension: String, _ range: NSRange) -> Void)?
    var linkVaultFile: ((VaultPath, NSRange) -> Void)?
    /// Tells the person why nothing was inserted; the note itself says so when nil.
    var report: ((any Error) -> Void)?

    init(session: MarkdownSession, actions: EditorActions) {
        self.session = session
        textWhenPasted = session.text
        saveAttachment = actions.insertAttachment
        linkVaultFile = actions.insertLinkToVaultFile
        report = actions.reportProblem
    }

    /// Whether the editor the paste was made in can no longer take it: it was let go of, or is kept off screen, where
    /// nothing follows its edits.
    #if canImport(UIKit)
    func isLeft(by textView: UITextView?) -> Bool { textView?.window == nil }
    #else
    func isLeft(by textView: NSTextView?) -> Bool { textView?.window == nil }
    #endif

    /// Puts pasted text into the note and saves it, since no editor is there to do so.
    /// - Parameter onLinesOfItsOwn: Whether it goes on lines of its own, as text dropped beside a drawn block does.
    func insert(_ pastedText: String, at range: NSRange, onLinesOfItsOwn: Bool = false) async {
        do {
            try await session.insertPastedText(pastedText, at: range, chosenIn: textWhenPasted, onLinesOfItsOwn: onLinesOfItsOwn)
        } catch {
            tell(error)
        }
    }

    /// Puts what the pasteboard held into the note: its web page as Markdown when there is one to convert (`htmlData`), else
    /// its plain text.
    func insertPage(_ htmlData: Data?, plainText: String?, at range: NSRange) async {
        var pastedText = plainText
        if let htmlData, htmlData.count <= HTMLToMarkdown.maximumConvertedLength,
           let markdown = await PastedWebPage.markdown(of: htmlData, plainText: plainText) { pastedText = markdown }
        if let pastedText, !pastedText.isEmpty { await insert(pastedText, at: range) }
    }

    private func tell(_ error: any Error) {
        if let report { report(error) } else { session.errorMessage.report(error) }
    }

    /// Saves a picture or a file and embeds it, after those of the same paste or drop asked for before it.
    func insertAttachment(_ data: Data, stem: String, fileExtension: String, at range: NSRange) {
        saveAttachment?(data, stem, fileExtension, session.placeOfPaste(at: range, chosenIn: textWhenPasted))
    }

    #if canImport(UIKit)
    /// Saves pictures and files and embeds them, in their order. A nil one could not be read, and the person is told.
    func insertAttachments(_ attachments: [PastedAttachment?], at range: NSRange) {
        for case let attachment? in attachments {
            insertAttachment(attachment.data, stem: attachment.stem, fileExtension: attachment.fileExtension, at: range)
        }
        if attachments.contains(where: { attachment in attachment == nil }) { reportUnreadableItem() }
    }

    /// Inserts what a drop carries, as `MarkdownTextView.insertDroppedItems` does while the editor is there.
    func insertItems(of itemProviders: [NSItemProvider], at range: NSRange) async {
        let kinds = itemProviders.map(PastedContentClassifier.kind(of:))
        var texts: [String] = []
        for (provider, kind) in zip(itemProviders, kinds) where kind == .text {
            if let text = await PastedContentImporter.text(of: provider) { texts.append(text) } else { reportUnreadableItem() }
        }
        if !texts.isEmpty { await insert(texts.joined(separator: "\n"), at: range) }
        for (provider, kind) in zip(itemProviders, kinds) where kind == .vaultItem {
            if let path = await vaultPath(of: provider) { insertLink(to: path, at: range) } else { reportUnreadableItem() }
        }
        let attachmentItems = zip(itemProviders, kinds).filter { _, kind in kind.isAttachment }
        insertAttachments(await PastedContentImporter.attachments(of: attachmentItems.map(\.0), kinds: attachmentItems.map(\.1)), at: range)
    }

    /// The file or folder of this note's vault that an item dragged from the sidebar names; nil for another vault's.
    private func vaultPath(of provider: NSItemProvider) async -> VaultPath? {
        let item: VaultItemTransfer? = await withCheckedContinuation { continuation in
            _ = provider.loadTransferable(type: VaultItemTransfer.self) { result in
                continuation.resume(returning: try? result.get()) // Unreadable: the caller tells the person.
            }
        }
        return item?.path(inVaultAt: session.vaultRoot)
    }
    #endif

    func insertLink(to path: VaultPath, at range: NSRange) {
        linkVaultFile?(path, session.placeOfPaste(at: range, chosenIn: textWhenPasted))
    }

    func reportUnreadableItem() {
        tell(PastedTextProblem.unreadableItem)
    }
}

/// The last thing put into a note while no editor was there to follow its places, and where it was asked for: the next one
/// asked for at the same place, as the files of one drop and a paste made twice are, goes after it instead of before.
struct LateInsertion {
    let range: NSRange
    let textWhenChosen: String
    /// The note right after it, and where it ends there.
    let textAfter: String
    let end: Int
}

/// Why a paste that took long to read did not reach its note.
enum PastedTextProblem: LocalizedError, Equatable {
    case noteUnavailable(name: String)
    case unreadableItem

    var errorDescription: String? {
        switch self {
        case .noteUnavailable(let name):
            "What was pasted into “\(name)” was not inserted: the note was changed, moved or deleted elsewhere in the meantime. "
                + "Open the note and paste again."
        case .unreadableItem: NativeMarkdownEditor.unreadableItemMessage
        }
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Where a paste made now goes when the editor leaves the screen before it is read.
    var pasteDestination: PasteDestination { PasteDestination(session: session, actions: actions) }
}

extension MarkdownSession {
    /// Puts text that was pasted into this note's editor, and read after the editor left the screen, where it was pasted.
    /// The note may be in no tab any more: its file is looked at first, since nothing followed it, and saved after.
    func insertPastedText(_ pastedText: String, at range: NSRange, chosenIn textWhenPasted: String, onLinesOfItsOwn: Bool = false) async throws {
        if !isEditorAttached, !hasUnsavedChanges { await checkExternalChange() }
        guard !hasExternalConflict, !fileOutgrewEditor, !wasLeftBehindByMove, !hasLostFileToMove, try await store.fileExists(path) else {
            throw PastedTextProblem.noteUnavailable(name: path.stem)
        }
        let place = placeOfPaste(at: range, chosenIn: textWhenPasted)
        if onLinesOfItsOwn {
            insertBlock(pastedText, at: place)
        } else {
            apply(MarkdownTextEdit(range: place, replacement: pastedText,
                                   selectionAfter: selectionAfterPaste(at: place, length: (pastedText as NSString).length)))
        }
        rememberLateInsertion(askedAt: range, chosenIn: textWhenPasted)
        // An editor that shows the note again takes the text and saves it as it saves typing.
        guard !isEditorAttached else { return }
        try await save()
    }

    /// Where something asked for at `range` of `textWhenPasted` goes in the text as it is now, past every place changed since.
    /// Text selected then is replaced only while it is still there. The cursor is no guide: nobody is at it.
    func placeOfPaste(at range: NSRange, chosenIn textWhenPasted: String) -> NSRange {
        let chosen = placeAfterLateInsertion(askedAt: range, chosenIn: textWhenPasted) ?? (range: range, text: textWhenPasted)
        if let place = WorkspaceModel.insertionRange(chosen.range, chosenIn: chosen.text, currentText: text) { return place }
        let textBefore = chosen.text as NSString, textNow = text as NSString
        guard NSMaxRange(chosen.range) <= textBefore.length, let change = TextDifference.changedRanges(from: textBefore, to: textNow) else {
            return NSRange(location: textNow.length, length: 0)
        }
        let place = TextDifference.selection(chosen.range, from: textBefore, to: textNow, changedAt: change)
        let isStillThere = textNow.substring(with: place) == textBefore.substring(with: chosen.range)
        return isStillThere ? place : NSRange(location: NSMaxRange(place), length: 0)
    }

    /// The end of what was put in last, and the text it is in, when that was asked for at the same place of the same text.
    func placeAfterLateInsertion(askedAt range: NSRange, chosenIn textWhenChosen: String) -> (range: NSRange, text: String)? {
        guard let lateInsertion, lateInsertion.range == range, lateInsertion.textWhenChosen == textWhenChosen else { return nil }
        return (NSRange(location: lateInsertion.end, length: 0), lateInsertion.textAfter)
    }

    /// Called right after an insertion. An editor follows the places of one paste or drop itself.
    func rememberLateInsertion(askedAt range: NSRange, chosenIn textWhenChosen: String) {
        lateInsertion = isEditorAttached ? nil
            : LateInsertion(range: range, textWhenChosen: textWhenChosen, textAfter: text, end: min(NSMaxRange(selection), (text as NSString).length))
    }

    /// The person may write on in the note again: their cursor stays in its text, and only one at the paste goes after it.
    private func selectionAfterPaste(at place: NSRange, length: Int) -> NSRange {
        let end = NSRange(location: place.location + length, length: 0)
        guard isEditorAttached else { return end }
        if selection.location >= NSMaxRange(place) { return selection.shifted(by: length - place.length) }
        return NSMaxRange(selection) <= place.location ? selection : end
    }
}

/// A web page or rich text on the pasteboard, as Markdown.
enum PastedWebPage {
    /// Converted off the main thread, since a large page takes long to convert. Nil when the page holds nothing, or is only
    /// a coloured picture of its plain text, as a code editor copies it.
    static func markdown(of htmlData: Data, plainText: String?) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            guard let html = String(data: htmlData, encoding: .utf8) ?? String(data: htmlData, encoding: .utf16) else { return nil }
            if plainText?.isEmpty == false, HTMLToMarkdown.isPictureOfItsPlainText(html) { return nil }
            let markdown = HTMLToMarkdown.markdown(from: html)
            return markdown.isEmpty ? nil : markdown
        }.value
    }
}
