/**
 * File: VaultStoreTemplateLibrary.swift
 * -------------------------------------
 * Layer: Core
 * Description: Reading and changing the vault's Templates folder: listing its covers, paper and note templates, saving
 *              one into a group, groups, renames and moves, and the one move of the paper templates Graphite kept in
 *              `.obsidian/graphite-templates`.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation

/// The vault's Templates folder (see `TemplateLibraryLayout`).
extension VaultStore {
    /// The group paper templates that were hidden in My Templates move into.
    public static let hiddenLegacyTemplatesGroup = "Hidden"

    /// The Templates folder: the one Obsidian's Templates settings name, or `Templates`. Throws when the settings file
    /// exists and cannot be read.
    public func templateLibraryFolder() throws -> VaultPath {
        TemplateLibraryLayout.folder(for: try templateSettingsInTurn())
    }

    /// Lists the library in `folder`, off the store's actor: every template sorted by kind, group and name, and the
    /// folders each kind can save into. A missing folder is an empty library.
    public nonisolated func templateLibrary(in folder: VaultPath) async throws -> TemplateLibraryContents {
        try Self.listTemplateLibrary(in: folder, root: root)
    }

    nonisolated static func listTemplateLibrary(in folder: VaultPath, root: URL) throws -> TemplateLibraryContents {
        var templates: [TemplateLibraryEntry] = []
        var groupNames: [TemplateKind: [String]] = [:]
        var isIncomplete = false
        var pendingFolders: [(path: VaultPath, depth: Int)] = [(folder, 0)]
        var nextFolderIndex = 0
        while nextFolderIndex < pendingFolders.count {
            let (directory, depth) = pendingFolders[nextFolderIndex]
            nextFolderIndex += 1
            let children: [VaultEntry]
            do {
                children = try VaultFolderReader.children(of: directory, in: root, sortedBy: .alphabetical)
            } catch where directory == folder && isMissingFolder(error) {
                return .empty(folder: folder)
            } catch where directory != folder {
                // A subfolder that vanished or cannot be read is left out; the library itself must be readable.
                isIncomplete = true
                continue
            }
            for child in children {
                let relativePath = child.path.relativePath(from: folder)
                if child.isDirectory {
                    guard depth < TemplateLibraryContents.maximumFolderDepth else { isIncomplete = true; continue }
                    for kind in TemplateKind.allCases {
                        if let group = TemplateLibraryLayout.group(ofFolderAt: relativePath, for: kind) { groupNames[kind, default: []].append(group) }
                    }
                    pendingFolders.append((child.path, depth + 1))
                } else if let (kind, group) = TemplateLibraryLayout.classify(relativePath: relativePath) {
                    guard templates.count < TemplateLibraryContents.maximumFileCount else { isIncomplete = true; continue }
                    templates.append(TemplateLibraryEntry(path: child.path, kind: kind, group: group))
                }
            }
        }
        return TemplateLibraryContents(folder: folder, templates: templates, groupNames: groupNames, isIncomplete: isIncomplete)
    }

    /// Whether listing a folder failed because there is no folder (or a file has its name).
    private nonisolated static func isMissingFolder(_ error: Error) -> Bool {
        let code = (error as? CocoaError)?.code
        return code == .fileReadNoSuchFile || code == .fileNoSuchFile || code == .fileReadUnknown
    }

    /// The Templates folder, written to Obsidian's Templates settings when they name none, so that Obsidian lists the note
    /// templates Graphite saves there.
    func adoptTemplateLibraryFolder() throws -> VaultPath {
        var settings = try templateSettingsInTurn()
        if let folder = settings.folderPath { return folder }
        settings.folder = TemplateLibraryLayout.defaultFolderName
        try saveTemplateSettings(settings)
        return TemplateLibraryLayout.defaultFolder
    }

    /// Keeps `templateData` as a template of `kind` in `group`, named `name` (made free with a number when taken), with
    /// `fileExtension`. Returns where it went. The Templates folder and the group's folders are made when missing.
    public func saveTemplate(_ templateData: Data, kind: TemplateKind, group: String, named name: String, fileExtension: String) throws -> VaultPath {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = FileNameRules.problem(with: trimmedName, isNote: kind == .note) { throw GraphiteError.unavailable(problem) }
        let directory = try TemplateLibraryLayout.directory(for: kind, group: group, in: adoptTemplateLibraryFolder())
        try createDirectory(directory)
        let path = try uniquePath(directory: directory, stem: trimmedName, extension: fileExtension)
        _ = try save(templateData, at: path, expecting: .absent)
        return path
    }

    /// Makes an empty group for templates of `kind`: a folder under `Covers`, `Paper` or the Templates folder. Returns the group.
    public func createTemplateGroup(named name: String, kind: TemplateKind) throws -> String {
        let parent = try TemplateLibraryLayout.directory(for: kind, group: "", in: adoptTemplateLibraryFolder())
        try createDirectory(parent)
        return try createFolder(named: name, in: parent).name
    }

    /// Moves a template into another group of its kind, under a free name there. Returns its new path.
    public func moveTemplate(_ template: TemplateLibraryEntry, toGroup group: String, in folder: VaultPath) throws -> VaultPath {
        let directory = try TemplateLibraryLayout.directory(for: template.kind, group: group, in: folder)
        guard directory != template.path.parent else { return template.path }
        try createDirectory(directory)
        let destination = try uniquePath(directory: directory, stem: template.name, extension: template.path.fileExtension)
        try moveOnActor(template.path, to: destination)
        return destination
    }

    /// Renames a template in its group, keeping its extension. Never replaces another file.
    public func renameTemplate(_ template: TemplateLibraryEntry, to name: String) throws -> VaultPath {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = FileNameRules.problem(with: trimmedName, isNote: template.kind == .note) { throw GraphiteError.unavailable(problem) }
        let destination = try template.path.parent.appending(trimmedName + "." + template.path.fileExtension)
        guard destination != template.path else { return template.path }
        try moveOnActor(template.path, to: destination)
        return destination
    }

    /// Moves the paper templates Graphite kept in `.obsidian/graphite-templates/` (My Templates, until 2026-12-11) into the
    /// library's `Paper` folder, those that were hidden into `Paper/Hidden`, keeping their names (a number is added when a
    /// different file has the name). A PDF whose copy is already there, as when another device moved it first, is removed.
    /// The arrangement file goes when it was read, and the folder when nothing else is left in it. Returns how many templates were moved.
    @discardableResult
    public func moveLegacyPaperTemplatesIntoLibrary() throws -> Int {
        let legacyDirectory = try VaultPath(MyPaperTemplateList.directory)
        guard try fileExists(legacyDirectory) else { return 0 }
        let fileNames = try VaultFolderReader.namesInConfigurationFolder(legacyDirectory, root: root)
        let pdfNames = fileNames.filter { fileName in
            !fileName.hasPrefix(".") && (fileName as NSString).pathExtension.lowercased() == MyPaperTemplateList.fileExtension
        }
        let arrangementPath = try VaultPath(MyPaperTemplateList.configurationPath)
        // An arrangement this build cannot read hides nothing: every template moves to the top group, and the file stays.
        let arrangement = try? MyPaperTemplateList(configurationData: configurationData(at: MyPaperTemplateList.configurationPath)) // See above.
        let hiddenFileNames = arrangement?.hiddenFileNames ?? []
        var movedCount = 0
        if !pdfNames.isEmpty {
            let folder = try adoptTemplateLibraryFolder()
            for fileName in pdfNames {
                let group = hiddenFileNames.contains(fileName) ? Self.hiddenLegacyTemplatesGroup : ""
                let directory = try TemplateLibraryLayout.directory(for: .paper, group: group, in: folder)
                try createDirectory(directory)
                let source = try legacyDirectory.appending(fileName)
                var destination = try directory.appending(fileName)
                if try fileExists(destination) {
                    if haveSameContents(source, destination) {
                        _ = try delete(source, method: .permanent)
                        continue
                    }
                    destination = try uniquePath(directory: directory, stem: source.stem, extension: MyPaperTemplateList.fileExtension)
                }
                try moveOnActor(source, to: destination)
                movedCount += 1
            }
        }
        if arrangement != nil, try fileExists(arrangementPath) { _ = try delete(arrangementPath, method: .permanent) }
        let leftNames = try VaultFolderReader.namesInConfigurationFolder(legacyDirectory, root: root).filter { fileName in fileName != ".DS_Store" }
        if leftNames.isEmpty { _ = try delete(legacyDirectory, method: .permanent) }
        return movedCount
    }

    /// Whether two templates hold the same bytes; a template is a page, read whole up to a bound.
    private func haveSameContents(_ firstPath: VaultPath, _ secondPath: VaultPath) -> Bool {
        guard let first = try? read(firstPath, maximumBytes: Self.maximumLegacyTemplateBytes), // Unreadable or too large: kept apart.
              let second = try? read(secondPath, maximumBytes: Self.maximumLegacyTemplateBytes) else { return false } // As above.
        return first.data == second.data
    }

    /// The largest template compared byte for byte; larger ones are kept under a free name instead.
    private static let maximumLegacyTemplateBytes = 256 * 1_048_576
}
