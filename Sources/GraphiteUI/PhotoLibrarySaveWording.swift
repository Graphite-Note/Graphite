/**
 * File: PhotoLibrarySaveWording.swift
 * -----------------------------------
 * Layer: UI
 * Description: The words the person reads around Save All Images to Photos: how many images went to Photos, what was left
 *              out, which failed, and why Graphite may not add to the photo library.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// The sentences of Save All Images to Photos and Save Image to Photos, from the facts its Core and Apple parts report.
enum PhotoLibrarySaveWording {
    /// How many images a sentence names; the others are counted.
    static let namedImageLimit = 5

    /// The banner when a save is asked for while another runs, in this window or another.
    static let alreadySavingNotice = "Images are still being saved to Photos. Try again once they are saved."

    /// The banner while the images are added.
    static func progressNotice(imageCount: Int) -> String {
        "Saving \(images(imageCount)) to Photos…"
    }

    /// The banner when the note embeds no image Photos takes.
    static func nothingToSaveNotice(for selection: PhotoLibraryPictures.Selection) -> String {
        // With SVG images only, the sentence on what was left out says why nothing went: "This note embeds no images Photos
        // takes. Photos takes no SVG images…" said it twice.
        let opening = selection.unsupportedPictures.isEmpty ? "This note embeds no images." : "Nothing was saved to Photos."
        return sentences(opening, leftOut(unsupportedPictures: selection.unsupportedPictures, missingEmbedCount: selection.missingEmbedCount))
    }

    /// The banner after a save: how many images went to Photos, then what was left out; nil when none went.
    static func notice(for report: PhotoLibrarySaveReport) -> String? {
        guard !report.addedPictures.isEmpty else { return nil }
        return sentences("Saved \(images(report.addedPictures.count)) to Photos.",
                         leftOut(unsupportedPictures: report.unsupportedPictures, missingEmbedCount: report.missingEmbedCount))
    }

    /// The alert when images were tried and not added; nil when every image tried was added.
    static func failureMessage(for report: PhotoLibrarySaveReport) -> String? {
        var failures: [String] = []
        if !report.unreadablePictures.isEmpty {
            failures.append("Graphite could not read \(names(report.unreadablePictures)). "
                            + "A file too large to read, or one iCloud has not downloaded, is not saved to Photos.")
        }
        if !report.refusedPictures.isEmpty {
            failures.append("Photos did not take \(names(report.refusedPictures)).")
        }
        return failures.isEmpty ? nil : failures.joined(separator: " ")
    }

    /// The alert when Graphite may not add to the photo library: refused by the person, or restricted on the device.
    static func accessMessage(refusedAs access: PhotoLibraryAddAccess) -> String {
        switch access {
        case .restricted:
            "Adding images to the photo library is restricted on this device."
        case .notAsked, .refused, .granted:
            "Graphite may not add images to your photo library. Allow it in Settings › Privacy & Security › Photos › Graphite."
        }
    }

    /// The sentences on what was left out: images Photos does not take, and embeds that name no file.
    private static func leftOut(unsupportedPictures: [VaultPath], missingEmbedCount: Int) -> [String] {
        var leftOutSentences: [String] = []
        if !unsupportedPictures.isEmpty {
            leftOutSentences.append("Photos takes no SVG images, so \(names(unsupportedPictures)) "
                                    + (unsupportedPictures.count == 1 ? "was" : "were") + " left out.")
        }
        if missingEmbedCount > 0 {
            leftOutSentences.append(missingEmbedCount == 1 ? "1 embed names no file in the vault." : "\(missingEmbedCount) embeds name no file in the vault.")
        }
        return leftOutSentences
    }

    private static func sentences(_ opening: String, _ followingSentences: [String]) -> String {
        ([opening] + followingSentences).joined(separator: " ")
    }

    private static func images(_ count: Int) -> String {
        count == 1 ? "1 image" : "\(count) images"
    }

    /// The images' file names in quotation marks, the first `namedImageLimit` of them, then how many more.
    private static func names(_ paths: [VaultPath]) -> String {
        let namedPaths = paths.prefix(namedImageLimit).map { path in "“\(path.name)”" }.joined(separator: ", ")
        let unnamedCount = paths.count - min(paths.count, namedImageLimit)
        return unnamedCount > 0 ? "\(namedPaths) and \(unnamedCount) more" : namedPaths
    }
}
