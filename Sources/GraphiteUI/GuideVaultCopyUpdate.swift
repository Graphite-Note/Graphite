/**
 * File: GuideVaultCopyUpdate.swift
 * --------------------------------
 * Layer: UI
 * Description: Brings the reader's copy of the Graphite Guide vault up to a newer pack without losing what they wrote.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

/// The reader's copy of the Guide (`GuideVaultCopy`) was made from one pack; the app now pins a newer one. The update
/// tells the Guide's own files from the reader's by their SHA-256: a file whose bytes are the ones the pack has now, or
/// the ones an earlier pack had for that path (`earlierFiles`), was never changed by the reader (Docs/Guide-vault-todo.md,
/// section 7).
///
/// - A file new in the pack is added. A file the reader deleted from the copy is not brought back.
/// - An unchanged file the pack changed is replaced; an unchanged file the pack no longer has is removed, and so is a
///   folder of an earlier pack that is empty, also one an update before 2026-12-19 left (the guide of that day moved
///   `1 New to files` into `8 Files and other apps`, and the update kept the folder).
/// - A note the reader changed is kept, and the pack's version is written beside it ("Name (Guide update).md"), once for
///   each version: not when the pack the copy was brought up to before had the same one.
/// - The reader's own files, and settings in `.obsidian` the reader changed, are left as they are.
///
/// Where the volume finds a file under its name in any capitals, as a Mac's does, a page whose name changed only its
/// capitals between two packs is one page.
struct GuideVaultCopyUpdate {
    /// What the update did to one file of the copy.
    enum Change: Equatable {
        case added
        case replaced
        case removed
        /// The reader's version kept; the pack's version written at `besidePath`, relative to the copy.
        case keptWithNewVersionBeside(besidePath: String)
        /// A setting of the vault the reader changed, kept without a second version.
        case keptReadersSetting
    }

    /// The pack's folder, with its files at their paths.
    let packFolder: URL
    /// The reader's copy.
    let copyFolder: URL
    /// The files of the pack the app pins now.
    let files: [AddOnFile]
    /// Files of the packs pinned before, at a path and with bytes the current pack does not have.
    let earlierFiles: [AddOnFile]
    /// The names of the files of the pack the copy was made from or last brought up to, or nil for a copy made before
    /// they were recorded: then every file missing from the copy counts as new.
    let previousFileNames: Set<String>?
    /// The SHA-256 of each file of that pack, or nil for a copy brought up to it before they were recorded.
    let previousFileHashes: [String: String]?
    /// Whether the copy's volume can hold two files whose names differ only in capitals, as an iPad's can.
    private let volumeTellsCapitalsApart: Bool

    static let settingsFolderPrefix = ".obsidian/"
    static let besideSuffix = " (Guide update)"

    init(packFolder: URL, copyFolder: URL, files: [AddOnFile], earlierFiles: [AddOnFile], previousFileNames: Set<String>?,
         previousFileHashes: [String: String]? = nil) {
        self.packFolder = packFolder
        self.copyFolder = copyFolder
        self.files = files
        self.earlierFiles = earlierFiles
        self.previousFileNames = previousFileNames
        self.previousFileHashes = previousFileHashes
        // A volume that does not say is taken for one that does not: no page is removed under another page's name.
        volumeTellsCapitalsApart = (try? copyFolder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))? // see above
            .volumeSupportsCaseSensitiveNames ?? false
    }

    /// A file's name as two packs' names are compared: without its capitals, unless the copy's volume tells them apart.
    /// Taken as they are written, a folder the Guide renamed from "2 Topics" to "2 topics" is new and the old one dropped:
    /// both are the same folder on a Mac, whose pages the update then deleted.
    private func comparedName(_ name: String) -> String { volumeTellsCapitalsApart ? name : name.lowercased() }

    /// Applies the update, file by file in the order of their paths, and returns what changed. A file that cannot be
    /// written stops the update with its error; what was done before stays, and running it again finishes it.
    func apply() throws -> [String: Change] {
        let fileManager = FileManager.default
        var changes: [String: Change] = [:]
        let knownHashesByName = Dictionary(grouping: files + earlierFiles) { file in comparedName(file.name) }
            .mapValues { versions in Set(versions.map(\.sha256)) }
        let previousNames = Set((previousFileNames ?? []).map(comparedName))
        for file in files.sorted(by: { first, second in first.name < second.name }) {
            let destination = copyFolder.appendingPathComponent(file.name)
            guard fileManager.fileExists(atPath: destination.path) else {
                if !previousNames.contains(comparedName(file.name)) {
                    try place(file, at: destination)
                    changes[file.name] = .added
                }
                continue
            }
            guard let currentHash = DownloadedFileCheck.sha256(of: destination), currentHash != file.sha256 else { continue }
            let knownHashes = knownHashesByName[comparedName(file.name)] ?? []
            if knownHashes.contains(currentHash) {
                try place(file, at: destination)
                changes[file.name] = .replaced
            } else if file.name.hasPrefix(Self.settingsFolderPrefix) {
                changes[file.name] = .keptReadersSetting
            } else if isNewToReader(file, versionCount: knownHashes.count) {
                changes[file.name] = .keptWithNewVersionBeside(besidePath: try placeBeside(file))
            }
        }
        let currentNames = Set(files.map { file in comparedName(file.name) })
        for earlier in earlierFiles where !currentNames.contains(comparedName(earlier.name)) && changes[earlier.name] == nil {
            let location = copyFolder.appendingPathComponent(earlier.name)
            guard DownloadedFileCheck.sha256(of: location) == earlier.sha256 else { continue }
            try fileManager.removeItem(at: location)
            changes[earlier.name] = .removed
        }
        let currentFolders = Set(files.map { file in (file.name as NSString).deletingLastPathComponent })
        let droppedFolders = Set(earlierFiles.map { file in (file.name as NSString).deletingLastPathComponent }).subtracting(currentFolders)
        for folder in droppedFolders.sorted() { removeEmptyFolders(from: copyFolder.appendingPathComponent(folder, isDirectory: true)) }
        return changes
    }

    /// Whether the pack's version of a file the reader changed is one an update has not shown them yet: the pack the copy
    /// was made from or last brought up to had another one, or none.
    /// - Parameter versionCount: How many versions of the file the packs had so far, this one included.
    private func isNewToReader(_ file: AddOnFile, versionCount: Int) -> Bool {
        if let previousFileHashes {
            return !previousFileHashes.contains { name, hash in hash == file.sha256 && comparedName(name) == comparedName(file.name) }
        }
        guard previousFileNames?.contains(where: { name in comparedName(name) == comparedName(file.name) }) == true else { return true }
        // Only that pack's file names are known: a file with one version in every pack has nothing new, and a version
        // already beside the reader's was shown by the update that wrote it.
        return versionCount > 1 && !versionBeside(file).isAlreadyThere
    }

    /// Removes `start` when it holds nothing, then each folder above it left empty, up to the copy itself. A folder with
    /// anything in it, the reader's own notes or a hidden file, stays.
    private func removeEmptyFolders(from start: URL) {
        let fileManager = FileManager.default
        let copyPath = copyFolder.standardizedFileURL.path
        var folder = start.standardizedFileURL
        // A folder that cannot be listed or removed stays, as an empty folder in the sidebar at worst.
        while folder.path.hasPrefix(copyPath + "/"), (try? fileManager.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { // see above
            guard (try? fileManager.removeItem(at: folder)) != nil else { return } // see above
            folder = folder.deletingLastPathComponent()
        }
    }

    /// Copies the pack's file over `destination` in one step: written beside it first, then swapped in.
    private func place(_ file: AddOnFile, at destination: URL) throws {
        let fileManager = FileManager.default
        let source = packFolder.appendingPathComponent(file.name)
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fileManager.fileExists(atPath: destination.path) else { return try fileManager.copyItem(at: source, to: destination) }
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).guide-update")
        try fileManager.copyItem(at: source, to: staging)
        do {
            _ = try fileManager.replaceItemAt(destination, withItemAt: staging)
        } catch {
            try? fileManager.removeItem(at: staging) // best effort: the reader's file stays as it was
            throw error
        }
    }

    /// Writes the pack's version beside the reader's note, unless an earlier, interrupted run did. Returns its path
    /// relative to the copy.
    private func placeBeside(_ file: AddOnFile) throws -> String {
        let (path, isAlreadyThere) = versionBeside(file)
        if !isAlreadyThere { try place(file, at: copyFolder.appendingPathComponent(path)) }
        return path
    }

    /// Where the pack's version goes beside the reader's note, relative to the copy: under the first free
    /// "(Guide update)" name, or where it is already.
    private func versionBeside(_ file: AddOnFile) -> (path: String, isAlreadyThere: Bool) {
        let path = file.name as NSString
        let folder = path.deletingLastPathComponent, stem = (path.lastPathComponent as NSString).deletingPathExtension
        let fileExtension = path.pathExtension.isEmpty ? "" : "." + path.pathExtension
        var number = 1
        while true {
            let name = stem + Self.besideSuffix + (number == 1 ? "" : " \(number)") + fileExtension
            let besidePath = folder.isEmpty ? name : folder + "/" + name
            let location = copyFolder.appendingPathComponent(besidePath)
            if !FileManager.default.fileExists(atPath: location.path) { return (besidePath, false) }
            if DownloadedFileCheck.sha256(of: location) == file.sha256 { return (besidePath, true) }
            number += 1
        }
    }
}

/// The words the Guide shows once after an update: the new pages, how many were updated, and the notes whose changes
/// were kept with the new version beside them.
enum GuideVaultUpdateSummary {
    static let maximumPagesNamed = 6

    static func text(for changes: [String: GuideVaultCopyUpdate.Change]) -> String? {
        let notes = changes.filter { path, _ in path.hasSuffix(".md") && !path.hasPrefix(GuideVaultCopyUpdate.settingsFolderPrefix) }
        let added = notes.filter { _, change in change == .added }.keys.sorted(by: pageOrder)
        let updatedCount = notes.values.filter { change in change == .replaced }.count
        let kept = notes.compactMap { path, change -> (note: String, beside: String)? in
            guard case .keptWithNewVersionBeside(let besidePath) = change else { return nil }
            return (pageName(path), pageName(besidePath))
        }.sorted { first, second in first.note < second.note }
        var sentences: [String] = []
        if !added.isEmpty {
            // The main pages only, when there are some: a dashboard's own notes are counted, not named.
            let mainPages = added.filter { path in rank(path) == 0 }
            let namedPages = Array((mainPages.isEmpty ? added : mainPages).prefix(maximumPagesNamed))
            let named = namedPages.map(pageName).joined(separator: ", ")
            let more = added.count > namedPages.count ? " and \(added.count - namedPages.count) more" : ""
            sentences.append("The Guide has new pages: \(named)\(more).")
        }
        if updatedCount > 0 { sentences.append(updatedCount == 1 ? "1 page was updated." : "\(updatedCount) pages were updated.") }
        for keptNote in kept { sentences.append("Your changes to \(keptNote.note) were kept; the Guide's new version is \(keptNote.beside).") }
        if sentences.isEmpty { return nil }
        if added.isEmpty, kept.isEmpty { sentences.insert("The Guide was updated.", at: 0) }
        return sentences.joined(separator: " ")
    }

    /// A note's name without its folders or `.md`.
    private static func pageName(_ path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// The pages named first: a folder's own page ("Recipes/Recipes.md") and pages directly in a numbered section,
    /// before the notes inside a folder of examples; then in the order of their paths.
    private static func pageOrder(_ first: String, _ second: String) -> Bool {
        let firstRank = rank(first), secondRank = rank(second)
        return firstRank == secondRank ? first < second : firstRank < secondRank
    }

    private static func rank(_ path: String) -> Int {
        let components = path.split(separator: "/")
        let isFolderPage = components.count >= 2 && pageName(path) == String(components[components.count - 2])
        return components.count <= 2 || isFolderPage ? 0 : 1
    }
}
