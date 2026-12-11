/**
 * File: TemplateLibrary.swift
 * ---------------------------
 * Layer: Core
 * Description: The vault's Templates folder as one library of ordinary files: covers, paper and note templates,
 *              told apart by where they are, grouped by folder and ordered by name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import Foundation

/// What a file of the Templates folder is used as.
public enum TemplateKind: String, CaseIterable, Sendable, Identifiable {
    /// A notebook's first page, from a PDF or a picture under `Covers/`.
    case cover
    /// A page to write on, from any other PDF or picture.
    case paper
    /// A note whose text a note starts from or gets inserted, as Obsidian's Templates plugin uses it.
    case note

    public var id: String { rawValue }

    /// Where the kind's templates come in the library's list: covers, paper, notes.
    var listingRank: Int {
        switch self {
        case .cover: 0
        case .paper: 1
        case .note: 2
        }
    }
}

/// One template of the library: a file of the Templates folder.
public struct TemplateLibraryEntry: Hashable, Sendable, Identifiable {
    public let path: VaultPath
    public let kind: TemplateKind
    /// The folder the template is in, relative to its kind's folder (`Covers`, `Paper`, or the Templates folder for notes and
    /// for paper outside `Paper`); empty at the top.
    public let group: String

    public var id: String { path.rawValue }
    /// The file's name without its extension, as the template is listed.
    public var name: String { path.stem }
    /// Whether the file is a picture rather than a PDF or a note: its page is made around it when used.
    public var isPicture: Bool { TemplateLibraryLayout.pictureFileExtensions.contains(path.fileExtension) }

    public init(path: VaultPath, kind: TemplateKind, group: String) {
        self.path = path
        self.kind = kind
        self.group = group
    }
}

/// Templates of one kind in one folder, as a list or a menu shows them under the folder's name.
public struct TemplateGroup: Hashable, Sendable, Identifiable {
    public let kind: TemplateKind
    /// The folder's path relative to the kind's folder; empty for the templates at the top.
    public let name: String
    public let templates: [TemplateLibraryEntry]

    public var id: String { kind.rawValue + "/" + name }

    /// The group's name as a heading: its folders joined by "›"; nil for the top, which shows under the kind's own heading.
    public var title: String? { Self.title(ofGroupNamed: name) }

    /// A group's name as a heading, for a group with no templates listed yet: nil for the top.
    public static func title(ofGroupNamed name: String) -> String? {
        name.isEmpty ? nil : name.split(separator: "/").joined(separator: " › ")
    }
}

/// Where the library's files are and what each one is. Pure rules, no file system.
public enum TemplateLibraryLayout {
    /// The folder used when Obsidian's Templates settings name none.
    public static let defaultFolderName = "Templates"
    public static let coversFolderName = "Covers"
    public static let paperFolderName = "Paper"
    /// Pictures that can be paper or a cover: what ImageIO reads and a PDF page can hold (as JPEG where not as it is).
    public static let pictureFileExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "gif", "tif", "tiff", "webp"]
    public static let pdfFileExtension = "pdf"
    public static let noteFileExtension = "md"

    /// The Templates folder: the one Obsidian's settings name, or `Templates`.
    public static func folder(for settings: TemplateSettings) -> VaultPath {
        settings.folderPath ?? defaultFolder
    }

    /// `Templates` as a path; a plain word is always one, so the root is never used.
    static let defaultFolder = (try? VaultPath(defaultFolderName)) ?? .root // A plain word is a valid path.

    /// What a file at `relativePath` inside the Templates folder is, and its group; nil for a file that is no template.
    public static func classify(relativePath: String) -> (kind: TemplateKind, group: String)? {
        let components = relativePath.split(separator: "/").map(String.init)
        guard let fileName = components.last, !fileName.hasPrefix(".") else { return nil }
        let folders = Array(components.dropLast())
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        if fileExtension == noteFileExtension { return (.note, folders.joined(separator: "/")) }
        guard fileExtension == pdfFileExtension || pictureFileExtensions.contains(fileExtension) else { return nil }
        switch kindFolder(named: folders.first) {
        case .cover?: return (.cover, folders.dropFirst().joined(separator: "/"))
        case .paper?: return (.paper, folders.dropFirst().joined(separator: "/"))
        case .note?, nil: return (.paper, folders.joined(separator: "/"))
        }
    }

    /// The kind a top folder of the library is for: `Covers` and `Paper`, in any capitals.
    public static func kindFolder(named folderName: String?) -> TemplateKind? {
        switch folderName?.lowercased() {
        case coversFolderName.lowercased(): .cover
        case paperFolderName.lowercased(): .paper
        default: nil
        }
    }

    /// The folder a template of `kind` in `group` is saved to.
    public static func directory(for kind: TemplateKind, group: String, in folder: VaultPath) throws -> VaultPath {
        var directory = folder
        switch kind {
        case .cover: directory = try directory.appending(coversFolderName)
        case .paper: directory = try directory.appending(paperFolderName)
        case .note: break
        }
        let trimmedGroup = group.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return trimmedGroup.isEmpty ? directory : try directory.appending(trimmedGroup)
    }

    /// The group a folder at `relativePath` inside the Templates folder offers to save templates of `kind` into; nil when
    /// it is not one of that kind's folders. Notes are saved anywhere but under `Covers` and `Paper`.
    public static func group(ofFolderAt relativePath: String, for kind: TemplateKind) -> String? {
        let components = relativePath.split(separator: "/").map(String.init)
        guard let first = components.first else { return nil }
        let topKind = kindFolder(named: first)
        switch kind {
        case .cover, .paper:
            guard topKind == kind, components.count > 1 else { return nil }
            return components.dropFirst().joined(separator: "/")
        case .note:
            return topKind == nil ? components.joined(separator: "/") : nil
        }
    }
}

/// What the Templates folder holds, as listed once.
public struct TemplateLibraryContents: Equatable, Sendable {
    /// The most files listed: a library is a few dozen templates, and a folder of thousands is not read whole.
    public static let maximumFileCount = 2_000
    /// The deepest folder listed under the Templates folder.
    public static let maximumFolderDepth = 6

    public let folder: VaultPath
    /// Every template, by kind, group and name.
    public let templates: [TemplateLibraryEntry]
    /// The folders that hold or can hold templates of each kind, empty ones included, by name.
    public let groupNames: [TemplateKind: [String]]
    /// Whether files were left out because the folder holds more than `maximumFileCount` or deeper folders.
    public let isIncomplete: Bool

    public static func empty(folder: VaultPath) -> TemplateLibraryContents {
        TemplateLibraryContents(folder: folder, templates: [], groupNames: [:], isIncomplete: false)
    }

    /// Sorts what was found: the top group first, then the groups by name, each group's templates by name.
    public init(folder: VaultPath, templates: [TemplateLibraryEntry], groupNames: [TemplateKind: [String]], isIncomplete: Bool) {
        self.folder = folder
        self.templates = templates.sorted { leftTemplate, rightTemplate in
            if leftTemplate.kind != rightTemplate.kind {
                return leftTemplate.kind.listingRank < rightTemplate.kind.listingRank
            }
            if leftTemplate.group != rightTemplate.group { return Self.isOrderedBefore(leftTemplate.group, rightTemplate.group) }
            return leftTemplate.name.localizedStandardCompare(rightTemplate.name) == .orderedAscending
        }
        var allGroupNames = groupNames
        for template in templates where !template.group.isEmpty { allGroupNames[template.kind, default: []].append(template.group) }
        self.groupNames = allGroupNames.mapValues { names in Array(Set(names)).sorted(by: Self.isOrderedBefore) }
        self.isIncomplete = isIncomplete
    }

    private static func isOrderedBefore(_ leftGroup: String, _ rightGroup: String) -> Bool {
        if leftGroup.isEmpty != rightGroup.isEmpty { return leftGroup.isEmpty }
        return leftGroup.localizedStandardCompare(rightGroup) == .orderedAscending
    }

    /// The templates of `kind` in groups: the top group first, then by name. Groups without templates are left out.
    public func groups(of kind: TemplateKind) -> [TemplateGroup] {
        var groups: [TemplateGroup] = []
        for template in templates where template.kind == kind {
            if let lastGroup = groups.last, lastGroup.name == template.group {
                groups[groups.count - 1] = TemplateGroup(kind: kind, name: lastGroup.name, templates: lastGroup.templates + [template])
            } else {
                groups.append(TemplateGroup(kind: kind, name: template.group, templates: [template]))
            }
        }
        return groups
    }

    public func templates(of kind: TemplateKind) -> [TemplateLibraryEntry] {
        templates.filter { template in template.kind == kind }
    }

    /// The template at `path`, when the library still holds it.
    public func template(at path: VaultPath) -> TemplateLibraryEntry? {
        templates.first { template in template.path == path }
    }
}
