/**
 * File: FilesAppLink.swift
 * ------------------------
 * Layer: UI
 * Description: The address that opens a folder in the Files app, and the words that say where a vault's folder is: its
 *              place as Files shows it, with the vault's own name last.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore

/// Where a vault's files are, for Settings: what to read and what opens it in Files.
enum FilesAppLink {
    /// The folder's address in the Files app: its file address with the scheme `shareddocuments`, which Files opens at the
    /// folder (an iCloud Drive folder, a folder of Graphite's own, or one of a file provider). Nil for a folder that is
    /// not a file address.
    static func url(forFolderAt folder: URL) -> URL? {
        guard folder.isFileURL, var components = URLComponents(url: folder.standardizedFileURL, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = "shareddocuments"
        return components.url
    }

    /// "iCloud Drive › Graphite › Recipes": the place of `vault`'s folder as Files shows it, ending with the folder's name.
    static func readablePlace(of vault: KnownVault, readableLocation: String) -> String {
        readableLocation.isEmpty ? vault.name : readableLocation + " › " + vault.name
    }
}
