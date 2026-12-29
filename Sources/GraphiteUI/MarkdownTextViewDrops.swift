/**
 * File: MarkdownTextViewDrops.swift
 * ---------------------------------
 * Layer: UI
 * Description: What a drop on the note's text inserts on the iPad and the iPhone: pictures and files saved in the vault
 *              and embedded in the order they were dragged, a photo Messages offers by its file's address included,
 *              vault items linked, and text and web links left to the text view; plugins that listen for drops hear
 *              of them first.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
import GraphiteCore

extension MarkdownTextView {
    /// Plugins that listen for drops hear of the files first, by name and type; what none takes is inserted.
    func insertDroppedItemsUnlessAPluginTakesThem(_ itemProviders: [NSItemProvider], request: InsertionRequest) {
        guard let offerDropToPlugins else { return insertDroppedItems(itemProviders, dropRequest: request) }
        let files = itemProviders.map { provider -> (name: String, type: String) in
            let mimeType = provider.registeredTypeIdentifiers.first.flatMap { identifier in UTType(identifier)?.preferredMIMEType }
            return (name: provider.suggestedName ?? "", type: mimeType ?? "")
        }
        let destination = pasteDestination?()
        Task { [weak self] in
            guard !(await offerDropToPlugins(files, nil)) else { return }
            if let destination, destination.isLeft(by: self) { return await destination.insertItems(of: itemProviders, at: request.range) }
            guard let self else { return }
            self.insertDroppedItems(itemProviders, dropRequest: request, destination: destination)
        }
    }

    /// Inserts what a paste or drop carries. What no file can be made of, such as a selection of
    /// text or a web link dragged from Safari, is text: the text view inserts it itself. Pictures
    /// and files, a photo Messages offers by its file's address included, are saved in the vault
    /// in the items' order and embedded one after another (`PastedContentClassifier`).
    func insertDroppedItems(_ itemProviders: [NSItemProvider], dropRequest: InsertionRequest, destination: PasteDestination? = nil) {
        // The drop's own, whose text the request is in, when plugins were asked about it since.
        let destination = destination ?? pasteDestination?()
        let kinds = itemProviders.map(PastedContentClassifier.kind(of:))
        let textProviders = zip(itemProviders, kinds).filter { _, kind in kind == .text }.map { provider, _ in provider }
        if !textProviders.isEmpty { super.paste(itemProviders: textProviders) }
        for (provider, kind) in zip(itemProviders, kinds) where kind == .vaultItem {
            insertLink(toVaultItemOf: provider, request: dropRequest, destination: destination)
        }
        let attachmentItems = zip(itemProviders, kinds).filter { _, kind in kind.isAttachment }
        guard !attachmentItems.isEmpty, insertAttachment != nil else { return }
        Task { [weak self] in
            let attachments = await PastedContentImporter.attachments(of: attachmentItems.map(\.0), kinds: attachmentItems.map(\.1))
            if let destination, destination.isLeft(by: self) {
                return destination.insertAttachments(attachments, at: dropRequest.range)
            }
            guard let self else { return }
            for attachment in attachments.compactMap({ attachment in attachment }) {
                self.insertAttachment?(attachment.data, attachment.stem, attachment.fileExtension, dropRequest)
            }
            if attachments.contains(where: { attachment in attachment == nil }) { self.reportUnreadableItem?() }
            if attachments.contains(where: { attachment in attachment != nil }) { self.playInsertionHaptic() }
        }
    }

    /// An item UIKit's own paste or drop is about to insert (the paste delegate's `transform`): a drop of
    /// photos from Photos or Messages, or of files from Files, reaches the note here, one item at a time.
    /// A picture or a file is saved and embedded, never left to UIKit, which would put an image in the
    /// text that no Markdown holds. An address goes in as text only when it is a web address: the file at
    /// a file's address is saved and embedded instead, so the address of a file never lands in the note. A file of the
    /// file list is linked: left to UIKit, which reads no such item, nothing was inserted.
    func transformPastedItem(_ item: any UITextPasteItem) {
        if takesDropAsLiveViews { return item.setNoResult() }
        let provider = item.itemProvider
        let length = textStorage.length
        let request = insertionRequest(at: incomingDropLocation.map { location in NSRange(location: min(location, length), length: 0) } ?? selectedRange)
        let kind = PastedContentClassifier.kind(of: provider)
        if kind.isAttachment || kind == .vaultItem {
            item.setNoResult()
            gatherDroppedFile(provider, request: request)
            return
        }
        if kind == .text, let insertTextBesideDrawnBlock {
            item.setNoResult()
            gatherDroppedText(provider, request: request, insertText: insertTextBesideDrawnBlock)
            return
        }
        guard kind == .text, provider.registeredContentTypes.contains(where: { type in type.conforms(to: .url) }) else {
            if kind == .text, incomingDropLocation != nil {
                insertDroppedText(item, at: request.range)
            } else {
                item.setDefaultResult()
            }
            return
        }
        let destination = pasteDestination?()
        Task { [weak self] in
            guard let location = await PastedContentImporter.address(of: provider), location.isFileURL else {
                item.setDefaultResult()
                return
            }
            item.setNoResult()
            await Self.insertFile(atAddress: location, request: request, into: self, or: destination)
        }
    }

    /// Saves and embeds the file at the address an item offers as its text, without the text view once it left the note.
    private static func insertFile(atAddress location: URL, request: InsertionRequest, into textView: MarkdownTextView?,
                                   or destination: PasteDestination?) async {
        let attachment = await PastedContentImporter.attachment(atFileAddress: location, suggestedStem: nil)
        if let destination, destination.isLeft(by: textView) { return destination.insertAttachments([attachment], at: request.range) }
        guard let attachment else {
            textView?.reportUnreadableItem?()
            return
        }
        textView?.insertAttachment?(attachment.data, attachment.stem, attachment.fileExtension, request)
        textView?.playInsertionHaptic()
    }

    /// The texts let go on a drawn block, gathered as the attachments are, go in together beside it, a line each. A file
    /// offered by its address is embedded there, as anywhere else in the note.
    private func gatherDroppedText(_ provider: NSItemProvider, request: InsertionRequest, insertText: @escaping (String, InsertionRequest) -> Void) {
        if var awaiting = droppedTextsAwaiting {
            awaiting.providers.append(provider)
            droppedTextsAwaiting = awaiting
            return
        }
        droppedTextsAwaiting = (providers: [provider], request: request)
        let destination = pasteDestination?()
        Task { @MainActor [weak self] in
            guard let awaiting = self?.droppedTextsAwaiting else { return }
            self?.droppedTextsAwaiting = nil
            var texts: [String] = []
            for provider in awaiting.providers {
                if let location = await PastedContentImporter.address(of: provider), location.isFileURL {
                    await Self.insertFile(atAddress: location, request: awaiting.request, into: self, or: destination)
                } else if let text = await PastedContentImporter.text(of: provider) {
                    texts.append(text)
                } else if let destination, destination.isLeft(by: self) {
                    destination.reportUnreadableItem()
                } else {
                    self?.reportUnreadableItem?()
                }
            }
            guard !texts.isEmpty else { return }
            let text = texts.joined(separator: "\n")
            if let destination, destination.isLeft(by: self) {
                await destination.insert(text, at: awaiting.request.range, onLinesOfItsOwn: true)
            } else {
                insertText(text, awaiting.request)
            }
        }
    }

    /// A dropped single character goes in as a pasted one does, without asking the editor: UIKit asks as a key does, and
    /// the character could then run a math snippet. Longer text is left to UIKit.
    private func insertDroppedText(_ item: any UITextPasteItem, at dropRange: NSRange) {
        let provider = item.itemProvider
        Task { [weak self] in
            guard let character = await PastedContentImporter.text(of: provider), character.count == 1, let self, self.markedTextRange == nil else {
                item.setDefaultResult()
                return
            }
            item.setNoResult()
            self.selectedRange = NSRange(location: min(dropRange.location, self.textStorage.length), length: 0)
            self.insertPastedText(character)
        }
    }

    /// UIKit hands a drop's items over one after another in one turn of the main queue: they are gathered there and
    /// inserted together on the next turn, in their order, where the drop was let go.
    private func gatherDroppedFile(_ provider: NSItemProvider, request: InsertionRequest) {
        if var awaiting = droppedFilesAwaiting {
            awaiting.providers.append(provider)
            droppedFilesAwaiting = awaiting
            return
        }
        droppedFilesAwaiting = (providers: [provider], request: request)
        Task { @MainActor [weak self] in
            guard let self, let awaiting = self.droppedFilesAwaiting else { return }
            self.droppedFilesAwaiting = nil
            self.insertDroppedItemsUnlessAPluginTakesThem(awaiting.providers, request: awaiting.request)
        }
    }

    /// A file or folder dragged from the sidebar or the library is linked where it was let go.
    private func insertLink(toVaultItemOf provider: NSItemProvider, request: InsertionRequest, destination: PasteDestination?) {
        // Read here, on the main actor: the item arrives on another thread.
        let vaultRoot = currentVaultRoot
        _ = provider.loadTransferable(type: VaultItemTransfer.self) { [weak self] result in
            guard case .success(let item) = result, let path = item.path(inVaultAt: vaultRoot) else {
                Task { @MainActor in
                    if let destination, destination.isLeft(by: self) { destination.reportUnreadableItem() } else { self?.reportUnreadableItem?() }
                }
                return
            }
            Task { @MainActor in
                if let destination, destination.isLeft(by: self) { return destination.insertLink(to: path, at: request.range) }
                self?.insertLinkToVaultFile?(path, request)
            }
        }
    }

    /// The light tap of something added to the note, from where the cursor is.
    func playInsertionHaptic() {
        let caret = selectedTextRange.map { range in caretRect(for: range.end) } ?? .zero
        HapticPlayer(view: self, currentSeconds: { Self.currentUptime }).play(.commit, at: CGPoint(x: caret.midX, y: caret.midY))
    }
}
#endif
