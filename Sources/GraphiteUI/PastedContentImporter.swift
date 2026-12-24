/**
 * File: PastedContentImporter.swift
 * ---------------------------------
 * Layer: UI
 * Description: Reads the pictures and files of a paste or drop into a note on the iPad and the iPhone, every item at
 *              once, and hands them back in the items' order, ready to be saved as the note's attachments.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
import GraphiteApple
import GraphiteCore

/// A picture or file of a paste or drop, read and ready to be saved in the vault.
struct PastedAttachment: Equatable, Sendable {
    let data: Data
    let stem: String
    let fileExtension: String
}

/// Reads the pictures and files of a paste or drop (`PastedContentClassifier` says which items
/// they are). Item providers are not `Sendable`, so they are read on the main actor; the loading
/// itself runs on the system's queues, and encoding a picture runs there too.
@MainActor
enum PastedContentImporter {
    /// The attachments of `providers`, in their order; nil for an item that could not be read.
    /// Every item starts loading at once: loaded one after another, the later items of a drop
    /// can come back empty once the drag has ended.
    static func attachments(of providers: [NSItemProvider], kinds: [PastedContentKind]) async -> [PastedAttachment?] {
        let readings = zip(providers, kinds).map { provider, kind in Task { await attachment(of: provider, kind: kind) } }
        var attachments: [PastedAttachment?] = []
        for reading in readings { attachments.append(await reading.value) }
        return attachments
    }

    private static func attachment(of provider: NSItemProvider, kind: PastedContentKind) async -> PastedAttachment? {
        switch kind {
        case .picture(let type, let fileExtension):
            let stem = suggestedStem(of: provider, fileExtension: fileExtension)
            guard let data = await dataRepresentation(of: provider, type: type) else { return nil }
            return PastedAttachment(data: data, stem: stem ?? WorkspaceModel.pastedImageStem(), fileExtension: fileExtension)
        case .convertedPicture(let type):
            let stem = suggestedStem(of: provider, fileExtension: type.preferredFilenameExtension ?? "")
            guard let data = await dataRepresentation(of: provider, type: type) else { return nil }
            let converted = await Task.detached(priority: .userInitiated) { convertedPicture(data) }.value
            return PastedAttachment(data: converted?.data ?? data, stem: stem ?? WorkspaceModel.pastedImageStem(),
                                    fileExtension: converted?.fileExtension ?? type.preferredFilenameExtension ?? "jpg")
        case .file(let type):
            return await file(of: provider, type: type)
        case .fileAddress:
            return await fileAtAddress(of: provider)
        case .vaultItem, .text:
            return nil
        }
    }

    /// The name the item's app suggests, without the extension of a file of type `fileExtension`; nil when it suggests none.
    private static func suggestedStem(of provider: NSItemProvider, fileExtension: String) -> String? {
        provider.suggestedName.map { name in DroppedFileStaging.nameStem(of: name, fileExtension: fileExtension) }
    }

    private static func dataRepresentation(of provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in continuation.resume(returning: data) }
        }
    }

    /// Any other file, such as a PDF, a recording or a Word document, keeps its own format.
    private static func file(of provider: NSItemProvider, type: UTType) async -> PastedAttachment? {
        let suggestedName = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { location, _ in
                // The system removes its file when this handler returns, so it is read here.
                guard let location, let data = try? Data(contentsOf: location, options: .mappedIfSafe) else { // Unreadable: reported by the caller.
                    continuation.resume(returning: nil)
                    return
                }
                let typeExtension = type.preferredFilenameExtension ?? ""
                let suggestedExtension = suggestedName.map { name in DroppedFileStaging.nameExtension(of: name, fileExtension: typeExtension) } ?? ""
                let fileExtension = !location.pathExtension.isEmpty ? location.pathExtension
                    : !suggestedExtension.isEmpty ? suggestedExtension : typeExtension.isEmpty ? "bin" : typeExtension
                let stem = suggestedName.map { name in DroppedFileStaging.nameStem(of: name, fileExtension: fileExtension) }
                    ?? location.deletingPathExtension().lastPathComponent
                continuation.resume(returning: PastedAttachment(data: data, stem: stem, fileExtension: fileExtension))
            }
        }
    }

    /// The file at the address an item offers.
    private static func fileAtAddress(of provider: NSItemProvider) async -> PastedAttachment? {
        guard let location = await address(of: provider), location.isFileURL else { return nil }
        return await attachment(atFileAddress: location, suggestedStem: suggestedStem(of: provider, fileExtension: location.pathExtension))
    }

    /// The file at `location`, read with the access its app granted. A picture Obsidian does not show is converted (`convertedPicture`).
    static func attachment(atFileAddress location: URL, suggestedStem: String?) async -> PastedAttachment? {
        await Task.detached(priority: .userInitiated) { () -> PastedAttachment? in
            let hasAccess = location.startAccessingSecurityScopedResource()
            defer { if hasAccess { location.stopAccessingSecurityScopedResource() } }
            guard let data = try? SteadyFileBytes.read(location) else { return nil } // Unreadable: reported by the caller.
            let stem = suggestedStem ?? location.deletingPathExtension().lastPathComponent
            let fileExtension = location.pathExtension
            guard let pictureExtension = PastedContentClassifier.pictureExtension(forFileExtension: fileExtension) else {
                return PastedAttachment(data: data, stem: stem, fileExtension: fileExtension.isEmpty ? "bin" : fileExtension)
            }
            // A picture Obsidian shows keeps its bytes; another, such as a HEIC photo, becomes a JPEG.
            if pictureExtension != "jpg" || UTType(filenameExtension: fileExtension)?.conforms(to: .jpeg) == true {
                return PastedAttachment(data: data, stem: stem, fileExtension: pictureExtension)
            }
            guard let converted = convertedPicture(data) else { return PastedAttachment(data: data, stem: stem, fileExtension: fileExtension) }
            return PastedAttachment(data: converted.data, stem: stem, fileExtension: converted.fileExtension)
        }.value
    }

    /// The text of an item, or the address of a web link that offers no text; nil when it offers neither.
    static func text(of provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: String.self) {
            let text = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
            }
            if let text { return text }
        }
        return await address(of: provider)?.absoluteString
    }

    /// The address an item offers as a link, which can be a file's: nil when it offers none. An
    /// app that offers a file's address as the plain text of its address is read too.
    static func address(of provider: NSItemProvider) async -> URL? {
        if provider.canLoadObject(ofClass: URL.self) {
            let location = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { location, _ in continuation.resume(returning: location) }
            }
            if let location { return location }
        }
        guard let addressType = provider.registeredContentTypes.first(where: { type in type.conforms(to: .url) }) else { return nil }
        guard let data = await dataRepresentation(of: provider, type: addressType) else { return nil }
        return URL(dataRepresentation: data, relativeTo: nil)
    }

    /// A picture in another format, such as HEIC, as a JPEG, or as a PNG when it has transparency, which a JPEG shows black;
    /// nil when it is no picture UIKit reads.
    nonisolated private static func convertedPicture(_ data: Data) -> (data: Data, fileExtension: String)? {
        if let pngData = PictureFileEncoding.pngContents(ofPictureWithTransparency: data) { return (pngData, "png") }
        return UIImage(data: data)?.jpegData(compressionQuality: 0.9).map { jpegData in (jpegData, "jpg") }
    }
}
#endif
