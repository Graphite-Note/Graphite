/**
 * File: PDFCommand.swift
 * ----------------------
 * Layer: Command Line
 * Description: graphite pdf: inserts, deletes, moves, rotates and duplicates pages of a PDF, keeping its ink, outline
 *              and links.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore
import PDFKit

struct PDFCommand: Sendable {
    static let usage = """
        graphite pdf <operation> <file.pdf> [options]

        Changes the pages of a PDF in a vault. Ink, text boxes, the outline and links between pages stay with their pages.
        Pages are counted from 1. Links in notes to a page (#page=3) are not changed.

          delete    --pages <list>             Such as 2,4-6. One page has to stay.
          duplicate --pages <list>             Each copy comes after its page.
          rotate    --pages <list> [--counterclockwise]
          move      --page <number> --to <number>
          insert    --from <other.pdf> --at <number>   All its pages, the first becoming page <number>.

        \(WriteOptions.usage)

        Exit codes: 0 changed, 2 refused, nothing changed.

        """

    private struct Document: Encodable {
        let schemaVersion = ChangeOutput.schemaVersion
        let command = "pdf"
        let operation: String
        let vault: String
        let isDryRun: Bool
        let path: String
        let pageCountBefore: Int
        let pageCountAfter: Int
        /// Of the file after the change, or as it is for a dry run.
        let sha256: String
    }

    let tool: CommandLineTool

    func run(_ arguments: [String]) async throws -> CommandLineTool.Result {
        let commandArguments = try CommandArguments(arguments, flagNames: WriteOptions.flagNames.union(["--counterclockwise"]),
                                                    valueNames: WriteOptions.valueNames.union(["--pages", "--page", "--to", "--from", "--at"]))
        let options = try WriteOptions(commandArguments, tool: tool)
        guard commandArguments.paths.count == 2 else { throw CommandFailure("Name an operation and one PDF. `graphite help pdf` lists them.") }
        let operation = commandArguments.paths[0], location = tool.location(ofArgument: commandArguments.paths[1])
        let vault = try await VaultOpening(tool: tool).open(holding: location, named: options.vault)
        let lock = try await VaultLock.acquire(for: vault.root, tool: tool)
        defer { withExtendedLifetime(lock) {} }

        let (path, revision) = try vault.revisionForWriting(location, options: options, access: tool.access)
        guard DocumentKind(path: path) == .pdf, let document = PDFDocument(url: location) else {
            throw CommandFailure("\(path.rawValue) is not a PDF that can be opened.")
        }
        guard !document.isLocked else { throw CommandFailure("\(path.rawValue) is locked with a password.") }
        let pageCount = document.pageCount
        let edits = try edits(for: operation, arguments: commandArguments, pageCount: pageCount)
        // Tried on the copy in memory first, which finds an impossible edit and counts the pages.
        for edit in edits { try PDFPageManager.apply(edit, to: document) }
        let newRevision = options.isDryRun ? revision : try await PDFFileService().save(url: location, revision: revision, edits: edits)
        let output = Document(operation: operation, vault: vault.root.path(percentEncoded: false), isDryRun: options.isDryRun, path: path.rawValue,
                              pageCountBefore: pageCount, pageCountAfter: document.pageCount, sha256: newRevision.digest)
        let text = "\(options.isDryRun ? "Would change" : "Changed") \(path.rawValue): \(pageCount) pages before, \(document.pageCount) after."
        return try ChangeOutput.result(output, text: [text], options: options, exitCode: .success)
    }

    private func edits(for operation: String, arguments: CommandArguments, pageCount: Int) throws(CommandFailure) -> [PDFEdit] {
        func pages() throws(CommandFailure) -> [Int] { try Self.pageIndexes(arguments.value(of: "--pages"), option: "--pages", pageCount: pageCount) }
        func page(_ option: String, maximum: Int) throws(CommandFailure) -> Int {
            let indexes = try Self.pageIndexes(arguments.value(of: option), option: option, pageCount: maximum)
            guard indexes.count == 1 else { throw CommandFailure("\(option) takes one page.") }
            return indexes[0]
        }
        switch operation {
        case "delete": return [.delete(pages: try pages())]
        // From the last page to the first, so a copy does not shift the pages still to come.
        case "duplicate": return try pages().reversed().map { page in .duplicate(page: page) }
        case "rotate": return try pages().map { page in .rotate(page: page, clockwise: !arguments.has("--counterclockwise")) }
        case "move": return [.move(from: try page("--page", maximum: pageCount), to: try page("--to", maximum: pageCount))]
        case "insert":
            let insertionIndex = try page("--at", maximum: pageCount + 1)
            guard let sourcePath = arguments.value(of: "--from") else { throw CommandFailure("insert needs the other PDF with --from.") }
            let source = tool.location(ofArgument: sourcePath)
            switch tool.access.contents(ofFileAt: source, maximumBytes: DrawingMetadataReader.maximumFileBytes(for: .pdf)) {
            case .success(let data): return [.insert(data: data, at: insertionIndex)]
            case .failure(let reason): throw CommandFailure("\(source.path(percentEncoded: false)) cannot be read: \(DiagnosticPresenter.reason(for: reason)).")
            }
        default: throw CommandFailure("Unknown operation “\(operation)”: use delete, duplicate, rotate, move or insert.")
        }
    }

    /// The pages of a list such as `2,4-6`, counted from 0, each once and in order.
    static func pageIndexes(_ list: String?, option: String, pageCount: Int) throws(CommandFailure) -> [Int] {
        guard let list else { throw CommandFailure("This operation needs \(option).") }
        var indexes: Set<Int> = []
        for part in list.split(separator: ",", omittingEmptySubsequences: false) {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { number in Int(number.trimmingCharacters(in: .whitespaces)) }
            guard (1...2).contains(bounds.count), let first = bounds[0], let last = bounds[bounds.count - 1], first <= last else {
                throw CommandFailure("\(option) takes page numbers such as 2 or 2,4-6, not “\(list)”.")
            }
            guard first >= 1, last <= pageCount else {
                throw CommandFailure("\(option) names page \(first < 1 ? first : last), and only 1 to \(pageCount) are possible.")
            }
            indexes.formUnion((first - 1)...(last - 1))
        }
        return indexes.sorted()
    }
}
