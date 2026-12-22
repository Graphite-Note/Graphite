/**
 * File: CommandLineTool.swift
 * ---------------------------
 * Layer: Command Line
 * Description: Runs the command its arguments name and returns what to print and the exit code; what a command needs
 *              from outside is passed in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The `graphite` command. It touches nothing of the process itself, so tests run it as a caller does.
struct CommandLineTool: Sendable {
    struct Result: Equatable, Sendable {
        var output = ""
        var errorOutput = ""
        var exitCode: ExitCode
    }

    /// Raised with every release of the command.
    static let version = "0.1.0"

    static let usage = """
        graphite \(version): checks and changes an Obsidian or Graphite vault.

        graphite check <file or folder>...   Checks links, headings, blocks, properties, bases, canvases and drawings.
        graphite move <item> <new path>      Moves or renames a file or folder and rewrites the links to it.
        graphite attach <file> --to <note>   Copies a file to the attachment folder and embeds it in a note.
        graphite pdf <operation> <file.pdf>  Deletes, duplicates, rotates, moves or inserts pages.
        graphite help [command]              Shows this text, or a command's options.
        graphite version                     Shows the version.

        Exit codes: 0 no errors, 1 errors found, 2 nothing was done (wrong arguments, a vault that
        cannot be read, or a change that was refused).

        """

    let currentDirectory: URL
    let cache: CommandCache
    var access = VaultFileAccess()
    /// Returns when a file system call has taken so long that it is given up on.
    var accessDeadline: @Sendable () async -> Void = {
        try? await LiveApplicationClock().sleep(for: AccessDeadline.standard) // Cancelled only as the command ends.
    }

    func run(_ arguments: [String]) async -> Result {
        guard let name = arguments.first else { return Result(errorOutput: Self.usage, exitCode: .failure) }
        let commandArguments = Array(arguments.dropFirst())
        do {
            switch name {
            case "check": return try await CheckCommand(tool: self).run(commandArguments)
            case "move": return try await MoveCommand(tool: self).run(commandArguments)
            case "attach": return try await AttachCommand(tool: self).run(commandArguments)
            case "pdf": return try await PDFCommand(tool: self).run(commandArguments)
            case "help", "--help", "-h": return Result(output: Self.help(for: commandArguments.first), exitCode: .success)
            case "version", "--version": return Result(output: Self.version + "\n", exitCode: .success)
            default: throw CommandFailure("Unknown command “\(name)”. `graphite help` lists the commands.")
            }
        } catch let failure as CommandFailure {
            return Result(errorOutput: "graphite: \(failure.message)\n", exitCode: .failure)
        } catch {
            return Result(errorOutput: "graphite: \(error.localizedDescription)\n", exitCode: .failure)
        }
    }

    private static func help(for command: String?) -> String {
        switch command {
        case "check": CheckCommand.usage
        case "move": MoveCommand.usage
        case "attach": AttachCommand.usage
        case "pdf": PDFCommand.usage
        default: usage
        }
    }

    func location(ofArgument path: String) -> URL {
        URL(filePath: (path as NSString).expandingTildeInPath, relativeTo: currentDirectory).standardizedFileURL
    }
}
