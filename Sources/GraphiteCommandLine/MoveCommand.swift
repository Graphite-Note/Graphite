/**
 * File: MoveCommand.swift
 * -----------------------
 * Layer: Command Line
 * Description: graphite move: moves or renames a file or folder and rewrites the links to it, or says what it would do.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteIndex

struct MoveCommand: Sendable {
    static let usage = """
        graphite move <file or folder> <new path> [options]

        Moves or renames inside a vault, and rewrites every link to what moved, in the style it was written in. The new path
        names the item itself, with its extension, and nothing may be there yet.

        Refuses when notes that may link to it could not be read or cannot be rewritten, and lists them.

        \(WriteOptions.usage)
          --allow-incomplete          Move although the links of the listed notes stay as they are.

        Exit codes: 0 moved, 1 moved but the links of some notes were not updated, 2 refused, nothing moved.

        """

    private struct Document: Encodable {
        struct Move: Encodable { let from: String, to: String }
        struct Note: Encodable { let path: String, changedLinkCount: Int }
        struct Failure: Encodable { let path: String, reason: String }

        let schemaVersion = ChangeOutput.schemaVersion
        let command = "move"
        let vault: String
        let isDryRun: Bool
        /// Of the moved file as it is now; nil for a folder.
        let sha256: String?
        let moves: [Move]
        let updatedNotes: [Note]
        let notesNotUpdated: [Failure]
        let notesNotChecked: [String]
    }

    private struct PlannedMove {
        let source: VaultPath
        let destination: VaultPath
        let revision: FileRevision?
        let plan: LinkUpdatePlan

        var isComplete: Bool { plan.notesNotUpdated.isEmpty && plan.notesNotChecked.isEmpty }
    }

    let tool: CommandLineTool

    func run(_ arguments: [String]) async throws -> CommandLineTool.Result {
        let commandArguments = try CommandArguments(arguments, flagNames: WriteOptions.flagNames.union(["--allow-incomplete"]),
                                                    valueNames: WriteOptions.valueNames)
        let options = try WriteOptions(commandArguments, tool: tool)
        guard commandArguments.paths.count == 2 else { throw CommandFailure("Name what to move and its new path. `graphite help move` explains.") }
        let source = tool.location(ofArgument: commandArguments.paths[0]), destination = tool.location(ofArgument: commandArguments.paths[1])
        let vault = try await VaultOpening(tool: tool).open(holding: source, named: options.vault)
        let allowsIncomplete = commandArguments.has("--allow-incomplete")
        if let folder = vault.walk.unlistedFolders.first, !allowsIncomplete {
            throw CommandFailure("The folder \(folder.path.rawValue) could not be listed, as \(DiagnosticPresenter.reason(for: folder.reason)), "
                + "so its notes' links would not be updated. Nothing was moved. --allow-incomplete moves anyway.")
        }

        let lock = try await VaultLock.acquire(for: vault.root, tool: tool)
        defer { withExtendedLifetime(lock) {} }
        let (paths, revision) = try checkedPaths(from: source, to: destination, vault: vault, options: options)
        let (operations, index) = try await operations(for: vault)
        var plan = try await operations.linkUpdates(forMoving: paths.source, to: paths.destination)
        plan.notesNotChecked += try await NotesOutsideTheIndex(vault: vault, access: tool.access).mayLink(toAnyOf: plan.moves.keys, index: index)
        let plannedMove = PlannedMove(source: paths.source, destination: paths.destination, revision: revision, plan: plan)
        if options.isDryRun { return try result(of: plannedMove, report: nil, vault: vault, options: options) }
        guard plannedMove.isComplete || allowsIncomplete, !plan.hasNameThatBreaksWikilinks else { throw Self.incomplete(plan) }
        // Planning took a while, and the move itself does not look at the contents.
        if revision != nil { _ = try vault.revisionForWriting(source, options: options, access: tool.access) }
        let report = try await operations.move(paths.source, to: paths.destination, applying: plan)
        return try result(of: plannedMove, report: report, vault: vault, options: options)
    }

    private func checkedPaths(from source: URL, to destination: URL, vault: OpenVault,
                              options: WriteOptions) throws(CommandFailure) -> (paths: (source: VaultPath, destination: VaultPath), revision: FileRevision?) {
        let sourcePath = try vault.existingPath(of: source, access: tool.access)
        guard let destinationPath = vault.path(of: destination), destinationPath != .root else {
            throw CommandFailure("\(destination.path(percentEncoded: false)) is not in the vault \(vault.root.path(percentEncoded: false)).")
        }
        guard destinationPath != sourcePath else { throw CommandFailure("\(sourcePath.rawValue) already has that path.") }
        let isNote = DocumentKind(path: sourcePath) == .markdown
        if destinationPath.name != sourcePath.name, let problem = FileNameRules.problem(with: destinationPath.name, isNote: isNote) {
            throw CommandFailure("“\(destinationPath.name)” cannot be the new name. \(problem)")
        }
        guard case .success(let status) = tool.access.status(at: source), status.kind == .file else {
            guard options.expectedHash == nil else { throw CommandFailure("--expect-hash is for a file, and \(sourcePath.rawValue) is a folder.") }
            return ((sourcePath, destinationPath), nil)
        }
        guard destinationPath.fileExtension.lowercased() == sourcePath.fileExtension.lowercased() else {
            throw CommandFailure("The new path has to end in .\(sourcePath.fileExtension), as the file does. "
                + "A folder is named together with the file's new name.")
        }
        let revision = try vault.revisionForWriting(source, options: options, access: tool.access).revision
        return ((sourcePath, destinationPath), revision)
    }

    /// The vault's index in the command's own cache, brought up to date with what is on the disk now.
    private func operations(for vault: OpenVault) async throws -> (operations: VaultFileOperations, index: VaultIndex) {
        let live = CloudFileStatus.live
        let cloudFileStatus = CloudFileStatus(isNotDownloaded: live.isNotDownloaded, isDatalessPlaceholder: live.isDatalessPlaceholder,
                                              requestDownload: { _ in })
        let index = try VaultIndex.openRebuildingIfDamaged(databaseURL: tool.cache.indexLocation(of: vault.root), cloudFileStatus: cloudFileStatus)
        _ = try await index.reconcile(root: vault.root)
        let store = VaultStore(root: vault.root)
        return (VaultFileOperations(store: store, index: index, cloudFileStatus: cloudFileStatus, downloadsLinkingNotes: false), index)
    }

    private static func incomplete(_ plan: LinkUpdatePlan) -> CommandFailure {
        var lines = ["Nothing was moved, as these notes would keep links to the old path:"]
        let failures = plan.notesNotUpdated.sorted { firstNote, secondNote in firstNote.key < secondNote.key }
        lines += failures.map { note, failure in "  \(note.rawValue): \(failure.explanation)" }
        lines += plan.notesNotChecked.map { note in
            "  \(note.rawValue): it may link there, but could not be read or is in a linked folder, where links are not rewritten"
        }
        // A Wikilink that cannot hold the name is broken by the move for certain, which no option allows.
        if !plan.hasNameThatBreaksWikilinks { lines.append("--allow-incomplete moves anyway and leaves those links as they are.") }
        return CommandFailure(lines.joined(separator: "\n"))
    }

    private func result(of plannedMove: PlannedMove, report: MoveReport?, vault: OpenVault, options: WriteOptions) throws -> CommandLineTool.Result {
        let plan = plannedMove.plan
        let changedLinkCounts = Dictionary(plan.updates.map { update in (update.path, update.changedLinkCount) }, uniquingKeysWith: +)
        let updatedNotes = (report?.updatedNotes ?? plan.updates.map(\.path)).sorted()
        let failures = (report?.failures ?? plan.notesNotUpdated)
            .sorted { firstNote, secondNote in firstNote.key < secondNote.key }
        let moves = plan.moves.sorted { firstMove, secondMove in firstMove.key < secondMove.key }
        let document = Document(vault: vault.root.path(percentEncoded: false), isDryRun: options.isDryRun, sha256: plannedMove.revision?.digest,
                                moves: moves.map { from, to in .init(from: from.rawValue, to: to.rawValue) },
                                updatedNotes: updatedNotes.map { note in .init(path: note.rawValue, changedLinkCount: changedLinkCounts[note] ?? 0) },
                                notesNotUpdated: failures.map { note, failure in .init(path: note.rawValue, reason: failure.explanation) },
                                notesNotChecked: plan.notesNotChecked.map(\.rawValue))
        let isMoved = report != nil
        var text = ["\(isMoved ? "Moved" : "Would move") \(plannedMove.source.rawValue) to \(plannedMove.destination.rawValue)."]
        text += document.updatedNotes.map { note in
            "\(isMoved ? "Updated" : "Would update") \(note.path): \(note.changedLinkCount) link\(note.changedLinkCount == 1 ? "" : "s")."
        }
        text += document.notesNotUpdated.map { note in "Not updated: \(note.path), as \(note.reason)." }
        text += document.notesNotChecked.map { note in "Not checked: \(note), which may link there but could not be read or is in a linked folder." }
        let isIncomplete = !document.notesNotUpdated.isEmpty || !document.notesNotChecked.isEmpty
        return try ChangeOutput.result(document, text: text, options: options, exitCode: isIncomplete ? .problemsFound : .success)
    }
}
