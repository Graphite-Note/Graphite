/**
 * File: PropertyFileReceiving.swift
 * ---------------------------------
 * Layer: UI
 * Description: Reads what is pasted or dropped into a property: files of the vault, which are linked where they are, and
 *              pictures and files from other apps, which are saved in the vault first.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

enum PropertyFileProblem: LocalizedError {
    /// Nothing of what was pasted or dropped could be read.
    case unreadable

    var errorDescription: String? {
        switch self {
        case .unreadable: "What was added could not be read, so the property is as it was."
        }
    }
}

@MainActor
enum PropertyFileReceiving {
    /// - Parameter draggedFileAddresses: The addresses the Mac's drag gives (`PDFPageListDropReader`), by which a file of the
    ///   vault dragged from the Finder is known without a copy.
    /// - Parameter webPicture: The picture of a web page the Mac's drag carries (`MacDroppedFiles.startReadingWebPicture`).
    static func receive(_ providers: [NSItemProvider], into pick: PropertyPicturePick, pictures: PropertyPictureAccess,
                        draggedFileAddresses: [URL] = [], webPicture: Task<[DroppedFile], Never>? = nil) async {
        // A file the Finder drags has no suggested name either, but an address.
        let areUnnamed = draggedFileAddresses.isEmpty && providers.allSatisfy { provider in provider.suggestedName == nil }
        let sources = await LibraryDropReader.read(providers, vaultRoot: pictures.vaultRoot, draggedFileAddresses: draggedFileAddresses,
                                                   webPicture: webPicture)
        var files: [PropertyAddedFile] = []
        for provider in providers {
            guard let picture = await NotePictureDragItem.load(from: provider), let path = await pictures.fileOfPicture(picture) else { continue }
            files.append(.vaultFile(path))
        }
        var stagedFiles: [DroppedFile] = []
        for source in sources {
            switch source {
            case .vaultItem(let rawPath):
                if let path = try? VaultPath(rawPath) { files.append(.vaultFile(path)) } // A name no vault path can hold links nothing.
            case .file(let file):
                stagedFiles.append(file)
                files.append(areUnnamed && file.stagingFolder != nil ? await unnamedPicture(in: file.location) ?? .file(file.location) : .file(file.location))
            }
        }
        defer { DroppedFileBatch(files: stagedFiles).discard() }
        guard !files.isEmpty else { return pictures.report(PropertyFileProblem.unreadable) }
        await pictures.add(files, pick)
    }

    /// A copied picture without a file name (a screenshot, a picture of a web page), in a format Obsidian shows; it is saved
    /// under the property's name, as the system calls its file "PNG image". Nil for a file that is no picture.
    private static func unnamedPicture(in location: URL) async -> PropertyAddedFile? {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: location), // Unreadable: copying the file reports it.
                  let contents = PictureFileEncoding.fileContents(of: data) else { return nil }
            return .contents(contents.data, fileExtension: contents.fileExtension)
        }.value
    }
}
