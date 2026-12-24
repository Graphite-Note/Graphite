/**
 * File: MarkdownMacTextViewPastedHTML.swift
 * -----------------------------------------
 * Layer: UI
 * Description: Pasting a web page or rich text into the Mac editor as Markdown.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// A web page or rich text pasted into the Mac editor becomes Markdown, as with Obsidian's
/// "Auto convert HTML" (the iPad editor does the same).
extension MarkdownMacTextView {
    /// Pastes the HTML on the pasteboard as Markdown; false when the option is off or the
    /// pasteboard has no HTML, or more than can be converted.
    func pasteConvertedHTML(from pasteboard: NSPasteboard) -> Bool {
        guard convertsPastedHTML(from: pasteboard), let htmlData = pasteboard.data(forType: .html),
              htmlData.count <= HTMLToMarkdown.maximumConvertedLength else { return false }
        insertConvertedHTML(htmlData, plainText: pasteboard.string(forType: .string), at: selectedRange())
        return true
    }

    /// Whether HTML pasted at the selection becomes Markdown: not in code or the properties, which take the plain text.
    func convertsPastedHTML(from pasteboard: NSPasteboard) -> Bool {
        convertsPastedHTML && (pasteboard.string(forType: .string)?.isEmpty != false
            || !MarkdownEditing.keepsPastedTextAsCopied(at: selectedRange().location, in: string as NSString))
    }

    /// Converts off the main thread, since a large page takes long to convert. The Markdown
    /// goes where the paste was asked for while the note is unchanged; after an edit that place
    /// may no longer exist, so the text goes at the cursor instead.
    /// - Parameter textBeforePaste: The note when the paste was asked for, when plugins were asked about it since; the
    ///   note as it is now when nil.
    /// - Parameter destination: The paste's own, whose text `pastedRange` is in, when plugins were asked about it since.
    func insertConvertedHTML(_ htmlData: Data, plainText: String?, at pastedRange: NSRange, textBeforePaste: String? = nil,
                             destination: PasteDestination? = nil) {
        let textWhenPasted = textBeforePaste ?? string
        let destination = destination ?? pasteDestination?()
        Task { @MainActor [weak self] in
            let markdown = await PastedWebPage.markdown(of: htmlData, plainText: plainText)
            if let destination, destination.isLeft(by: self) {
                if let pastedText = markdown ?? plainText, !pastedText.isEmpty { await destination.insert(pastedText, at: pastedRange) }
                return
            }
            guard let self else { return }
            let isTextUnchanged = self.string.isExactly(textWhenPasted)
            guard let pastedText = isTextUnchanged ? (markdown ?? plainText) : plainText, !pastedText.isEmpty else { return }
            let range = isTextUnchanged ? pastedRange : self.selectedRange()
            if self.replaceSelectedPieces(with: pastedText, pastedAt: range) { return }
            guard insertingFinishedText({ self.shouldChangeText(in: range, replacementString: pastedText) }) else { return }
            replaceCharacters(in: range, with: pastedText)
            didChangeText()
            setSelectedRange(NSRange(location: range.location + (pastedText as NSString).length, length: 0))
        }
    }
}
#endif
