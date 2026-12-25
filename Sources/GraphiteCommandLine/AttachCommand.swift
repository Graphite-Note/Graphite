/**
 * File: AttachCommand.swift
 * -------------------------
 * Layer: Command Line
 * Description: graphite attach: copies a file into the folder the vault keeps attachments in and embeds it in a note.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import GraphiteCore

struct AttachCommand: Sendable {
    static let usage = """
        graphite attach <file> --to <note> [options]

        Copies a picture, drawing, PDF or other file into the folder the vault's settings give the note's attachments, under a
        name no file of the vault has yet, and embeds it in the note as the settings say (Wikilink or Markdown, shortest or
        full path). A drawing keeps its editing data.

          --to <note>                 The note, which has to exist.
          --name <name>               Another name for the copy, without its extension.
          --line <number>             Put the embed on a line of its own before this line. Without it, at the end of the note.
          --no-embed                  Copy the file and print the embed, and leave the note as it is.
        \(WriteOptions.usage)

        --expect-hash is about the note. Exit codes: 0 attached, 2 refused, nothing changed.

        """

    private struct Document: Encodable {
        let schemaVersion = ChangeOutput.schemaVersion
        let command = "attach"
        let vault: String
        let isDryRun: Bool
        let attachment: String
        let embed: String
        let note: String
        /// The line the embed is on; nil when the note was left as it is.
        let line: Int?
        /// Of the note, after the change, or as it is for a dry run.
        let noteSHA256: String
    }

    private struct Attachment {
        let data: Data
        let path: VaultPath
        let embed: String
    }

    let tool: CommandLineTool

    func run(_ arguments: [String]) async throws -> CommandLineTool.Result {
        let commandArguments = try CommandArguments(arguments, flagNames: WriteOptions.flagNames.union(["--no-embed"]),
                                                    valueNames: WriteOptions.valueNames.union(["--to", "--name", "--line"]))
        let options = try WriteOptions(commandArguments, tool: tool)
        guard commandArguments.paths.count == 1, let notePath = commandArguments.value(of: "--to") else {
            throw CommandFailure("Name one file and the note with --to. `graphite help attach` explains.")
        }
        let requestedLine = try commandArguments.value(of: "--line").map { text throws(CommandFailure) in
            guard let line = Int(text), line > 0 else { throw CommandFailure("--line takes a line number, from 1.") }
            return line
        }
        let source = tool.location(ofArgument: commandArguments.paths[0]), noteLocation = tool.location(ofArgument: notePath)
        let vault = try await VaultOpening(tool: tool).open(holding: noteLocation, named: options.vault)
        let lock = try await VaultLock.acquire(for: vault.root, tool: tool)
        defer { withExtendedLifetime(lock) {} }

        let (note, revision) = try vault.revisionForWriting(noteLocation, options: options, access: tool.access)
        guard DocumentKind(path: note) == .markdown else { throw CommandFailure("\(note.rawValue) is not a note.") }
        let store = VaultStore(root: vault.root)
        let attachment = try await attachment(from: source, named: commandArguments.value(of: "--name"), note: note, vault: vault, store: store)
        let edit = commandArguments.has("--no-embed") ? nil
            : try await insertion(of: attachment.embed, before: requestedLine, in: note, revision: revision, store: store)

        var newRevision = revision
        if !options.isDryRun {
            newRevision = try await write(attachment, edit: edit?.text, to: note, revision: revision, store: store)
        }
        let document = Document(vault: vault.root.path(percentEncoded: false), isDryRun: options.isDryRun, attachment: attachment.path.rawValue,
                                embed: attachment.embed, note: note.rawValue, line: edit?.line, noteSHA256: newRevision.digest)
        var text = ["\(options.isDryRun ? "Would copy" : "Copied") the file to \(attachment.path.rawValue)."]
        if let edit {
            text.append("\(options.isDryRun ? "Would put" : "Put") \(attachment.embed) on line \(edit.line) of \(note.rawValue).")
        } else {
            text.append("Embed it with \(attachment.embed)")
        }
        return try ChangeOutput.result(document, text: text, options: options, exitCode: .success)
    }

    // MARK: The attachment

    /// Attachments are read whole; a larger one is copied in Finder.
    private static let maximumAttachmentBytes = 512 * 1_048_576

    private func attachment(from source: URL, named requestedName: String?, note: VaultPath, vault: OpenVault, store: VaultStore) async throws -> Attachment {
        let data: Data
        switch tool.access.contents(ofFileAt: source, maximumBytes: Self.maximumAttachmentBytes) {
        case .success(let contents): data = contents
        case .failure(.failed(.ENOENT)): throw CommandFailure("There is no file \(source.path(percentEncoded: false)).")
        case .failure(let reason): throw CommandFailure("\(source.path(percentEncoded: false)) cannot be read: \(DiagnosticPresenter.reason(for: reason)).")
        }
        let stem = requestedName ?? source.deletingPathExtension().lastPathComponent
        if let problem = FileNameRules.problem(with: stem, isNote: false) { throw CommandFailure("“\(stem)” cannot be the attachment's name. \(problem)") }
        let settings = try await settings(of: vault, store: store)
        let resolver = AttachmentResolver()
        let directory = try resolver.directory(for: settings.attachmentLocation, note: note)
        let path = try await freePath(in: directory, stem: stem, fileExtension: source.pathExtension, vault: vault, store: store)
        return Attachment(data: data, path: path, embed: resolver.embed(attachment: path, note: note, settings: settings, isNameUniqueInVault: true))
    }

    /// The copy's path: `stem`, with a number when any file of the vault has the name. `![[Plot.png]]` in an older note means
    /// the closest file of that name, so a second one could show there. Graphite asks its index whether a link would go over
    /// to the new file; the command reads no notes, and numbers every name that is taken anywhere.
    private func freePath(in directory: VaultPath, stem: String, fileExtension: String, vault: OpenVault, store: VaultStore) async throws -> VaultPath {
        let takenNames = Set(vault.walk.files.map { file in WikiLinkResolver.caseFoldedKey(file.name) })
        var path = try await store.uniquePath(directory: directory, stem: stem, extension: fileExtension)
        var number = 1
        while takenNames.contains(WikiLinkResolver.caseFoldedKey(path.name)) {
            path = try await store.uniquePath(directory: directory, stem: stem, extension: fileExtension, firstNumber: number)
            number += 1
        }
        return path
    }

    /// The vault's settings, which decide the folder and the link. They are not guessed when their file is there and cannot be read.
    private func settings(of vault: OpenVault, store: VaultStore) async throws -> ObsidianSettings {
        let location = vault.root.appending(path: VaultStore.applicationConfigurationPath)
        switch tool.access.contents(ofFileAt: location, maximumBytes: VaultStore.maximumConfigurationBytes) {
        case .success, .failure(.failed(.ENOENT)): return try await store.settings()
        case .failure(let reason):
            throw CommandFailure("The vault's settings (.obsidian/app.json) cannot be read: \(DiagnosticPresenter.reason(for: reason)). Nothing was changed.")
        }
    }

    // MARK: The note

    private func insertion(of embed: String, before requestedLine: Int?, in note: VaultPath, revision: FileRevision,
                           store: VaultStore) async throws -> (text: String, line: Int) {
        let snapshot = try await store.read(note)
        guard snapshot.revision == revision else { throw GraphiteError.conflict }
        guard !TextEncodingProblem.isUTF16(snapshot.data), let text = String(data: snapshot.data, encoding: .utf8) else {
            throw CommandFailure("\(note.rawValue) \(TextEncodingProblem.description(of: snapshot.data)).")
        }
        return try Self.inserting(embed, before: requestedLine, in: text)
    }

    /// The text with the embed on a line of its own, and that line's number. The line ends as the note's other lines do.
    static func inserting(_ embed: String, before requestedLine: Int?, in text: String) throws(CommandFailure) -> (text: String, line: Int) {
        let source = text as NSString
        let lineEnding = text.utf8.contains(UInt8(ascii: "\r")) && source.range(of: "\r\n").location != NSNotFound ? "\r\n" : "\n"
        let lines = TextLines(text)
        let lineCount = lines.place(of: NSRange(location: source.length, length: 0)).line
        guard let requestedLine, requestedLine <= lineCount else {
            if let requestedLine, requestedLine > lineCount + 1 {
                throw CommandFailure("The note has \(lineCount) lines, so there is no line \(requestedLine).")
            }
            let endsWithNewLine = source.length == 0 || source.hasSuffix("\n")
            return (text + (endsWithNewLine ? "" : lineEnding) + embed + lineEnding, endsWithNewLine ? lineCount : lineCount + 1)
        }
        let location = lines.place(line: requestedLine, column: 1).range.location
        guard location >= FrontmatterLocator.length(in: source) else { throw CommandFailure("Line \(requestedLine) is inside the note's properties.") }
        return (source.replacingCharacters(in: NSRange(location: location, length: 0), with: embed + lineEnding), requestedLine)
    }

    /// Writes the attachment, then the note. A note that changed meanwhile keeps that change, and the copy is taken back.
    private func write(_ attachment: Attachment, edit text: String?, to note: VaultPath, revision: FileRevision,
                       store: VaultStore) async throws -> FileRevision {
        try await store.createDirectory(attachment.path.parent)
        _ = try await store.save(attachment.data, at: attachment.path, expecting: .absent)
        guard let text else { return revision }
        do {
            return try await store.save(Data(text.utf8), at: note, expecting: .revision(revision))
        } catch {
            _ = try? await store.delete(attachment.path, method: .permanent) // The copy made a moment ago; the original is where it was.
            throw error
        }
    }
}
