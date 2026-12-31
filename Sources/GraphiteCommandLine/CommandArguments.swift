/**
 * File: CommandArguments.swift
 * ----------------------------
 * Layer: Command Line
 * Description: Splits a command's arguments into options and paths, and the exit codes and errors all commands share.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation

enum ExitCode: Int32, Sendable {
    case success = 0
    case problemsFound = 1
    /// The arguments were wrong, the vault could not be read, or a change was refused. Nothing was checked or changed.
    case failure = 2
}

/// Why a command did nothing, in words for whoever called it.
struct CommandFailure: Error, Equatable {
    let message: String

    init(_ message: String) { self.message = message }
}

enum CommandJSON {
    static func line(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self) + "\n"
    }
}

/// The arguments after a command's name, read by the options the command takes.
struct CommandArguments: Equatable {
    private(set) var paths: [String] = []
    private var flags: Set<String> = []
    private var values: [String: String] = [:]

    /// - Parameter options: The options the command declares. One with a value takes the next argument or what follows `=`.
    init(_ arguments: [String], options: [CommandOption]) throws(CommandFailure) {
        let flagNames = Set(options.filter { option in option.value == nil }.map(\.name))
        let valueNames = Set(options.filter { option in option.value != nil }.map(\.name))
        var remaining = arguments[...]
        while let argument = remaining.popFirst() {
            if argument == "--" {
                paths += remaining
                return
            }
            guard argument.hasPrefix("-"), argument != "-" else { paths.append(argument); continue }
            let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if flagNames.contains(argument) {
                flags.insert(argument)
            } else if valueNames.contains(parts[0]) {
                guard let value = parts.count > 1 ? parts[1] : remaining.popFirst(), !value.isEmpty else {
                    throw CommandFailure("\(parts[0]) needs a value.")
                }
                guard values.updateValue(value, forKey: parts[0]) == nil else { throw CommandFailure("\(parts[0]) is given twice.") }
            } else {
                throw CommandFailure("Unknown option \(argument).")
            }
        }
    }

    func has(_ flagName: String) -> Bool { flags.contains(flagName) }
    func value(of valueName: String) -> String? { values[valueName] }
}
