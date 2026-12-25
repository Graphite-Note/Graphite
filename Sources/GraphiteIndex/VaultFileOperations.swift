/**
 * File: VaultFileOperations.swift
 * -------------------------------
 * Layer: Index
 * Description: Moves and renames that keep links working: plans the link changes, moves, then writes them.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 25/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// A note whose links change because files moved.
public struct LinkUpdate: Sendable {
    /// The note's path after the move.
    public let path: VaultPath
    /// The revision the note had when the update was planned; a note changed since then is left alone.
    public let revision: FileRevision
    /// The whole new text, including a leading byte order mark when the note had one.
    public let updatedText: String
    public let changedLinkCount: Int
    /// What the note loses, for taking the move back.
    let textBefore: NoteTextBeforeMove
}

/// Why a note's links were left as they were.
public enum LinkUpdateFailure: Sendable, Equatable {
    /// The note changed after the update was planned.
    case changedSincePlanning
    /// The note is larger than Graphite rewrites.
    case tooLarge
    /// The note is not UTF-8 text.
    case notText
    /// The note could not be read, for example because its file provider refused. The
    /// associated text describes the cause.
    case unreadable(String)
    /// The note's links could not be located reliably in its text, so rewriting it
    /// could have damaged it.
    case linksNotLocated
    /// Writing the note failed, for example because its folder is read-only or the
    /// disk is full. The associated text describes the cause.
    case saveFailed(String)
    /// A link in the note reaches a moved file but could not be rewritten, so the note
    /// was left unchanged rather than updated with that link broken.
    case linkNotRewritable
    /// A Wikilink in the note would have to hold a name with `#`, `^`, `[`, `]` or `|`, which
    /// no Wikilink can. The move is refused before anything moves.
    case nameCannotBeInWikilink

    /// The cause in plain words, for the message that lists the notes.
    public var explanation: String {
        switch self {
        case .changedSincePlanning: "it changed elsewhere in the meantime"
        case .tooLarge: "it is too large to update"
        case .notText: "it is not UTF-8 text"
        case .unreadable(let cause): "it could not be read: \(cause)"
        case .linksNotLocated: "its links could not be located safely"
        case .saveFailed(let cause): "it could not be saved: \(cause)"
        case .linkNotRewritable: "one of its links could not be rewritten"
        case .nameCannotBeInWikilink: "a Wikilink cannot hold that name"
        }
    }
}

/// What moving or renaming a file or folder does to links, worked out before anything moves.
public struct LinkUpdatePlan: Sendable {
    /// Every moved file, from its old path to its new one.
    public let moves: [VaultPath: VaultPath]
    public let updates: [LinkUpdate]
    /// Linking notes that planning could not rewrite, by their path after the move.
    /// They are reported as not updated when the plan is applied.
    public let notesNotUpdated: [VaultPath: LinkUpdateFailure]
    /// Notes whose links could not even be looked at, by their path after the move: they are in
    /// the cloud, not on this device, and downloading a vault's worth to rename a file is not
    /// what the person asked for. They may keep links to the old name.
    public var notesNotChecked: [VaultPath] = []
    /// Whether a note names the moved file in a Wikilink that cannot hold its new name.
    public var hasNameThatBreaksWikilinks: Bool { notesNotUpdated.values.contains(.nameCannotBeInWikilink) }
    public var changedLinkCount: Int { updates.reduce(0) { count, update in count + update.changedLinkCount } }
}

public struct MoveReport: Sendable {
    public let newPath: VaultPath
    /// Every moved file, from its old path to its new one, also when links were not updated.
    public let moves: [VaultPath: VaultPath]
    public let updatedNotes: [VaultPath]
    /// Notes whose links were not updated, with the reason for each.
    public let failures: [VaultPath: LinkUpdateFailure]
    /// Notes in the cloud whose links could not be looked at (`LinkUpdatePlan.notesNotChecked`).
    public var notesNotChecked: [VaultPath] = []
    /// The rewritten notes as they were before, by where they are now, for `linkUpdates(forMoving:to:givingBack:)`.
    public var textsBeforeMove: [VaultPath: NoteTextBeforeMove] = [:]
    /// Notes whose links were not updated, in path order.
    public var notesNotUpdated: [VaultPath] { failures.keys.sorted() }
}

/// Moves and renames that keep links working, as Obsidian's "Automatically update
/// internal links" does. Links are found through the index and rewritten in the style
/// they were written in; every note write is revision-checked.
public struct VaultFileOperations: Sendable {
    public let store: VaultStore
    public let index: VaultIndex
    /// Notes larger than this are not rewritten; they are listed as not updated.
    static let maximumRewrittenNoteBytes = 8 * 1_048_576
    /// Above this many moved files the bytes of unread notes are not searched for their names,
    /// and those notes are reported as not checked.
    static let maximumNamesSearchedInUnreadNotes = 100
    static let byteOrderMark = Data([0xEF, 0xBB, 0xBF])
    /// Whether a file is in the cloud and not on this device, and asking for it.
    private let cloudFileStatus: CloudFileStatus
    /// Whether a linking note that is only in the cloud is downloaded to have its links rewritten. When not, it is listed
    /// among the notes not checked.
    private let downloadsLinkingNotes: Bool

    public init(store: VaultStore, index: VaultIndex) {
        self.init(store: store, index: index, cloudFileStatus: .live)
    }

    init(store: VaultStore, index: VaultIndex, isNotDownloaded: @escaping @Sendable (URL) -> Bool) {
        self.init(store: store, index: index, cloudFileStatus: CloudFileStatus(isNotDownloaded: isNotDownloaded, isDatalessPlaceholder: isNotDownloaded))
    }

    public init(store: VaultStore, index: VaultIndex, cloudFileStatus: CloudFileStatus, downloadsLinkingNotes: Bool = true) {
        self.store = store; self.index = index; self.cloudFileStatus = cloudFileStatus
        self.downloadsLinkingNotes = downloadsLinkingNotes
    }

    /// The link changes that moving `path` (a file or a folder) to `destination` needs.
    /// - Parameter textsBeforeMove: When the move takes another back, the notes that one rewrote (`MoveReport.textsBeforeMove`):
    ///   their links are written again as they were. Nil for any other move.
    public func linkUpdates(forMoving path: VaultPath, to destination: VaultPath,
                            givingBack textsBeforeMove: [VaultPath: NoteTextBeforeMove]? = nil) async throws -> LinkUpdatePlan {
        let moves = try await movedFiles(forMoving: path, to: destination)
        var sources = try await index.linkingNotes(toAnyOf: Set(moves.keys))
        // A moved note's own relative links point somewhere else from its new folder, and
        // so do the links in a moved canvas's text cards.
        for movedPath in moves.keys where Self.holdsLinks(movedPath) { sources.insert(movedPath) }
        if let textsBeforeMove { sources.formUnion(textsBeforeMove.keys) }
        // A file that takes a name other notes write for another file would take their links too.
        let filesSharingNewNames = try await index.files(sharingNamesOf: Set(moves.values), besides: Set(moves.keys))
        sources.formUnion(try await index.linkingNotes(toAnyOf: filesSharingNewNames))
        // A canvas Graphite cannot read has no link rows. One whose bytes hold a moved path is a
        // source too, so the plan lists it as not updated; one that cannot be read now is
        // read again below, which reports why.
        for canvasPath in try await index.unreadableCanvases() where !sources.contains(canvasPath) {
            guard let snapshot = try? await store.read(canvasPath, maximumBytes: Self.maximumRewrittenNoteBytes) else { sources.insert(canvasPath); continue }
            if moves.keys.contains(where: { movedPath in snapshot.data.range(of: Data(movedPath.rawValue.utf8)) != nil }) { sources.insert(canvasPath) }
        }
        let unreadNotes = try await unreadNotesLinkingTo(moves, besides: sources)
        sources.formUnion(unreadNotes.mayLink)
        var planning = try await planning(forMoving: moves, filesSharingNewNames: filesSharingNewNames)
        planning.textsBeforeMove = textsBeforeMove
        let linkingNotes = sources.sorted().filter(Self.holdsLinks)
        let notesLeftInTheCloud = downloadsLinkingNotes ? [] : linkingNotes.filter(isPlaceholder)
        let notesRead = notesLeftInTheCloud.isEmpty ? linkingNotes : linkingNotes.filter { note in !isPlaceholder(note) }
        requestDownloads(of: notesRead)
        for groupStart in stride(from: 0, to: notesRead.count, by: Self.notesReadTogether) {
            try await planUpdates(of: Array(notesRead[groupStart..<min(groupStart + Self.notesReadTogether, notesRead.count)]), planning: &planning)
        }
        return LinkUpdatePlan(moves: moves, updates: planning.updates, notesNotUpdated: planning.notesNotUpdated,
                              notesNotChecked: (unreadNotes.notChecked + notesLeftInTheCloud).map { note in moves[note] ?? note }.sorted())
    }

    private func isPlaceholder(_ note: VaultPath) -> Bool {
        cloudFileStatus.isDatalessPlaceholder(store.root.appendingPathComponent(note.rawValue, isDirectory: false))
    }

    /// Asks the file provider for every note among `notes` still in the cloud, all at once, before
    /// they are read one by one: a coordinated read of such a note downloads it and waits, so a
    /// folder of 107 notes in iCloud Drive took 93 s to plan, one download after another. A note
    /// whose download cannot be asked for is downloaded by its read, as before.
    /// A note is looked at with one system call at its path under the vault's folder; only a
    /// placeholder's path is resolved link by link before it is asked for.
    private func requestDownloads(of notes: [VaultPath]) {
        for note in notes where isPlaceholder(note) {
            guard let location = try? note.url(in: store.root) else { continue } // A path outside the vault is refused by its read, which reports it.
            cloudFileStatus.requestDownload(location)
        }
    }

    /// Notes and canvases the index holds no links for, because it never read their text:
    /// too large, not UTF-8, or still in the cloud. Those on this device are searched by bytes
    /// for the moved files' names, as unreadable canvases are for their paths, so the plan
    /// names them as not updated. Those in the cloud cannot be, so they are only counted.
    private func unreadNotesLinkingTo(_ moves: [VaultPath: VaultPath], besides sources: Set<VaultPath>) async throws
        -> (mayLink: Set<VaultPath>, notChecked: [VaultPath]) {
        let unreadNotes = try await index.notesWithUnreadText()
        guard !unreadNotes.isEmpty else { return ([], []) }
        var mayLink = Set<VaultPath>()
        var notChecked: [VaultPath] = []
        let canSearchBytes = moves.count <= Self.maximumNamesSearchedInUnreadNotes
        let searchedNames: [Data] = canSearchBytes ? Set(moves.keys.flatMap(Self.spellings(ofNameOf:))).map { name in Data(name.utf8) } : []
        for (note, isRecordedInTheCloud) in unreadNotes where !sources.contains(note) {
            guard canSearchBytes else {
                notChecked.append(note)
                continue
            }
            // A note the index found in the cloud is asked about with one system call, at its path
            // under the vault's folder, while it is still a placeholder. Asking the file provider,
            // at the location the symbolic links on the way lead to, took 1.7 s for 1,900 such
            // notes at every rename, even of a note nothing links to.
            if isRecordedInTheCloud, cloudFileStatus.isDatalessPlaceholder(store.root.appendingPathComponent(note.rawValue, isDirectory: false)) {
                notChecked.append(note)
                continue
            }
            guard let location = try? note.url(in: store.root) else { continue } // A path outside the vault names no note.
            guard isRecordedInTheCloud || !cloudFileStatus.isNotDownloaded(location) else {
                notChecked.append(note)
                continue
            }
            // A large note is mapped: only the pages searched take memory.
            guard let bytes = try? SteadyFileBytes.read(location) else {
                mayLink.insert(note) // Read again below, which reports why it cannot be.
                continue
            }
            if searchedNames.contains(where: { name in bytes.range(of: name) != nil }) { mayLink.insert(note) }
        }
        return (mayLink, notChecked)
    }

    /// How a link may spell a file's name: as named, or percent-encoded in a Markdown link.
    private static func spellings(ofNameOf path: VaultPath) -> [String] {
        let stem = path.stem
        return [stem, stem.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? stem]
    }

    /// Whether a file's links are rewritten when what they name moves: notes, and canvases.
    static func holdsLinks(_ path: VaultPath) -> Bool {
        let kind = DocumentKind(path: path)
        return kind == .markdown || kind == .canvas
    }

    /// What decides how the links written in one file change.
    struct LinkRewritingContext {
        /// The file the links are written in, before and after the move.
        let source: VaultPath
        let newSource: VaultPath
        let moves: [VaultPath: VaultPath]
        let renamedFiles: [VaultPath: VaultPath]
        let canonicalRootPath: String?
        /// The names of the moved files, and of the files whose names they take.
        let movedFileNames: MovedFileNames
        let filesAfterMoves: VaultFilesAfterMoves
        /// Whether the move takes an earlier one back.
        let takesMoveBack: Bool

        /// Whether `link` must be resolved: every link of a file that moves, as its relative paths change; in a file that
        /// stays, only a link that may reach a moved file or one that shares a moved file's new name.
        func mustResolve(_ link: NoteLink) -> Bool {
            newSource != source || movedFileNames.mayReach(link, from: source)
        }
    }

    enum LinkRewrite {
        case unchanged
        case rewritten(text: String, changedLinkCount: Int)
        case failed(LinkUpdateFailure)
    }

    /// Markdown with its links to moved files rewritten: a note's text, or a text card's.
    func rewritingLinks(in text: String, links: [NoteLink], context: LinkRewritingContext, resolvedTargets: [LinkResolutionKey: VaultPath?],
                                nameCounts: inout [String: Int]) async throws -> LinkRewrite {
        let noteText = text as NSString
        // A link whose range does not hold that link means the scan misread the note's
        // layout, and other links may be missing too; nothing in it is rewritten.
        guard links.allSatisfy({ link in Self.rangeHoldsLink(link, in: noteText) }) else { return .failed(.linksNotLocated) }
        var replacements: [(range: NSRange, text: String)] = []
        for link in links {
            let writtenPath = LinkRewriter.writtenPath(of: link)
            guard Self.mayNeedRewriting(link, context: context) else { continue }
            let previousTarget: VaultPath?
            if let key = LinkResolutionKey(link, from: context.source), let resolvedEarlier = resolvedTargets[key] {
                previousTarget = resolvedEarlier
            } else {
                previousTarget = try await resolvedTarget(of: link, from: context.source, canonicalRootPath: context.canonicalRootPath)
            }
            guard let previousTarget else { continue }
            let target = context.moves[previousTarget] ?? previousTarget
            var newPathPart = writtenPath
            let isNameUnique = try await nameCount(of: target.name, renamedFiles: context.renamedFiles, cache: &nameCounts) == 1
            if try await !staysAsWritten(link, reaching: previousTarget, thenAt: target, isNameUnique: isNameUnique, context: context) {
                newPathPart = LinkRewriter.pathPart(linkingTo: target, from: context.newSource, writtenPath: writtenPath, isWiki: link.isWiki,
                                                    previousTarget: previousTarget, previousSource: context.source, isNameUnique: isNameUnique)
            }
            let hasNoteOfItsName = try await hasNote(namedAs: target, renamedFiles: context.renamedFiles, cache: &nameCounts)
            // A name several files have, or an alias, may reach another file once the moves are done; the whole path names this one.
            if !isNameUnique || hasNoteOfItsName || !Self.names(target, in: newPathPart),
               let reached = try await index.resolve(newPathPart, from: context.newSource, isWiki: link.isWiki, among: context.filesAfterMoves),
               reached != target { newPathPart = LinkRewriter.pathPartFromRoot(linkingTo: target, writtenPath: writtenPath) }
            let writablePathPart = try await pathPartALinkCanHold(newPathPart, of: link, to: target, context: context)
            guard writablePathPart != writtenPath else { continue }
            guard !link.isWiki || LinkRewriter.canBeWrittenInWikilink(writablePathPart ?? "") else { return .failed(.nameCannotBeInWikilink) }
            let linkText = noteText.substring(with: link.range)
            // A reference-style link (`[text][ref]`) holds no destination, and an image in
            // its label must not be replaced: `replacingPath` returns nil for it. Its
            // definition (`[ref]: Note.md`) is scanned as a link of its own and rewritten.
            // Any other link it cannot rewrite would break silently.
            guard let replacement = Self.rewritten(linkText, of: link, in: noteText, target: target, newPathPart: writablePathPart) else {
                if link.isWiki || !Self.isReferenceStyleLink(linkText) { return .failed(.linkNotRewritable) }
                continue
            }
            guard replacement != linkText else { continue }
            replacements.append((link.range, replacement))
        }
        guard !replacements.isEmpty else { return .unchanged }
        return .rewritten(text: LinkRewriter.applying(replacements, to: text), changedLinkCount: replacements.count)
    }

    /// A canvas with its file cards, group backgrounds and the links in its text cards
    /// following the moved files. A file card names its file by the whole path, so it
    /// changes exactly when that file moves. Only those values are rewritten; the rest of
    /// the canvas keeps its bytes.
    func canvasUpdate(of data: Data, context: LinkRewritingContext, nameCounts: inout [String: Int]) async throws -> LinkRewrite {
        // A canvas that cannot be read is left alone rather than guessed at.
        guard let canvas = try? CanvasFile(data: data) else { return .failed(.linksNotLocated) }
        var replacements: [(source: CanvasLinkSource, newValue: String)] = []
        var changedLinkCount = 0
        for linkSource in canvas.linkSources {
            switch linkSource.kind {
            case .filePath, .groupBackground:
                guard let writtenTarget = try? VaultPath(linkSource.value),
                      let target = context.moves[storedSpelling(of: writtenTarget, canonicalRootPath: context.canonicalRootPath)] else { continue }
                replacements.append((linkSource, target.rawValue))
                changedLinkCount += 1
            case .text:
                switch try await rewritingLinks(in: linkSource.value, links: try NoteLinkScanner.links(in: linkSource.value), context: context,
                                                resolvedTargets: [:], nameCounts: &nameCounts) {
                case .unchanged: continue
                case .failed(let failure): return .failed(failure)
                case .rewritten(let text, let changedCount):
                    replacements.append((linkSource, text))
                    changedLinkCount += changedCount
                }
            }
        }
        guard !replacements.isEmpty else { return .unchanged }
        guard let updatedCanvas = try? canvas.replacing(replacements) else { return .failed(.linkNotRewritable) }
        return .rewritten(text: String(decoding: updatedCanvas.data, as: UTF8.self), changedLinkCount: changedLinkCount)
    }

    /// Moves `path` to `destination`, then writes the planned link updates.
    ///
    /// - Parameter plan: The planned updates, or nil to move without changing links.
    ///   The report lists every moved file either way, so the index can follow them.
    /// - Parameter didMove: Called once the item is at its new place, before the notes are written.
    public func move(_ path: VaultPath, to destination: VaultPath, applying plan: LinkUpdatePlan?, didMove: () -> Void = {}) async throws -> MoveReport {
        let moves = if let plan { plan.moves } else { try await movedFiles(forMoving: path, to: destination) }
        try await store.move(path, to: destination)
        didMove()
        var updatedNotes: [VaultPath] = []
        var textsBeforeMove: [VaultPath: NoteTextBeforeMove] = [:]
        var bytesKept = 0
        var failures = plan?.notesNotUpdated ?? [:]
        let updates = plan?.updates ?? []
        let results = await store.saveTogether(updates.map { update in
            (data: Data(update.updatedText.utf8), path: update.path, expecting: .revision(update.revision))
        })
        for (update, result) in zip(updates, results) {
            switch result {
            case .success:
                updatedNotes.append(update.path)
                bytesKept += update.textBefore.size
                if bytesKept <= Self.maximumBytesKeptBeforeMove { textsBeforeMove[update.path] = update.textBefore }
            case .failure(GraphiteError.conflict): failures[update.path] = .changedSincePlanning
            case .failure(let error): failures[update.path] = .saveFailed(error.localizedDescription)
            }
        }
        return MoveReport(newPath: destination, moves: moves, updatedNotes: updatedNotes, failures: failures, notesNotChecked: plan?.notesNotChecked ?? [],
                          textsBeforeMove: textsBeforeMove)
    }

    /// Every file that moving `path` moves, from its old path to its new one. A folder's
    /// files are listed from the file system as well as the index: before the first scan
    /// finishes, or after files were added since, the index alone would miss some.
    private func movedFiles(forMoving path: VaultPath, to destination: VaultPath) async throws -> [VaultPath: VaultPath] {
        let location = try path.url(in: store.root)
        let isFolder = (try? location.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        guard isFolder else { return [path: destination] }
        // Indexed paths that are gone from the disk stay in the list, so refreshing the
        // index with the report removes their rows.
        var files = Set(try await index.paths(inside: path))
        files.formUnion(Self.regularFiles(inside: path, at: location))
        var moves: [VaultPath: VaultPath] = [:]
        for file in files { moves[file] = try file.replacingPrefix(path, with: destination) }
        return moves
    }

    /// Regular files under `folder` on disk, skipping hidden items, package contents and
    /// symbolic links as the index scan does. Items that cannot be listed are left to the
    /// index's list.
    private static func regularFiles(inside folder: VaultPath, at location: URL) -> [VaultPath] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(at: location, includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles, .producesRelativePathURLs]) else { return [] }
        var files: [VaultPath] = []
        while let fileLocation = enumerator.nextObject() as? URL {
            guard let values = try? fileLocation.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true || (values.isDirectory == true && ClosedPackage.isAt(fileLocation)) { enumerator.skipDescendants(); continue }
            guard values.isRegularFile == true, let file = try? folder.appending(fileLocation.relativePath) else { continue }
            files.append(file)
        }
        return files
    }

    /// Whether `link.range` lies inside the text and holds a link of the scanned kind.
    /// A Markdown link written inline, or a link reference definition (`[ref]: Note.md`),
    /// must also contain its destination, unless the destination is empty (`[text]()`) or
    /// the text has a backslash escape or character reference, which the parser decodes.
    ///
    /// The scanner reports a frontmatter link that is the only link in a quoted YAML value
    /// with its quotes (`'[[Note]]'`), and reads its target without YAML's escapes, so
    /// inside quotes only the link's brackets are checked.
    private static func rangeHoldsLink(_ link: NoteLink, in text: NSString) -> Bool {
        guard link.location >= 0, link.length > 0, NSMaxRange(link.range) <= text.length else { return false }
        let linkText = text.substring(with: link.range)
        if isEnclosedInYAMLQuotes(linkText) {
            return link.isWiki ? linkText.contains("[[") && linkText.contains("]]") : linkText.contains("](")
        }
        if link.isWiki { return (linkText.hasPrefix("[[") || linkText.hasPrefix("![[")) && linkText.hasSuffix("]]") }
        // Links with a scheme, such as autolinks, are never rewritten.
        if URL(string: WikiLinkResolver.pathPart(link.target))?.scheme != nil { return true }
        guard linkText.hasPrefix("[") || linkText.hasPrefix("![") else { return false }
        // Reference links (`[text][label]`) hold their destination elsewhere.
        if linkText.hasSuffix("]") { return true }
        let mayDecodeDestination = linkText.contains("\\") || linkText.contains("&")
        let holdsDestination = link.target.isEmpty || mayDecodeDestination || linkText.contains(link.target)
        let isReferenceDefinition = linkText.contains("]:")
        return (linkText.hasSuffix(")") || isReferenceDefinition) && holdsDestination
    }

    /// A Markdown link written `[text][ref]`, `[text][]` or `[text]`, whose destination is
    /// in a separate definition.
    private static func isReferenceStyleLink(_ linkText: String) -> Bool {
        linkText.hasSuffix("]")
    }

    /// Whether `linkText` starts and ends with the same YAML quote character.
    private static func isEnclosedInYAMLQuotes(_ linkText: String) -> Bool {
        guard linkText.count >= 2, let first = linkText.first, first == "'" || first == "\"" else { return false }
        return linkText.last == first
    }

    /// Whether `pathPart` ends with a name that means `file` before any other: not an alias, nor a note's name without its
    /// extension that reads as another file's (`Report.pdf`).
    static func names(_ file: VaultPath, in pathPart: String) -> Bool {
        let lastName = pathPart.split(separator: "/").last.map(String.init) ?? pathPart
        return WikiLinkResolver.fileNameVariants(for: lastName).first.map(WikiLinkResolver.caseFoldedKey) == WikiLinkResolver.caseFoldedKey(file.name)
    }

    /// Whether `link` is a path a move may change: written, not a web address, and in a file that
    /// moves or naming a moved file.
    static func mayNeedRewriting(_ link: NoteLink, context: LinkRewritingContext) -> Bool {
        let writtenPath = LinkRewriter.writtenPath(of: link)
        return !writtenPath.isEmpty && URL(string: writtenPath)?.scheme == nil && context.mustResolve(link)
    }

    /// The file a link reaches before anything moves, by the rules every resolver follows.
    private func resolvedTarget(of link: NoteLink, from source: VaultPath, canonicalRootPath: String?) async throws -> VaultPath? {
        if let fileOnDisk = try await fileNamedDirectly(by: link, from: source, canonicalRootPath: canonicalRootPath) { return fileOnDisk }
        return try await index.resolve(link.target, from: source, isWiki: link.isWiki).first
    }

    /// The file on disk a link names by its path, from the vault's root or beside the note.
    func fileNamedDirectly(by link: NoteLink, from source: VaultPath, canonicalRootPath: String?) async throws -> VaultPath? {
        for candidate in WikiLinkResolver.directCandidates(target: link.target, source: source, isWiki: link.isWiki) {
            // A file: a folder named as the link, beside the note, took the link's place,
            // and the link to the note being renamed was neither rewritten nor reported.
            if try await store.regularFileExists(candidate) { return storedSpelling(of: candidate, canonicalRootPath: canonicalRootPath) }
        }
        return nil
    }

    /// `candidate` spelled as the file system stores it. A case-insensitive volume (the
    /// default on macOS and many file providers) finds `notes/old name.md` for the file
    /// `Notes/Old name.md`, but the moved paths use the stored spelling. When the stored
    /// spelling cannot be read, or differs by more than letter case and Unicode
    /// composition (a symbolic link on the way), the candidate is kept.
    private func storedSpelling(of candidate: VaultPath, canonicalRootPath: String?) -> VaultPath {
        guard let canonicalRootPath,
              let canonicalPath = try? candidate.url(in: store.root).resourceValues(forKeys: [.canonicalPathKey]).canonicalPath,
              canonicalPath.hasPrefix(canonicalRootPath + "/"),
              let storedPath = try? VaultPath(String(canonicalPath.dropFirst(canonicalRootPath.count + 1))),
              storedPath.rawValue.lowercased() == candidate.rawValue.lowercased() else { return candidate }
        return storedPath
    }

    /// How many files will have this name once the moves are done.
    ///
    /// The renamed files are excluded from the index's count by their exact paths and
    /// added back under their new names, both compared by the folded name the index and
    /// the Wikilink resolver use.
    private func nameCount(of name: String, renamedFiles: [VaultPath: VaultPath], cache: inout [String: Int]) async throws -> Int {
        let foldedKey = WikiLinkResolver.caseFoldedKey(name)
        if let cached = cache[foldedKey] { return cached }
        var count = try await index.fileCount(named: name, excluding: Array(renamedFiles.keys))
        for newPath in renamedFiles.values where WikiLinkResolver.caseFoldedKey(newPath.name) == foldedKey { count += 1 }
        cache[foldedKey] = count
        return count
    }

    /// `pathPart`, or for a Wikilink that cannot hold one of its folders (`C#`) a path without that folder that reaches
    /// `target`; nil when there is none, or when its name holds backticks, and only a Markdown link can name the file.
    private func pathPartALinkCanHold(_ pathPart: String, of link: NoteLink, to target: VaultPath, context: LinkRewritingContext) async throws -> String? {
        let written = LinkRewriter.writtenPath(of: link)
        guard link.isWiki, pathPart != written, !LinkRewriter.canBeWrittenInWikilink(pathPart), LinkRewriter.canBeLinked(target.name) else { return pathPart }
        for candidate in LinkRewriter.pathPartsAroundUnwritableFolders(linkingTo: target, from: context.newSource, writtenPath: written)
        where try await index.resolve(candidate, from: context.newSource, isWiki: true, among: context.filesAfterMoves) == target { return candidate }
        return nil
    }

    /// The link as written with its new path, or as a Markdown link when no Wikilink path reaches `target`; nil when it cannot
    /// be rewritten.
    private static func rewritten(_ linkText: String, of link: NoteLink, in noteText: NSString, target: VaultPath, newPathPart: String?) -> String? {
        guard let newPathPart else {
            let isWholeValue = LinkRewriter.isWholeYAMLValue(link.range, in: noteText)
            return LinkRewriter.markdownLink(replacingWikilink: linkText, target: target, isWholeYAMLValue: isWholeValue)
        }
        return LinkRewriter.replacingPath(inLinkText: linkText, isWiki: link.isWiki, newPathPart: newPathPart)
    }

    /// Whether a note is called as `file`, which is none itself: `[[Report.pdf]]` may also reach the note `Report.pdf.md`.
    private func hasNote(namedAs file: VaultPath, renamedFiles: [VaultPath: VaultPath], cache: inout [String: Int]) async throws -> Bool {
        guard DocumentKind(path: file) != .markdown else { return false }
        return try await nameCount(of: file.name + ".md", renamedFiles: renamedFiles, cache: &cache) > 0
    }
}

extension VaultIndex {
    /// Every indexed file inside `folder`, at any depth; every file for the vault root.
    public func paths(inside folder: VaultPath) throws -> [VaultPath] {
        guard !folder.rawValue.isEmpty else {
            return try readThroughTheWriter { database in try String.fetchAll(database, sql: "SELECT path FROM files").map(VaultPath.init) }
        }
        let prefix = folder.rawValue + "/"
        return try readThroughTheWriter { database in
            // An exact prefix (SQLite counts characters as Unicode scalars): LIKE would ignore
            // case and match another folder on a case-sensitive volume.
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE substr(path, 1, ?) = ?", arguments: [prefix.unicodeScalars.count, prefix])
                .map(VaultPath.init)
        }
    }

    /// Notes with a link, in their text or properties, that reaches `destination`.
    public func linkingNotes(to destination: VaultPath) throws -> [VaultPath] {
        try readThroughTheWriter { database in try Self.backlinkSources(to: destination, includesPropertyLinks: true, in: database) }
    }

    /// Notes with a link, in their text or properties, that reaches any of `destinations`: the files of a move, read
    /// together.
    public func linkingNotes(toAnyOf destinations: Set<VaultPath>) throws -> Set<VaultPath> {
        guard !destinations.isEmpty else { return [] }
        return try readThroughTheWriter { database in try Self.backlinkSources(toAnyOf: destinations, includesPropertyLinks: true, in: database) }
    }

    /// The folded aliases of `paths`, as a Wikilink names them.
    func foldedAliases(ofAnyOf paths: Set<VaultPath>) throws -> Set<String> {
        guard !paths.isEmpty else { return [] }
        return try readThroughTheWriter { database in
            var aliases = Set<String>()
            let rawPaths = paths.map(\.rawValue)
            for start in stride(from: 0, to: rawPaths.count, by: Self.destinationsReadTogether) {
                let group = Array(rawPaths[start..<min(start + Self.destinationsReadTogether, rawPaths.count)])
                let placeholders = Array(repeating: "?", count: group.count).joined(separator: ", ")
                aliases.formUnion(try String.fetchAll(database, sql: "SELECT folded_alias FROM aliases WHERE path IN (\(placeholders)) AND folded_alias IS NOT NULL",
                                                      arguments: StatementArguments(group)))
            }
            return aliases
        }
    }

    /// The file each link means from its note, as `resolve` chooses it, all in one read; nil
    /// where no file answers. In the order of `links`.
    nonisolated func resolveFirst(_ links: [(target: String, source: VaultPath, isWiki: Bool)]) async throws -> [VaultPath?] {
        guard !links.isEmpty else { return [] }
        return try await readOnAReader { database in
            try links.map { link in try Self.resolvedPaths(link.target, from: link.source, isWiki: link.isWiki, in: database).first }
        }
    }

    /// Notes and canvases whose text the index never read, so that it holds no links of theirs,
    /// each with whether the index found it in the cloud.
    func notesWithUnreadText() throws -> [(path: VaultPath, isRecordedInTheCloud: Bool)] {
        try readThroughTheWriter { database in
            try Row.fetchAll(database, sql: "SELECT path, contentIndexed FROM files WHERE contentIndexed IN (?, ?, ?)"
                                + " AND (path LIKE '%.md' OR path LIKE '%.markdown' OR path LIKE '%.canvas')",
                             arguments: [IndexedContentState.notRead.rawValue, IndexedContentState.unreadableAsText.rawValue, IndexedContentState.notDownloaded.rawValue])
                .compactMap { row -> (path: VaultPath, isRecordedInTheCloud: Bool)? in
                    let path = try VaultPath(row["path"] as String)
                    guard Self.holdsLinkText(path) else { return nil }
                    return (path, row["contentIndexed"] as Int == IndexedContentState.notDownloaded.rawValue)
                }
        }
    }

    private static func holdsLinkText(_ path: VaultPath) -> Bool {
        let kind = DocumentKind(path: path)
        return kind == .markdown || kind == .canvas
    }

    /// Canvases whose links the index does not know, because Graphite cannot read them.
    func unreadableCanvases() throws -> [VaultPath] {
        try readThroughTheWriter { database in
            try String.fetchAll(database, sql: "SELECT path FROM files WHERE contentIndexed = ?", arguments: [IndexedContentState.unreadableCanvas.rawValue])
                .map(VaultPath.init)
        }
    }

    /// Number of indexed files with this file name, not counting `excludedPaths`. Names
    /// compare as `fileCount(named:)` and the Wikilink resolver compare them: ignoring the
    /// case of every letter, not only ASCII.
    func fileCount(named fileName: String, excluding excludedPaths: [VaultPath]) throws -> Int {
        let exclusion = excludedPaths.isEmpty ? "" : " AND path NOT IN (" + Array(repeating: "?", count: excludedPaths.count).joined(separator: ",") + ")"
        return try readThroughTheWriter { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM files WHERE folded_name = ?" + exclusion,
                             arguments: StatementArguments([Self.foldedKey(fileName)] + excludedPaths.map(\.rawValue))) ?? 0
        }
    }
}
