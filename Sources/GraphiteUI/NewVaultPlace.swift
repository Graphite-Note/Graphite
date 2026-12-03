/**
 * File: NewVaultPlace.swift
 * -------------------------
 * Layer: UI
 * Description: Where New Vault puts a new vault's folder: Graphite's folder in iCloud Drive, Graphite's folder on the
 *              device, or a folder the person picked.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import Foundation

/// Where New Vault puts the vault's folder.
enum NewVaultPlace: Hashable {
    /// Graphite's folder in iCloud Drive ("iCloud Drive › Graphite"), which keeps the vault on
    /// the person's other devices.
    case applicationICloudDocuments
    /// Graphite's folder on this device ("On My iPad › Graphite"); iOS only, as the Mac hides it.
    case applicationDocuments
    /// A folder the person picked.
    case pickedFolder(URL)

    /// Graphite's folder on the device can hold a vault only on iOS: the Mac hides an app's
    /// Documents folder from Finder.
    static var offersApplicationDocuments: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    /// The places New Vault lists, in order: Graphite's iCloud Drive folder first when iCloud
    /// is available, then Graphite's folder on the device, then the folder picked, if any.
    static func choices(isApplicationICloudFolderAvailable: Bool, selection: NewVaultPlace?) -> [NewVaultPlace] {
        var choices: [NewVaultPlace] = []
        if isApplicationICloudFolderAvailable { choices.append(.applicationICloudDocuments) }
        if offersApplicationDocuments { choices.append(.applicationDocuments) }
        if case .pickedFolder = selection, let selection { choices.append(selection) }
        return choices
    }

    /// The place New Vault starts with: iCloud Drive when available, as Obsidian stores a new
    /// vault in iCloud by default; else Graphite's folder on the device; nil on a Mac without
    /// iCloud, where a folder has to be picked.
    static func defaultPlace(isApplicationICloudFolderAvailable: Bool) -> NewVaultPlace? {
        if isApplicationICloudFolderAvailable { return .applicationICloudDocuments }
        return offersApplicationDocuments ? .applicationDocuments : nil
    }

    /// The place in the words Files and Finder use. `deviceName` is "iPad", "iPhone" or "Mac".
    func title(deviceName: String) -> String {
        switch self {
        case .applicationICloudDocuments: "iCloud Drive › Graphite"
        case .applicationDocuments: "On My \(deviceName) › Graphite"
        case .pickedFolder(let folder): folder.lastPathComponent
        }
    }
}
