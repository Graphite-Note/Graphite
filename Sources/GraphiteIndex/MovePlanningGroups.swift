/**
 * File: MovePlanningGroups.swift
 * ------------------------------
 * Layer: Index
 * Description: How a move's plan reads the files it may change, group by group: each group read under one file
 *              coordination, its notes' links scanned once and resolved in one index read, once per folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

extension VaultFileOperations {
    /// How many notes a plan reads under one file coordination and whose links it resolves in one
    /// index read. Read and resolved note by note, a folder of 107 notes with 430 notes linking in
    /// took 1.1 s to plan. A group bounds the notes' text held at once.
    static let notesReadTogether = 100

    /// What a plan knows and has found while it reads the files a move may change, group by group.
    struct MovePlanning {
        let moves: [VaultPath: VaultPath]
        let renamedFiles: [VaultPath: VaultPath]
        let canonicalRootPath: String?
        let movedFileNames: MovedFileNames
        let filesAfterMoves: VaultFilesAfterMoves
        var nameCounts: [String: Int] = [:]
        /// The file each link resolved so far reaches before anything moves, nil when none does.
        var resolvedTargets: [LinkResolutionKey: VaultPath?] = [:]
        /// The notes a move that is taken back rewrote, as they were before it; nil for any other move.
        var textsBeforeMove: [VaultPath: NoteTextBeforeMove]?
        var updates: [LinkUpdate] = []
        var notesNotUpdated: [VaultPath: LinkUpdateFailure] = [:]

        func context(for source: VaultPath) -> LinkRewritingContext {
            LinkRewritingContext(source: source, newSource: moves[source] ?? source, moves: moves, renamedFiles: renamedFiles,
                                 canonicalRootPath: canonicalRootPath, movedFileNames: movedFileNames, filesAfterMoves: filesAfterMoves,
                                 takesMoveBack: textsBeforeMove != nil)
        }
    }

    /// Whether `plan` changes links of `source`, or would if `contents`, which its open document could not save, were in its
    /// file. A plan is made from the files: a link only typed would be left on the old name.
    public func plan(_ plan: LinkUpdatePlan, changesLinksIn contents: Data, of source: VaultPath) async throws -> Bool {
        if plan.notesNotUpdated[source] != nil || plan.updates.contains(where: { update in update.path == source }) { return true }
        guard Self.holdsLinks(source), let text = String(data: contents, encoding: .utf8) else { return false }
        let filesSharingNewNames = try await index.files(sharingNamesOf: Set(plan.moves.values), besides: Set(plan.moves.keys))
        var planning = try await planning(forMoving: plan.moves, filesSharingNewNames: filesSharingNewNames)
        let context = planning.context(for: source)
        let rewrite = if DocumentKind(path: source) == .canvas {
            try await canvasUpdate(of: contents, context: context, nameCounts: &planning.nameCounts)
        } else {
            try await rewritingLinks(in: text, links: try NoteLinkScanner.links(in: text), context: context, resolvedTargets: [:],
                                     nameCounts: &planning.nameCounts)
        }
        if case .unchanged = rewrite { return false }
        return true
    }

    /// Only a file whose own name changes alters how many files share a name: files carried along by a folder move keep theirs.
    func planning(forMoving moves: [VaultPath: VaultPath], filesSharingNewNames: Set<VaultPath>) async throws -> MovePlanning {
        let canonicalRootPath = try? store.root.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath // Unknown: spellings are kept.
        let filesNamed = Array(moves.keys) + filesSharingNewNames
        let movedFileNames = MovedFileNames(moving: filesNamed, foldedAliases: try await index.foldedAliases(ofAnyOf: Set(filesNamed)))
        return MovePlanning(moves: moves, renamedFiles: moves.filter { previousPath, newPath in previousPath.name != newPath.name },
                            canonicalRootPath: canonicalRootPath, movedFileNames: movedFileNames, filesAfterMoves: VaultFilesAfterMoves(moves: moves))
    }

    /// What decides the file a link reaches: the linking note's folder, the link's text and kind.
    /// A link naming nothing but a heading (`[[#Heading]]`) reaches its own note and is not keyed.
    struct LinkResolutionKey: Hashable {
        let folder: String
        let target: String
        let isWiki: Bool

        init?(_ link: NoteLink, from source: VaultPath) {
            guard !WikiLinkResolver.pathPart(link.target).isEmpty else { return nil }
            folder = source.parent.rawValue; target = link.target; isWiki = link.isWiki
        }
    }

    /// Reads `group` together, resolves the links of its notes that may reach a moved file in one
    /// index read, then plans each file's rewrite.
    func planUpdates(of group: [VaultPath], planning: inout MovePlanning) async throws {
        var readNotes: [(source: VaultPath, snapshot: FileSnapshot, text: String, links: [NoteLink]?)] = []
        for (source, reading) in zip(group, await store.readTogether(group, maximumBytes: Self.maximumRewrittenNoteBytes)) {
            let newSource = planning.moves[source] ?? source
            switch Self.readForRewriting(reading) {
            case .gone: continue
            case .notRead(let failure): planning.notesNotUpdated[newSource] = failure
            case .read(let snapshot):
                guard let text = String(data: snapshot.data, encoding: .utf8) else {
                    planning.notesNotUpdated[newSource] = .notText
                    continue
                }
                let isCanvas = DocumentKind(path: source) == .canvas
                readNotes.append((source, snapshot, text, isCanvas ? nil : try NoteLinkScanner.links(in: text)))
            }
        }
        try await resolveTargets(ofLinksIn: readNotes.compactMap { note in note.links.map { links in (note.source, links) } }, planning: &planning)
        for note in readNotes {
            try await planUpdate(of: note.source, snapshot: note.snapshot, text: note.text, links: note.links, planning: &planning)
        }
    }

    /// Plans the rewrite of one file read whole: a canvas's paths and text cards, or a note's links.
    private func planUpdate(of source: VaultPath, snapshot: FileSnapshot, text: String, links: [NoteLink]?, planning: inout MovePlanning) async throws {
        let context = planning.context(for: source)
        let rewrite: LinkRewrite
        if let links {
            rewrite = try await rewritingLinks(in: text, links: links, context: context,
                                               resolvedTargets: planning.resolvedTargets, nameCounts: &planning.nameCounts)
        } else {
            rewrite = try await canvasUpdate(of: snapshot.data, context: context, nameCounts: &planning.nameCounts)
        }
        switch rewrite {
        case .unchanged:
            guard let earlierText = try await textBeforeMove(of: source, snapshot: snapshot, planned: snapshot.data, planning: planning) else { return }
            planning.updates.append(LinkUpdate(path: context.newSource, revision: snapshot.revision, updatedText: earlierText, changedLinkCount: 1,
                                               textBefore: NoteTextBeforeMove(before: snapshot.data, after: Data(earlierText.utf8))))
        case .failed(let failure): planning.notesNotUpdated[context.newSource] = failure
        case .rewritten(let rewrittenText, let changedLinkCount):
            // Decoding drops a UTF-8 byte order mark; it is written back so the rest of the
            // file keeps its bytes (a Windows editor may rely on it). A canvas is rewritten from its bytes.
            let hasDroppedByteOrderMark = links != nil && snapshot.data.starts(with: Self.byteOrderMark) && !text.hasPrefix("\u{FEFF}")
            var updatedText = (hasDroppedByteOrderMark ? "\u{FEFF}" : "") + rewrittenText
            if let earlierText = try await textBeforeMove(of: source, snapshot: snapshot, planned: Data(updatedText.utf8), planning: planning) {
                updatedText = earlierText
            }
            planning.updates.append(LinkUpdate(path: context.newSource, revision: snapshot.revision, updatedText: updatedText,
                                               changedLinkCount: changedLinkCount,
                                               textBefore: NoteTextBeforeMove(before: snapshot.data, after: Data(updatedText.utf8))))
        }
    }

    /// Resolves the links of `notes` that may reach a moved file and that no note of the same folder
    /// resolved before: first among the files on disk each link names directly, then by the index,
    /// all of those in one read (`VaultIndex.resolveFirst`).
    private func resolveTargets(ofLinksIn notes: [(source: VaultPath, links: [NoteLink])], planning: inout MovePlanning) async throws {
        var pending: [LinkResolutionKey: (link: NoteLink, source: VaultPath)] = [:]
        for (source, links) in notes {
            let context = planning.context(for: source)
            for link in links where Self.mayNeedRewriting(link, context: context) {
                guard let key = LinkResolutionKey(link, from: source), planning.resolvedTargets[key] == nil else { continue }
                pending[key] = pending[key] ?? (link, source)
            }
        }
        var resolvedByIndex: [(key: LinkResolutionKey, link: NoteLink, source: VaultPath)] = []
        for (key, request) in pending {
            if let fileOnDisk = try await fileNamedDirectly(by: request.link, from: request.source, canonicalRootPath: planning.canonicalRootPath) {
                planning.resolvedTargets.updateValue(fileOnDisk, forKey: key)
            } else {
                resolvedByIndex.append((key, request.link, request.source))
            }
        }
        let indexAnswers = try await index.resolveFirst(resolvedByIndex.map { request in (request.link.target, request.source, request.link.isWiki) })
        for (request, target) in zip(resolvedByIndex, indexAnswers) { planning.resolvedTargets.updateValue(target, forKey: request.key) }
    }

    private enum ReadForRewriting {
        case read(FileSnapshot)
        /// The index still lists a note that is gone; it has no links to update.
        case gone
        case notRead(LinkUpdateFailure)
    }

    /// A file whose links a move may rewrite, read whole, or why it is not.
    private static func readForRewriting(_ reading: Result<FileSnapshot, any Error>) -> ReadForRewriting {
        switch reading {
        case .success(let snapshot): .read(snapshot)
        case .failure(GraphiteError.oversized): .notRead(.tooLarge)
        case .failure(let error as CocoaError) where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile: .gone
        case .failure(let error): .notRead(.unreadable(error.localizedDescription))
        }
    }
}
