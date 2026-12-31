/**
 * File: CompletionsCommand.swift
 * ------------------------------
 * Layer: Command Line
 * Description: graphite completions: prints the completion script of a shell.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

struct CompletionsCommand: Sendable {
    static let usage = """
        graphite completions zsh|bash|fish

        Prints a script that lets the shell complete the commands, their options and paths with the Tab key.
        Homebrew installs it with the command. Without Homebrew, this turns it on in the open shell:

          zsh     source <(graphite completions zsh)      (after compinit)
          bash    eval "$(graphite completions bash)"
          fish    graphite completions fish | source

        """

    func run(_ arguments: [String]) throws(CommandFailure) -> CommandLineTool.Result {
        let commandArguments = try CommandArguments(arguments, options: CommandName.completions.acceptedOptions)
        guard commandArguments.paths.count == 1, let shell = ShellKind(rawValue: commandArguments.paths[0]) else {
            throw CommandFailure("Name one shell: \(ShellKind.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return CommandLineTool.Result(output: ShellCompletionScript.text(for: shell), exitCode: .success)
    }
}
