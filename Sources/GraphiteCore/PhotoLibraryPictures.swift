/**
 * File: PhotoLibraryPictures.swift
 * --------------------------------
 * Layer: Core
 * Description: Which of a note's embedded pictures Save All Images to Photos adds to the photo library, the date a picture
 *              that records none is filed under, and what happened to each of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import Foundation

/// The pictures of a note that Save All Images to Photos adds to the photo library, decided from the files its picture
/// embeds resolve to: each file once, where the note embeds it first, in a format the photo library takes.
public enum PhotoLibraryPictures {
    /// The picture formats of the vault the photo library takes: every one but SVG, which holds drawing instructions
    /// rather than pixels.
    public static let fileExtensions: Set<String> = DocumentKind.imageFileExtensions.subtracting(["svg"])

    /// The largest picture file read to be added, in bytes: a larger file is reported as not read rather than held whole
    /// in memory.
    public static let maximumPictureBytes = 256 * 1024 * 1024

    /// What to add, and what is left out before anything is read.
    public struct Selection: Equatable, Sendable {
        /// The files to add, each once, in the order the note first embeds them.
        public let picturesToAdd: [VaultPath]
        /// Files the note embeds in a format the photo library does not take, each once.
        public let unsupportedPictures: [VaultPath]
        /// Embeds whose link names no file of the vault.
        public let missingEmbedCount: Int
    }

    /// The selection for a note's picture embeds in reading order, each the file its link resolves to, nil for a link
    /// that names no file of the vault.
    public static func selection(fromResolvedEmbeds resolvedEmbeds: [VaultPath?]) -> Selection {
        let distinctPictures = NotePictureEmbeds.distinctInOrder(resolvedEmbeds.compactMap { path in path })
        return Selection(picturesToAdd: distinctPictures.filter(isTaken),
                         unsupportedPictures: distinctPictures.filter { path in !isTaken(path) },
                         missingEmbedCount: resolvedEmbeds.count(where: { path in path == nil }))
    }

    /// The date the photo library files a picture under when its bytes record none, as a drawing or a screenshot: the
    /// earlier of the file's creation and its last change, since a copied file is often created after it was last
    /// changed. Nil when the file system knows neither, which leaves the photo library the moment of saving.
    public static func fileDate(of entry: VaultEntry) -> Date? {
        [entry.created, entry.modified].filter { date in date != .distantPast }.min()
    }

    /// Whether the photo library takes the picture at `path`, by its format.
    public static func isTaken(_ path: VaultPath) -> Bool {
        fileExtensions.contains(path.fileExtension)
    }
}

/// What happened to the pictures of one Save All Images to Photos, each picture in exactly one list.
public struct PhotoLibrarySaveReport: Equatable, Sendable {
    /// Pictures the photo library took, in the order they were added.
    public var addedPictures: [VaultPath] = []
    /// Pictures whose file could not be read, as one larger than `PhotoLibraryPictures.maximumPictureBytes` or one the
    /// cloud could not download.
    public var unreadablePictures: [VaultPath] = []
    /// Pictures the photo library did not take.
    public var refusedPictures: [VaultPath] = []
    /// Pictures left out before anything was read, in a format the photo library does not take.
    public let unsupportedPictures: [VaultPath]
    /// Embeds whose link names no file of the vault.
    public let missingEmbedCount: Int

    /// A report of nothing tried yet, with what `selection` left out.
    public init(selection: PhotoLibraryPictures.Selection) {
        unsupportedPictures = selection.unsupportedPictures
        missingEmbedCount = selection.missingEmbedCount
    }

    /// The pictures tried and not added: those not read, then those the photo library did not take.
    public var failedPictures: [VaultPath] { unreadablePictures + refusedPictures }
}
