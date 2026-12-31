/**
 * File: ShellCompletionTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: graphite completions: every declared command and option is in the help texts and in each script, and what
 *              zsh and bash, started without anyone's configuration, then complete in a made-up folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import Foundation
import GraphiteTestSupport
import XCTest
@testable import GraphiteCommandLine

final class ShellCompletionTests: XCTestCase {
    private var folder: TemporaryVault!

    override func setUpWithError() throws {
        folder = try TemporaryVault.make(files: [
            "work/Lecture notes.md": "", "work/Slides.pdf": "", "work/Scan.PDF": "", "work/picture.png": "",
            "work/Course/Week.md": "", "home/Folder of home/Inside.md": "", "output": ""
        ], for: self)
    }

    private func run(_ arguments: [String]) async -> CommandLineTool.Result {
        await CommandLineTool(currentDirectory: folder.root, cache: CommandCache(directory: folder.location(of: ".cache"))).run(arguments)
    }

    private func script(_ shell: ShellKind) async throws -> URL {
        let result = await run(["completions", shell.rawValue])
        XCTAssertEqual(result.exitCode, .success, result.errorOutput)
        let location = folder.location(of: shell == .zsh ? "functions/_graphite" : "graphite.\(shell.rawValue)")
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try result.output.write(to: location, atomically: true, encoding: .utf8)
        return location
    }

    /// Runs a program in the made-up folder with nothing of the person's environment.
    private func process(_ program: String, _ arguments: [String]) throws -> (output: String, exitCode: Int32) {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.currentDirectoryURL = folder.location(of: "work")
        process.environment = ["HOME": folder.location(of: "home").path(percentEncoded: false), "PATH": "/usr/bin:/bin",
                               "TERM": "vt100", "LANG": "en_US.UTF-8"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (text, process.terminationStatus)
    }

    // MARK: The declarations

    func testEveryCommandIsInTheHelpAndInEveryScript() async throws {
        for command in CommandName.allCases {
            XCTAssertTrue(CommandLineTool.usage.contains("graphite \(command.rawValue)"), "help does not list \(command.rawValue)")
            let help = await run(["help", command.rawValue])
            XCTAssertEqual(help, CommandLineTool.Result(output: command.usage, exitCode: .success))
        }
        for shell in ShellKind.allCases {
            let text = await run(["completions", shell.rawValue]).output
            for command in CommandName.allCases {
                let declared = switch shell {
                case .zsh: "'\(command.rawValue):\(command.summary)'"
                case .bash: "\(command.rawValue)"
                case .fish: "-a \(command.rawValue) -d '\(command.summary)'"
                }
                XCTAssertTrue(text.contains(declared), "\(shell) does not offer \(command.rawValue)")
                for option in command.acceptedOptions {
                    let name = shell == .fish ? "-l \(option.name.dropFirst(2))" : option.name
                    XCTAssertTrue(text.contains(name), "\(shell) does not offer \(option.name)")
                }
            }
        }
    }

    /// The help texts are prose of their own: they name every declared option and no other.
    func testTheHelpOfACommandNamesItsOptionsAndNoOthers() throws {
        let optionName = try Regex("--[a-z][a-z-]*", as: Substring.self)
        for command in CommandName.allCases where command != .help && command != .version {
            let named = Set(command.usage.matches(of: optionName).map { match in String(match.output) })
            XCTAssertEqual(named, Set(command.acceptedOptions.map(\.name)), command.rawValue)
        }
    }

    func testEveryDeclaredOptionIsAccepted() throws {
        for command in CommandName.allCases {
            var seenNames: Set<String> = []
            for option in command.acceptedOptions where seenNames.insert(option.name).inserted {
                let arguments = option.value == nil ? [option.name] : [option.name, "7"]
                XCTAssertNoThrow(try CommandArguments(arguments, options: command.acceptedOptions), option.name)
            }
        }
    }

    /// The scripts quote these texts, and bash and fish know an option by its name alone.
    func testDeclarationsCanBeWrittenIntoTheScripts() {
        var takesAValue: [String: Bool] = [:]
        var summaries = CommandName.allCases.map(\.summary) + PDFOperation.allCases.map(\.summary)
        for option in CommandName.allCases.flatMap(\.acceptedOptions) {
            summaries.append(option.summary)
            XCTAssertEqual(takesAValue.updateValue(option.value != nil, forKey: option.name) ?? (option.value != nil),
                           option.value != nil, "\(option.name) takes a value in one place and none in another")
        }
        for summary in summaries {
            XCTAssertNil(summary.firstIndex { character in "'\"[]:\\$`".contains(character) }, summary)
        }
    }

    func testCompletionsNeedsOneKnownShell() async {
        for arguments in [["completions"], ["completions", "tcsh"], ["completions", "zsh", "bash"], ["completions", "--json", "zsh"]] {
            let result = await run(arguments)
            XCTAssertEqual(result.exitCode, .failure, "\(arguments)")
            XCTAssertEqual(result.output, "")
            XCTAssertTrue(result.errorOutput.hasPrefix("graphite: "), result.errorOutput)
        }
    }

    // MARK: The shells

    func testTheShellsReadTheScripts() async throws {
        for (shell, program) in [(ShellKind.zsh, "/bin/zsh"), (.bash, "/bin/bash")] {
            let location = try await script(shell)
            let result = try process(program, ["-n", location.path(percentEncoded: false)])
            XCTAssertEqual(result.exitCode, 0, result.output)
        }
    }

    /// What bash is offered for the last word of a line, in any order.
    private func bashReplies(_ words: [String], script: URL) throws -> Set<String> {
        let quoted = words.map { word in "'\(word)'" }.joined(separator: " ")
        let program = """
            source "$1"; COMP_WORDS=(\(quoted)); COMP_CWORD=$((${#COMP_WORDS[@]} - 1)); _graphite
            for reply in "${COMPREPLY[@]}"; do printf '%s\\n' "$reply"; done
            """
        let result = try process("/bin/bash", ["--noprofile", "--norc", "-c", program, "bash", script.path(percentEncoded: false)])
        XCTAssertEqual(result.exitCode, 0, result.output)
        return Set(result.output.split(separator: "\n").map(String.init))
    }

    func testBashOffersCommandsOptionsValuesAndPaths() async throws {
        let location = try await script(.bash)
        func replies(_ words: String...) throws -> Set<String> { try bashReplies(["graphite"] + words, script: location) }
        let everything: Set = ["Course", "Lecture notes.md", "Scan.PDF", "Slides.pdf", "picture.png"]
        XCTAssertEqual(try replies(""), Set(CommandName.allCases.map(\.rawValue)))
        XCTAssertEqual(try replies("c"), ["check", "completions"])
        XCTAssertEqual(try replies("check", "--"), Set(CommandName.check.options.map(\.name)))
        XCTAssertEqual(try replies("check", ""), everything)
        XCTAssertEqual(try replies("check", "Slides.pdf", ""), everything)
        XCTAssertEqual(try replies("check", "--vault", ""), ["Course"])
        XCTAssertEqual(try replies("check", "--vault="), ["Course"])
        XCTAssertEqual(try replies("check", "--vault=Cou"), ["Course"])
        XCTAssertEqual(try replies("check", "--vault", "="), ["Course"])
        XCTAssertEqual(try replies("check", "--vault", "=", "Cou"), ["Course"])
        XCTAssertEqual(try replies("move", "Slides.pdf", ""), everything)
        XCTAssertEqual(try replies("move", "Slides.pdf", "Course/Slides.pdf", ""), [])
        XCTAssertEqual(try replies("attach", ""), everything)
        XCTAssertEqual(try replies("attach", "picture.png", "--to", ""), ["Course", "Lecture notes.md"])
        XCTAssertEqual(try replies("attach", "picture.png", "--line", ""), [])
        XCTAssertEqual(try replies("attach", "--to", "Lecture notes.md", ""), everything)
        XCTAssertEqual(try replies("pdf", ""), Set(PDFOperation.allCases.map(\.rawValue)))
        XCTAssertEqual(try replies("pdf", "delete", ""), ["Course", "Scan.PDF", "Slides.pdf"])
        XCTAssertEqual(try replies("pdf", "--vault", "Course", ""), Set(PDFOperation.allCases.map(\.rawValue)))
        XCTAssertEqual(try replies("pdf", "rotate", "--c"), ["--counterclockwise"])
        XCTAssertEqual(try replies("pdf", "insert", "--"), Set((CommandName.pdf.options + PDFOperation.insert.options).map(\.name)))
        XCTAssertEqual(try replies("pdf", "insert", "Slides.pdf", "--from", ""), ["Course", "Scan.PDF", "Slides.pdf"])
        XCTAssertEqual(try replies("pdf", "move", "Slides.pdf", "--to", ""), [])
        XCTAssertEqual(try replies("completions", ""), ["zsh", "bash", "fish"])
        XCTAssertEqual(try replies("completions", "zsh", ""), [])
        XCTAssertEqual(try replies("help", "p"), ["pdf"])
        XCTAssertEqual(try replies("version", ""), [])
    }

    /// Types each line into an interactive shell, Tab keys included, and Return: what the shell then passes to `graphite`,
    /// one `<word>` for each argument. `graphite` is a function that writes its arguments down.
    private func typed(_ lines: [String], into shell: [String], setup: [String]) throws -> [String] {
        let output = folder.location(of: "output").path(percentEncoded: false)
        let driver = """
            zmodload zsh/zpty
            output=$1; setup=$2; shift 2
            zpty shell "$@"
            # Waits until the shell has written the file, reading what it prints so that it never waits on us.
            answer() {
                local deadline=$((SECONDS + 30)) ignored
                while [[ ! -f $output ]]; do
                    while zpty -r -t shell ignored 2>/dev/null; do :; done
                    (( SECONDS < deadline )) || { print -r -- "no answer"; exit 1 }
                    sleep 0.02
                done
                print -r -- "$(<$output)"
                rm -f $output
            }
            rm -f $output
            zpty -w shell ". $setup"
            answer
            while IFS= read -r line; do
                zpty -w -n shell "$line"$'\\r'
                answer
            done
            zpty -d shell
            """
        let setupLocation = folder.location(of: "setup")
        let fake = "graphite() { { printf '<%s>' \"$@\"; echo; } > '\(output).part'; mv '\(output).part' '\(output)'; }"
        try (setup + [fake, "echo ready > '\(output)'"]).joined(separator: "\n")
            .write(to: setupLocation, atomically: true, encoding: .utf8)
        let linesLocation = folder.location(of: "lines")
        try lines.map { line in line + "\n" }.joined().write(to: linesLocation, atomically: true, encoding: .utf8)
        let driverLocation = folder.location(of: "driver")
        try driver.write(to: driverLocation, atomically: true, encoding: .utf8)
        let command = "exec /bin/zsh -f \"$0\" \"$@\" < \"\(linesLocation.path(percentEncoded: false))\""
        let result = try process("/bin/sh", ["-c", command, driverLocation.path(percentEncoded: false), output,
                                             setupLocation.path(percentEncoded: false)] + shell)
        XCTAssertEqual(result.exitCode, 0, result.output)
        let answers = result.output.split(separator: "\n").map(String.init)
        XCTAssertEqual(answers.first, "ready", result.output)
        return Array(answers.dropFirst())
    }

    private func assertTyping(_ cases: [(line: String, arguments: String)], into shell: [String], setup: [String],
                              file: StaticString = #filePath, line: UInt = #line) throws {
        let answers = try typed(cases.map(\.line), into: shell, setup: setup)
        XCTAssertEqual(answers.count, cases.count, "\(answers)", file: file, line: line)
        for (testCase, answer) in zip(cases, answers) {
            XCTAssertEqual(answer, testCase.arguments, "typed \(testCase.line.debugDescription)", file: file, line: line)
        }
    }

    private func zshSetup() async throws -> [String] {
        let functions = try await script(.zsh).deletingLastPathComponent().path(percentEncoded: false)
        return ["fpath=('\(functions)' $fpath)", "autoload -Uz compinit", "compinit -D -u"]
    }

    func testBashTypesWhatTabCompletes() async throws {
        let location = try await script(.bash).path(percentEncoded: false)
        try assertTyping([
            ("graphite che\t", "<check>"),
            ("graphite check --sk\t", "<check><--skip-outside-vault>"),
            ("graphite check Lec\t", "<check><Lecture notes.md>"),
            ("graphite check Lecture\\ no\t", "<check><Lecture notes.md>"),
            ("graphite check \"Lecture no\t", "<check><Lecture notes.md>"),
            ("graphite check Cou\tW\t", "<check><Course/Week.md>"),
            ("graphite check --vault Cou\t", "<check><--vault><Course/>"),
            ("graphite check --vault=Cou\t", "<check><--vault=Course/>"),
            ("graphite check ~/Fol\t", "<check><\(folder.location(of: "home").path(percentEncoded: false))/Folder of home/>"),
            ("graphite attach pic\t--to Lec\t", "<attach><picture.png><--to><Lecture notes.md>"),
            ("graphite pdf ins\tSli\t", "<pdf><insert><Slides.pdf>"),
            ("graphite completions z\t", "<completions><zsh>")
        ], into: ["/bin/bash", "--noprofile", "--norc", "-i"], setup: ["source '\(location)'"])
    }

    func testZshTypesWhatTabCompletes() async throws {
        // zsh takes the slash after a folder away again when the line is entered right there.
        try assertTyping([
            ("graphite che\t", "<check>"),
            ("graphite check --sk\t", "<check><--skip-outside-vault>"),
            ("graphite check Lec\t", "<check><Lecture notes.md>"),
            ("graphite check Cou\tW\t", "<check><Course/Week.md>"),
            ("graphite check --vault \t", "<check><--vault><Course>"),
            ("graphite check --vault=Cou\t", "<check><--vault=Course>"),
            ("graphite check ~/Fol\t", "<check><\(folder.location(of: "home").path(percentEncoded: false))/Folder of home>"),
            ("graphite attach pic\t--to Lec\t", "<attach><picture.png><--to><Lecture notes.md>"),
            ("graphite pdf ins\tSli\t", "<pdf><insert><Slides.pdf>"),
            ("graphite pdf rotate --count\t", "<pdf><rotate><--counterclockwise>"),
            ("graphite completions z\t", "<completions><zsh>")
        ], into: ["/bin/zsh", "-f", "-i"], setup: try await zshSetup())
    }

    /// With the `_all_matches` completer, one Tab writes every candidate on the line. A folder's slash is gone again
    /// once zsh has written the next candidate after it.
    func testZshOffersExactlyTheseCandidates() async throws {
        let setup = try await zshSetup() + ["zstyle ':completion:*' completer _all_matches _complete",
                                            "zstyle ':completion:*:all-matches:*' insert true"]
        let cases: [(line: String, candidates: [String])] = [
            ("graphite \t", CommandName.allCases.map(\.rawValue)),
            ("graphite check --\t", CommandName.check.options.map(\.name)),
            ("graphite pdf \t", PDFOperation.allCases.map(\.rawValue)),
            ("graphite pdf insert --\t", (CommandName.pdf.options + PDFOperation.insert.options).map(\.name)),
            ("graphite pdf delete \t", ["Course", "Scan.PDF", "Slides.pdf"]),
            ("graphite pdf insert Slides.pdf --from \t", ["Course", "Scan.PDF", "Slides.pdf"]),
            ("graphite attach picture.png --to \t", ["Course", "Lecture notes.md"]),
            ("graphite completions \t", ShellKind.allCases.map(\.rawValue))
        ]
        let answers = try typed(cases.map(\.line), into: ["/bin/zsh", "-f", "-i"], setup: setup)
        XCTAssertEqual(answers.count, cases.count, "\(answers)")
        for (testCase, answer) in zip(cases, answers) {
            let words = answer.dropFirst().dropLast().components(separatedBy: "><")
            // The arguments typed before the word Tab completed, which stands empty or as `--`.
            let given = testCase.line.dropLast().split(separator: " ").dropFirst().filter { word in word != "--" }
            XCTAssertEqual(words.dropFirst(given.count).sorted(), testCase.candidates.sorted(), "typed \(testCase.line.debugDescription): \(answer)")
        }
    }
}
