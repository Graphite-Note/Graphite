/**
 * File: NoteShareForm.swift
 * -------------------------
 * Layer: UI
 * Description: The forms a note is shared in, declared once with their names, symbols and explanations, and the words
 *              about files that could not go with a note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// What a note's Share sends.
enum NoteShareForm: CaseIterable, Identifiable {
    /// The note's own file, which an app that takes text gets as text.
    case markdownFile
    /// A ZIP of the note and everything it embeds.
    case noteWithAttachments
    /// The PDF that Export to PDF… makes with the options last used.
    case pdf

    var id: Self { self }

    var title: String {
        switch self {
        case .markdownFile: "Markdown File"
        case .noteWithAttachments: "Note with Attachments"
        case .pdf: "PDF"
        }
    }

    var systemImage: String {
        switch self {
        case .markdownFile: "doc.text"
        case .noteWithAttachments: "doc.zipper"
        case .pdf: "doc.richtext"
        }
    }

    var explanation: String {
        switch self {
        case .markdownFile: "The text alone, as a file or as text"
        case .noteWithAttachments: "A ZIP of the note and the files and notes it embeds"
        case .pdf: "With the options last used in Export to PDF"
        }
    }

    /// What is said while it is made.
    var progressTitle: String {
        switch self {
        case .markdownFile: "Preparing the note…"
        case .noteWithAttachments: "Packing the files…"
        case .pdf: "Making the PDF…"
        }
    }

    /// The forms offered for a note with this text; nil for a note Graphite cannot read as text, which goes only as its file.
    static func offered(forNoteText text: String?) -> [NoteShareForm] {
        guard let text else { return [.markdownFile] }
        return NoteShareContents.shownFiles(inNoteText: text).isEmpty ? [.markdownFile, .pdf] : [.markdownFile, .noteWithAttachments, .pdf]
    }
}

enum NoteShareWording {
    /// How many files a sentence names; the others are counted.
    static let namedFileLimit = 5

    /// Says which embedded files are not in the ZIP; nil when all are.
    static func leftOut(_ fileNames: [String]) -> String? {
        guard !fileNames.isEmpty else { return nil }
        let quotedNames = fileNames.prefix(namedFileLimit).map { name in "“\(name)”" }
        let unnamedCount = fileNames.count - quotedNames.count
        let names = (quotedNames + (unnamedCount > 0 ? ["\(unnamedCount) more"] : [])).formatted(.list(type: .and).locale(Locale(identifier: "en")))
        return "\(names) could not be found or downloaded, so \(fileNames.count == 1 ? "it is" : "they are") not in the ZIP."
    }

    static let unsavedNote = "The note's last changes could not be saved, so it was not shared. Close this and look at the note."
    static let unreadableNote = "The note could not be read, so it was not shared."

    /// Why the file could not be made.
    @MainActor static func failure(making form: NoteShareForm, _ error: any Error) -> String {
        switch form {
        case .markdownFile: unreadableNote
        case .noteWithAttachments:
            NoteShareArchive.isOutOfSpace(error)
                ? "There is not enough free space on this device to pack the note and its files."
                : "The note and its files could not be packed."
        case .pdf: NotePDFExport.message(for: error)
        }
    }
}
