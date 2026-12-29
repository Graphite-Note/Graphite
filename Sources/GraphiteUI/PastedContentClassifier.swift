/**
 * File: PastedContentClassifier.swift
 * -----------------------------------
 * Layer: UI
 * Description: Decides what each item pasted or dropped into a note is: an item of the vault, a picture, a file, a
 *              file's address, or text. Pictures and files are read before any text form, so a photo dragged from
 *              Messages becomes a picture, never the path of its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation
import UniformTypeIdentifiers
import GraphiteCore

/// What one item of a paste or a drop into a note becomes.
enum PastedContentKind: Equatable {
    /// A file or folder dragged from Graphite's own sidebar or library: linked, never copied.
    case vaultItem
    /// A picture in a format Obsidian shows everywhere, saved as it is.
    case picture(UTType, fileExtension: String)
    /// A picture in another format, such as HEIC: saved as JPEG, since Obsidian shows no HEIC.
    case convertedPicture(UTType)
    /// A file offered by its own type (a PDF, a recording, a document, a named text file).
    case file(UTType)
    /// A file offered only by its address, as Messages offers the photos dragged out of a
    /// conversation: the file at that address is read.
    case fileAddress
    /// Text or a web link: the text view inserts it itself.
    case text

    /// Whether the item is saved in the vault as an attachment.
    var isAttachment: Bool {
        switch self {
        case .picture, .convertedPicture, .file, .fileAddress: true
        case .vaultItem, .text: false
        }
    }
}

/// Decides what each pasted or dropped item is from the types its provider offers. The order
/// matters: a picture before any other form of it, a web link as text, a file by its own type
/// before its address, and text only when nothing a file can be made of is offered.
enum PastedContentClassifier {
    /// Picture types Obsidian shows everywhere, kept as they are, preferred in this order when
    /// one item offers several: Photos offers a photo as HEIC and as JPEG.
    static let keptPictureTypes: [(type: UTType, fileExtension: String)] = [(.png, "png"), (.jpeg, "jpg"), (.gif, "gif"), (.webP, "webp")]

    /// The forms a selection of text, or a web page's part of it, is offered in; a file of one of
    /// these types counts as a file only when its app names it.
    static let selectionTextTypes: [UTType] = [.text, .plainText, .utf8PlainText, .utf16PlainText, .utf16ExternalPlainText,
                                               .rtf, .rtfd, .flatRTFD, .html, .webArchive]

    static func kind(of provider: NSItemProvider) -> PastedContentKind {
        kind(offering: provider.registeredContentTypes, isNamed: provider.suggestedName != nil)
    }

    /// The kind of an item offering `types`, in the order its app registered them; `isNamed` is
    /// whether the app suggests a file name for it.
    static func kind(offering offeredTypes: [UTType], isNamed: Bool) -> PastedContentKind {
        let types = offeredTypes.filter { type in !UTType.ofGraphitesOwnDrags.contains(type) }
        if types.contains(.graphiteVaultItem) { return .vaultItem }
        if let picture = keptPictureTypes.first(where: { picture in types.contains { type in type.conforms(to: picture.type) } }) {
            return .picture(picture.type, fileExtension: picture.fileExtension)
        }
        if let pictureType = types.first(where: { type in type.conforms(to: .image) }) { return .convertedPicture(pictureType) }
        let offersFileAddress = types.contains { type in type.conforms(to: .fileURL) }
        // A link from Safari or Mail stays a link, even when its app names it after the page.
        if !offersFileAddress, types.contains(where: { type in type.conforms(to: .url) }) { return .text }
        // A selection from a web page is also offered as a web archive, which is data: unnamed, it stays text.
        let offersSelectionText = types.contains { type in selectionTextTypes.contains(type) }
        if let fileType = types.first(where: isFileType), isNamed || !offersSelectionText { return .file(fileType) }
        if offersFileAddress { return .fileAddress }
        // A file of a text type that is no selection's (a CSV, Markdown, JSON) is a file even unnamed.
        if let textFileType = types.first(where: { type in type.conforms(to: .text) && !selectionTextTypes.contains(type) }) {
            return .file(textFileType)
        }
        if isNamed, let namedType = types.first(where: { type in !type.conforms(to: .url) }) { return .file(namedType) }
        return .text
    }

    /// A type a file is made of: data, a folder or a package, neither text nor an address, and
    /// not a type the system made up for an app that declared none.
    private static func isFileType(_ type: UTType) -> Bool {
        guard !type.conforms(to: .url), !type.conforms(to: .text), !selectionTextTypes.contains(type), !type.isDynamic,
              type != .graphiteVaultItem else { return false }
        return type.conforms(to: .data) || type.conforms(to: .directory) || type.conforms(to: .package)
    }

    /// The extension a picture read from an address keeps: a picture Obsidian shows keeps its
    /// own, another picture becomes a JPEG, and nil for a file that is no picture.
    static func pictureExtension(forFileExtension fileExtension: String) -> String? {
        guard let type = UTType(filenameExtension: fileExtension), type.conforms(to: .image) else { return nil }
        return keptPictureTypes.first { picture in type.conforms(to: picture.type) }?.fileExtension ?? "jpg"
    }
}
