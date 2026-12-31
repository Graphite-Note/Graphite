/**
 * File: LibraryDropReader.swift
 * -----------------------------
 * Layer: UI
 * Description: Reads what a drop on the library carries from its item providers.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
#endif
import Foundation
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteApple

/// A file dropped from another app (Files, the Finder, Photos, Safari, Mail), ready to be
/// copied into the vault. The source is never moved or changed.
struct DroppedFile: Equatable {
    let location: URL
    /// The folder holding a staged copy, which is removed once the import ends; nil for the
    /// original file, which stays where it is.
    let stagingFolder: URL?
}

/// Files dropped from other apps, waiting to be imported.
struct DroppedFileBatch {
    let files: [DroppedFile]

    var locations: [URL] { files.map(\.location) }

    /// The files of the batch at `locations`, and the others.
    func split(at locations: [URL]) -> (atLocations: DroppedFileBatch, others: DroppedFileBatch) {
        let splitLocations = Set(locations)
        return (DroppedFileBatch(files: files.filter { file in splitLocations.contains(file.location) }),
                DroppedFileBatch(files: files.filter { file in !splitLocations.contains(file.location) }))
    }

    /// Removes the staged copies; the originals are not touched.
    func discard() {
        DroppedFileStaging.discard(files.compactMap(\.stagingFolder))
    }
}

/// What one item of a drop is.
enum LibraryDropSource: Equatable {
    /// A vault path, as `VaultItemTransfer` carries it: an item dragged from the library or the sidebar.
    case vaultItem(String)
    case file(DroppedFile)
}

/// Reads what a drop carries from its item providers. The item providers are the system's own
/// answer to what each dragged item can be, so this decides by their types:
/// - a vault item of Graphite (it moves; it also offers its file to other apps, which this ignores);
/// - a file address, as the Finder offers files (taken in place, never copied twice);
/// - a file by its own type, as Files, Photos and Mail offer them (copied to a staging folder
///   under the name the app suggests);
/// - not a web address, and not text without a file name: dropping a link or a selection
///   creates nothing.
/// Item providers are not `Sendable`, so reading stays on the main actor; the loading itself
/// runs on the system's queues.
@MainActor
enum LibraryDropReader {
    /// What a drop may carry at all; the providers are examined after this.
    static let acceptedTypes: [UTType] = [.item]

    /// Whether any provider holds something `read` can use, so a drop of a link only is refused at once.
    static func canRead(_ providers: [NSItemProvider]) -> Bool {
        providers.contains { provider in isVaultItem(provider) || isFileAddress(provider) || importableType(of: provider) != nil }
    }

    /// - Parameter vaultRoot: The vault dropped into. An item of another window's vault is a
    ///   file from outside to it: copied in, rather than moving whatever has that path here.
    /// - Parameter draggedFileAddresses: The addresses the drag's own pasteboard gives (`PDFPageListDropReader`), for a drop
    ///   that links the vault's files where they are: such a file is given as the vault's item, without reading it.
    /// - Parameter webPicture: The picture of a web page the drag carries (`draggedWebPicture()`), taken in place of its provider.
    static func read(_ providers: [NSItemProvider], vaultRoot: URL? = nil, draggedFileAddresses: [URL] = [],
                     webPicture: Task<[DroppedFile], Never>? = nil) async -> [LibraryDropSource] {
        if let webPicture { return await webPicture.value.map { file in .file(file) } }
        // The addresses are in the items' order; with an item that has none, which is whose is not known.
        let addresses: [URL?] = draggedFileAddresses.count == providers.count ? draggedFileAddresses : providers.map { _ in nil }
        // Every item starts loading at once: loaded one after another, the later items of a Finder drop on the
        // reading view came back empty once the drag had ended, and only the first files of the drop were added.
        let readings = zip(providers, addresses).map { provider, address in
            Task { () -> LibraryDropSource? in
                if let address, let vaultRoot, !isVaultItem(provider), let path = WorkspaceModel.vaultFile(at: address, inVaultAt: vaultRoot) {
                    return .vaultItem(path.rawValue)
                }
                return await source(of: provider, vaultRoot: vaultRoot)
            }
        }
        var sources: [LibraryDropSource] = []
        for reading in readings {
            if let source = await reading.value { sources.append(source) }
        }
        return sources
    }

    /// Starts reading the picture of a web page a drag over the Mac's windows carries (`MacDroppedFiles.startReadingWebPicture`);
    /// nil for any other drag, and on the iPad, whose item providers load it. To be called while the drop is performed.
    static func draggedWebPicture() -> Task<[DroppedFile], Never>? {
        #if os(macOS)
        MacDroppedFiles.startReadingWebPicture(from: NSPasteboard(name: .drag))
        #else
        nil
        #endif
    }

    private static func source(of provider: NSItemProvider, vaultRoot: URL?) async -> LibraryDropSource? {
        if isVaultItem(provider) {
            guard let transfer = await vaultItem(of: provider) else { return nil }
            if transfer.isFromAnotherVault(than: vaultRoot) {
                return transfer.sourceLocation.map { location in .file(DroppedFile(location: location, stagingFolder: nil)) }
            }
            return .vaultItem(transfer.path)
        }
        if isFileAddress(provider) {
            return await fileAddress(of: provider).map { location in .file(DroppedFile(location: location, stagingFolder: nil)) }
        }
        if let type = importableType(of: provider), let file = await stagedFile(of: provider, type: type) { return .file(file) }
        return nil
    }

    // MARK: Deciding

    private static func isVaultItem(_ provider: NSItemProvider) -> Bool {
        provider.hasItemConformingToTypeIdentifier(UTType.graphiteVaultItem.identifier)
    }

    private static func isFileAddress(_ provider: NSItemProvider) -> Bool {
        provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
    }

    /// Picture types Obsidian shows everywhere, taken before another representation of the
    /// same picture: Photos offers a photo as HEIC and as JPEG, and Obsidian shows no HEIC.
    private static let widelyShownPictureTypes: [UTType] = [.png, .jpeg, .gif, .webP]

    /// The types a dragged selection of text is offered as. A file of a text type is offered by its own type (a CSV,
    /// Markdown, JSON): SwiftUI hands a file the Finder drags on the Mac's reading view by its content type alone, with no
    /// address and no name (HUNT-395), so such a type is a file even unnamed.
    private static let selectionTextTypes: [UTType] = [.text, .plainText, .utf8PlainText, .utf16PlainText, .utf16ExternalPlainText,
                                                        .rtf, .rtfd, .flatRTFD, .html]

    /// The type to import a file by: data or a folder that is not an address, and not a selection's
    /// text type unless the provider names a file (a dragged selection of text has no name); failing
    /// that, any other type of an item its app names.
    static func importableType(of provider: NSItemProvider) -> UTType? {
        if provider.registeredContentTypes.contains(where: { type in type.conforms(to: .image) }),
           let pictureType = widelyShownPictureTypes.first(where: { type in provider.registeredContentTypes.contains(type) }) {
            return pictureType
        }
        let types = provider.registeredContentTypes.filter { type in
            !type.conforms(to: .url) && type != .graphiteVaultItem && !UTType.ofGraphitesOwnDrags.contains(type)
        }
        if let type = types.first(where: { type in
            if selectionTextTypes.contains(type) { return provider.suggestedName != nil }
            if type.conforms(to: .text) { return true }
            return type.conforms(to: .data) || type.conforms(to: .directory) || type.conforms(to: .package)
        }) {
            return type
        }
        // An app's own file type that declares no conformance (a campus or messaging app's
        // document, or a dynamic type the system made up for it) is still a file when the app
        // names it.
        guard provider.suggestedName != nil else { return nil }
        return types.first { type in !selectionTextTypes.contains(type) }
    }

    // MARK: Loading

    private static func vaultItem(of provider: NSItemProvider) async -> VaultItemTransfer? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.graphiteVaultItem.identifier) { data, _ in
                let transfer = data.flatMap { encoded in try? JSONDecoder().decode(VaultItemTransfer.self, from: encoded) } // An unreadable item moves nothing.
                continuation.resume(returning: transfer)
            }
        }
    }

    private static func fileAddress(of provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { location, _ in
                // An address that cannot be read imports nothing.
                continuation.resume(returning: location?.isFileURL == true ? location : nil)
            }
        }
    }

    /// A copy of the provided file under the name its app suggests, with the extension its type has.
    private static func stagedFile(of provider: NSItemProvider, type: UTType) async -> DroppedFile? {
        let suggestedName = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { location, _ in
                // The system removes its file when this handler returns, so the copy is made here.
                let fileExtension = type.preferredFilenameExtension
                let staged = location.flatMap { file in
                    try? DroppedFileStaging.stage(file, namedAfter: suggestedName, fileExtension: fileExtension) // Not copied: not imported.
                }
                guard let staged else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: DroppedFile(location: staged.copy, stagingFolder: staged.folder))
            }
        }
    }
}
