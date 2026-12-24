/**
 * File: GuideVaultCopy.swift
 * --------------------------
 * Layer: UI
 * Description: The reader's own copy of the Graphite Guide vault, made in Graphite's Documents folder from the pack.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// The Graphite Guide vault the reader opens is a copy of the downloaded pack (`GuideVaultPack`) in Graphite's own
/// Documents folder (On My iPad › Graphite in Files), so they can change, tick and draw in it freely while the pack stays
/// as it came. The copy is made the first time, then the same copy opens; a fresh copy, when asked for, goes beside the
/// old one under a free name ("Graphite Guide 2"), so nothing the reader wrote is ever deleted. The pack's revision
/// and file names the copy was made from are kept in the device's settings, not in the vault, so a newer pack can be
/// brought into it (`GuideVaultCopyUpdate`). The guide of another device has a copy of its own ("Graphite Guide for
/// iPad"), made when the reader asks for that guide.
struct GuideVaultCopy {
    static let folderName = "Graphite Guide"
    /// The name of the folder of the copy the Guide opens, in Graphite's Documents folder.
    static let copyNameKey = "GraphiteGuideVaultCopyName"
    /// The revision of the pack the copy was made from or last brought up to.
    static let copyRevisionKey = "GraphiteGuideVaultCopyRevision"
    /// The names of that pack's files, so a note the reader deleted is not brought back.
    static let copyFileNamesKey = "GraphiteGuideVaultCopyFileNames"
    /// The SHA-256 of that pack's files by name, so a version the reader was shown is not brought again.
    static let copyFileHashesKey = "GraphiteGuideVaultCopyFileHashes"
    /// The pack's own marker (`AddOnPackStore`), which is not part of the vault.
    static let packMarkerFileName = ".graphite-installed"

    /// "Graphite Guide" for the device's own guide, "Graphite Guide for iPad" for another device's.
    let firstName: String
    /// What the settings' names end in: nothing for the device's own guide.
    private let keySuffix: String
    let documentsFolder: URL
    let defaults: UserDefaults

    init(of device: GuideDevice, on ownDevice: GuideDevice, documentsFolder: URL, defaults: UserDefaults) {
        firstName = device == ownDevice ? Self.folderName : "\(Self.folderName) for \(device.name)"
        keySuffix = device == ownDevice ? "" : "-" + device.rawValue
        self.documentsFolder = documentsFolder
        self.defaults = defaults
    }

    /// The folder name of the copy made before, or nil when there is none or the reader removed it.
    func existingCopyName() -> String? {
        guard let name = defaults.string(forKey: Self.copyNameKey + keySuffix) else { return nil }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: documentsFolder.appendingPathComponent(name, isDirectory: true).path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue ? name : nil
    }

    /// The revision of the pack the copy came from, or nil for a copy made before revisions were recorded.
    func recordedRevision() -> String? { defaults.string(forKey: Self.copyRevisionKey + keySuffix) }

    /// The file names of the pack the copy came from, or nil for a copy made before they were recorded.
    func recordedFileNames() -> Set<String>? { defaults.stringArray(forKey: Self.copyFileNamesKey + keySuffix).map(Set.init) }

    /// The SHA-256 of each file of that pack, or nil for a copy last made or brought up before they were recorded.
    func recordedFileHashes() -> [String: String]? { defaults.dictionary(forKey: Self.copyFileHashesKey + keySuffix) as? [String: String] }

    /// Remembers that the copy holds `pack` now, after it was made or brought up to it.
    func record(_ pack: AddOnPack) {
        defaults.set(pack.revision, forKey: Self.copyRevisionKey + keySuffix)
        defaults.set(pack.files.map(\.name), forKey: Self.copyFileNamesKey + keySuffix)
        defaults.set(Dictionary(pack.files.map { file in (file.name, file.sha256) }) { first, _ in first }, forKey: Self.copyFileHashesKey + keySuffix)
    }

    /// Copies the pack's folder into the Documents folder under the first free name, without the pack's marker, and
    /// remembers it as the copy to open, made from `pack`. Returns the copy's folder name. The copy is made aside and
    /// moved in whole: a full disk, or Graphite quit in the middle, leaves no half vault that the next try goes beside
    /// as "Graphite Guide 2", and a folder that took the name meanwhile is left alone.
    func makeCopy(of pack: AddOnPack, from packFolder: URL) throws -> String {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: documentsFolder, withIntermediateDirectories: true)
        let stagingFolder = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: documentsFolder, create: true)
        defer { try? fileManager.removeItem(at: stagingFolder) } // the system clears what stays of it
        let stagedCopy = stagingFolder.appendingPathComponent(Self.folderName, isDirectory: true)
        try fileManager.copyItem(at: packFolder, to: stagedCopy)
        let marker = stagedCopy.appendingPathComponent(Self.packMarkerFileName)
        if fileManager.fileExists(atPath: marker.path) { try fileManager.removeItem(at: marker) }
        let name = freeName()
        try fileManager.moveItem(at: stagedCopy, to: documentsFolder.appendingPathComponent(name, isDirectory: true))
        defaults.set(name, forKey: Self.copyNameKey + keySuffix)
        record(pack)
        return name
    }

    /// `firstName`, or with a 2, 3… when that name is taken by any file or folder.
    private func freeName() -> String {
        var number = 1
        var name = firstName
        while FileManager.default.fileExists(atPath: documentsFolder.appendingPathComponent(name).path) {
            number += 1
            name = "\(firstName) \(number)"
        }
        return name
    }
}
