/**
 * File: CommandDeclarations.swift
 * -------------------------------
 * Layer: Command Line
 * Description: The command's subcommands, their options and what their arguments name, in one place for the parser,
 *              `help` and the shell completions.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

/// What a word of the command line names, as far as a shell can complete it.
enum ArgumentValue: Equatable, Sendable {
    /// A file, or a folder on the way to one. With extensions (lowercase), only files that have one of them.
    case file(extensions: [String])
    /// A file or a folder, any one.
    case fileOrFolder
    case folder
    /// One of these words.
    case choice([Choice])
    /// A number, a name or a hash, which nothing can complete.
    case text

    struct Choice: Equatable, Sendable {
        let word: String
        /// Shown beside the word by shells that can. It holds no quote, bracket, colon or backslash.
        let summary: String
    }

    static let note = ArgumentValue.file(extensions: ["md", "markdown"])
    static let pdf = ArgumentValue.file(extensions: ["pdf"])
}

/// One option of a subcommand.
struct CommandOption: Equatable, Sendable {
    /// With its dashes.
    let name: String
    /// What follows it; nil for an option that stands alone.
    let value: ArgumentValue?
    /// As `ArgumentValue.Choice.summary`.
    let summary: String

    init(_ name: String, _ value: ArgumentValue? = nil, _ summary: String) {
        self.name = name
        self.value = value
        self.summary = summary
    }
}

/// An argument that is no option, such as a path.
struct CommandArgument: Equatable, Sendable {
    let label: String
    let value: ArgumentValue

    init(_ label: String, _ value: ArgumentValue) {
        self.label = label
        self.value = value
    }
}

/// The subcommands. A new one does not build until it has a declaration, a help text and something that runs it.
enum CommandName: String, CaseIterable, Sendable {
    case check, move, attach, pdf, completions, help, version

    var summary: String {
        switch self {
        case .check: "Checks links, headings, blocks, properties, bases, canvases and drawings"
        case .move: "Moves or renames a file or folder and rewrites the links to it"
        case .attach: "Copies a file to the attachment folder and embeds it in a note"
        case .pdf: "Deletes, duplicates, rotates, moves or inserts pages"
        case .completions: "Prints a completion script for a shell"
        case .help: "Shows the commands, or the options of one"
        case .version: "Shows the version"
        }
    }

    /// The options the subcommand takes, whatever its arguments.
    var options: [CommandOption] {
        switch self {
        case .check: [
            CommandOption("--json", nil, "Print one JSON object instead of lines of text"),
            CommandOption("--vault", .folder, "The vault, when no folder above the files holds .obsidian"),
            CommandOption("--save-baseline", .folder, "Note the problems the files have now, before an edit"),
            CommandOption("--baseline", .folder, "Report only problems that were not noted before the edit"),
            CommandOption("--skip-outside-vault", nil, "Do nothing for files that are in no vault")
        ]
        case .move: WriteOptions.declarations + [CommandOption("--allow-incomplete", nil, "Move although some links stay as they are")]
        case .attach: WriteOptions.declarations + [
            CommandOption("--to", .note, "The note"),
            CommandOption("--name", .text, "Another name for the copy, without its extension"),
            CommandOption("--line", .text, "Put the embed before this line"),
            CommandOption("--no-embed", nil, "Copy the file and leave the note as it is")
        ]
        case .pdf: WriteOptions.declarations
        case .completions, .help, .version: []
        }
    }

    /// The arguments that are no options, in order.
    var arguments: [CommandArgument] {
        switch self {
        case .check: [CommandArgument("file or folder", .fileOrFolder)]
        case .move: [CommandArgument("file or folder", .fileOrFolder), CommandArgument("new path", .fileOrFolder)]
        case .attach: [CommandArgument("file", .file(extensions: []))]
        case .pdf: [CommandArgument("operation", .choice(PDFOperation.allCases.map { operation in
            ArgumentValue.Choice(word: operation.rawValue, summary: operation.summary)
        })), CommandArgument("PDF", .pdf)]
        case .completions: [CommandArgument("shell", .choice(ShellKind.allCases.map { shell in
            ArgumentValue.Choice(word: shell.rawValue, summary: "A script for \(shell.rawValue)")
        }))]
        case .help: [CommandArgument("command", .choice(Self.allCases.map { command in
            ArgumentValue.Choice(word: command.rawValue, summary: command.summary)
        }))]
        case .version: []
        }
    }

    /// Whether the last argument may be given again and again.
    var repeatsLastArgument: Bool { self == .check }

    /// Every option the parser takes, those of the PDF operations included.
    var acceptedOptions: [CommandOption] {
        self == .pdf ? options + PDFOperation.allCases.flatMap(\.options) : options
    }

    var usage: String {
        switch self {
        case .check: CheckCommand.usage
        case .move: MoveCommand.usage
        case .attach: AttachCommand.usage
        case .pdf: PDFCommand.usage
        case .completions: CompletionsCommand.usage
        case .help, .version: CommandLineTool.usage
        }
    }
}

/// The operations of `graphite pdf`, each with the options of its own.
enum PDFOperation: String, CaseIterable, Sendable {
    case delete, duplicate, rotate, move, insert

    var summary: String {
        switch self {
        case .delete: "Deletes pages"
        case .duplicate: "Copies pages, each after itself"
        case .rotate: "Rotates pages"
        case .move: "Moves one page"
        case .insert: "Inserts the pages of another PDF"
        }
    }

    var options: [CommandOption] {
        let pages = CommandOption("--pages", .text, "The pages, such as 2,4-6")
        return switch self {
        case .delete, .duplicate: [pages]
        case .rotate: [pages, CommandOption("--counterclockwise", nil, "Rotate to the left")]
        case .move: [CommandOption("--page", .text, "The page to move"), CommandOption("--to", .text, "Where it goes")]
        case .insert: [CommandOption("--from", .pdf, "The PDF to take the pages from"),
                       CommandOption("--at", .text, "The number the first inserted page gets")]
        }
    }
}

/// The shells `graphite completions` writes a script for.
enum ShellKind: String, CaseIterable, Sendable {
    case zsh, bash, fish
}
