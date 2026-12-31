/**
 * File: ShellCompletionScript.swift
 * ---------------------------------
 * Layer: Command Line
 * Description: Writes the completion scripts of zsh, bash and fish from the command's declarations. The scripts hold
 *              all they offer and never run the command.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

enum ShellCompletionScript {
    static func text(for shell: ShellKind) -> String {
        let lines = switch shell {
        case .zsh: zshLines()
        case .bash: bashLines()
        case .fish: fishLines()
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A glob for the files with an extension, in either case: `*.[pP][dD][fF]`.
    private static func pattern(_ fileExtension: String) -> String {
        "*." + fileExtension.map { character in character.isLetter ? "[\(character)\(character.uppercased())]" : String(character) }.joined()
    }

    private static func header(_ shell: ShellKind) -> String {
        "# Completions of the graphite command \(CommandLineTool.version), written by `graphite completions \(shell.rawValue)`."
    }

    // MARK: zsh

    private static func zshLines() -> [String] {
        var lines = ["#compdef graphite", header(.zsh), "", "_graphite() {",
                     "    local curcontext=\"$curcontext\" state line",
                     "    typeset -A opt_args",
                     "    local -a commands operation_options",
                     "    _arguments -C '1:command:->command' '*::argument:->argument' && return 0",
                     "    case $state in",
                     "    command)",
                     "        commands=("]
        lines += CommandName.allCases.map { command in "            '\(command.rawValue):\(command.summary)'" }
        lines += ["        )",
                  "        _describe -t commands 'graphite command' commands",
                  "        ;;",
                  "    argument)",
                  "        case $words[1] in"]
        lines += CommandName.allCases.flatMap(zshCase)
        return lines + ["        esac",
                        "        ;;",
                        "    esac",
                        "}",
                        "",
                        "# Loaded from a folder of fpath, or sourced after compinit.",
                        "if [ \"$funcstack[1]\" = _graphite ]; then",
                        "    _graphite \"$@\"",
                        "else",
                        "    compdef _graphite graphite",
                        "fi"]
    }

    /// The branch that completes what follows one command; nothing for a command that takes nothing.
    private static func zshCase(_ command: CommandName) -> [String] {
        var specifications = command.options.map(zshSpecification)
        for (index, argument) in command.arguments.enumerated() {
            let repeats = command.repeatsLastArgument && index == command.arguments.count - 1
            specifications.append("'\(repeats ? "*" : String(index + 1)):\(argument.label):\(zshAction(argument.value))'")
        }
        guard !specifications.isEmpty else { return [] }
        var lines = ["        \(command.rawValue))"]
        if command == .pdf {
            let operations = PDFOperation.allCases.map(\.rawValue).joined(separator: "|")
            lines.append("            case ${words[(r)(\(operations))]} in")
            lines += PDFOperation.allCases.map { operation in
                "            \(operation.rawValue)) operation_options=(\(operation.options.map(zshSpecification).joined(separator: " "))) ;;"
            }
            lines.append("            esac")
            specifications.insert("$operation_options", at: 0)
        }
        return lines + ["            _arguments -S " + specifications.joined(separator: " \\\n                "), "            ;;"]
    }

    private static func zshSpecification(_ option: CommandOption) -> String {
        guard let value = option.value else { return "'\(option.name)[\(option.summary)]'" }
        // `=` takes the value as the next word or after `=`, as the command does.
        return "'\(option.name)=[\(option.summary)]:value:\(zshAction(value))'"
    }

    /// What follows the second colon of an `_arguments` specification, inside single quotes.
    private static func zshAction(_ value: ArgumentValue) -> String {
        switch value {
        case .file(let extensions) where extensions.isEmpty: "_files"
        // One pattern in parentheses would be read as glob qualifiers, so only alternatives get them.
        case .file(let extensions) where extensions.count == 1: "_files -g \"\(pattern(extensions[0]))\""
        case .file(let extensions): "_files -g \"(\(extensions.map(pattern).joined(separator: "|")))\""
        case .fileOrFolder: "_files"
        case .folder: "_files -/"
        case .choice(let choices): "((" + choices.map { choice in "\(choice.word)\\:\"\(choice.summary)\"" }.joined(separator: " ") + "))"
        case .text: " "
        }
    }

    // MARK: bash

    /// For the bash 3.2 of macOS, which has neither `compopt` nor `mapfile`, and without the bash-completion package.
    private static func bashLines() -> [String] {
        var lines = [header(.bash), """

            # Adds the words of $2 that begin with $1.
            _graphite_words() {
                local candidate
                for candidate in $2; do
                    case $candidate in "$1"*) COMPREPLY[${#COMPREPLY[@]}]=$candidate ;; esac
                done
            }

            # Adds the paths that begin with $2: with $1 -d folders, with -f files and folders. Given patterns after $2,
            # only the files that match one of them.
            _graphite_paths() {
                local kind=$1 word=$2 candidate pattern
                shift 2
                word=${word#[\\"\\']}
                word=${word//\\\\/}
                while IFS= read -r candidate; do
                    if [ $# -gt 0 ] && [ ! -d "${candidate/#\\~/$HOME}" ]; then
                        for pattern in "$@"; do
                            [[ $candidate == $pattern ]] && COMPREPLY[${#COMPREPLY[@]}]=$candidate
                        done
                    else
                        COMPREPLY[${#COMPREPLY[@]}]=$candidate
                    fi
                done < <(compgen "$kind" -- "$word")
            }

            # Counts the arguments before the cursor that are no options and no values of the options in $1.
            _graphite_position() {
                local index=2
                position=0
                first_argument=
                while [ $index -lt $COMP_CWORD ]; do
                    case ${COMP_WORDS[index]} in
                    -*)
                        case " $1 " in
                        *" ${COMP_WORDS[index]} "*)
                            [ "${COMP_WORDS[index+1]}" = = ] && index=$((index + 1))
                            index=$((index + 1))
                            ;;
                        esac
                        ;;
                    =) index=$((index + 1)) ;;
                    *)
                        [ $position -eq 0 ] && first_argument=${COMP_WORDS[index]}
                        position=$((position + 1))
                        ;;
                    esac
                    index=$((index + 1))
                done
            }

            _graphite() {
                local word=${COMP_WORDS[COMP_CWORD]} previous=${COMP_WORDS[COMP_CWORD-1]} position first_argument options
                COMPREPLY=()
                # --option=value is one word to bash 3.2 and three to later ones. Only the value is replaced.
                case $word in
                --*=*) previous=${word%%=*} word=${word#*=} ;;
                =) word= ;;
                *) [ "$previous" = = ] && previous=${COMP_WORDS[COMP_CWORD-2]} ;;
                esac
                if [ "$COMP_CWORD" -eq 1 ]; then
                    _graphite_words "$word" "\(CommandName.allCases.map(\.rawValue).joined(separator: " "))"
                    return
                fi
                case ${COMP_WORDS[1]} in
            """]
        for command in CommandName.allCases where !command.acceptedOptions.isEmpty || !command.arguments.isEmpty {
            lines.append("    \(command.rawValue))")
            let valueOptions = command.acceptedOptions.filter { option in option.value != nil }
            var seenNames: Set<String> = []
            let uniqueValueOptions = valueOptions.filter { option in seenNames.insert(option.name).inserted }
            if !uniqueValueOptions.isEmpty {
                lines.append("        case $previous in")
                lines += uniqueValueOptions.compactMap { option in
                    option.value.map { value in "        \(option.name)) \(bashAction(value))return ;;" }
                }
                lines.append("        esac")
            }
            lines.append("        _graphite_position \"\(uniqueValueOptions.map(\.name).joined(separator: " "))\"")
            if !command.acceptedOptions.isEmpty {
                lines.append("        options=\"\(command.options.map(\.name).joined(separator: " "))\"")
                if command == .pdf {
                    lines.append("        case $first_argument in")
                    lines += PDFOperation.allCases.map { operation in
                        "        \(operation.rawValue)) options=\"$options \(operation.options.map(\.name).joined(separator: " "))\" ;;"
                    }
                    lines.append("        esac")
                }
                lines.append("        case $word in -*) _graphite_words \"$word\" \"$options\"; return ;; esac")
            }
            lines.append("        case $position in")
            for (index, argument) in command.arguments.enumerated() {
                let repeats = command.repeatsLastArgument && index == command.arguments.count - 1
                lines.append("        \(repeats ? "*" : String(index))) \(bashAction(argument.value));;")
            }
            lines += ["        esac", "        ;;"]
        }
        // `filenames` adds the slash after a folder and escapes spaces.
        return lines + ["    esac", "}", "", "complete -o filenames -F _graphite graphite"]
    }

    /// The statement that fills the replies for a value, ending in `; `; nothing for a value nothing can complete.
    private static func bashAction(_ value: ArgumentValue) -> String {
        switch value {
        case .file(let extensions):
            "_graphite_paths -f \"$word\"" + extensions.map { fileExtension in " '\(pattern(fileExtension))'" }.joined() + "; "
        case .fileOrFolder: "_graphite_paths -f \"$word\"; "
        case .folder: "_graphite_paths -d \"$word\"; "
        case .choice(let choices): "_graphite_words \"$word\" \"\(choices.map(\.word).joined(separator: " "))\"; "
        case .text: ""
        }
    }

    // MARK: fish

    private static func fishLines() -> [String] {
        var seenNames: Set<String> = []
        let valueNames = CommandName.allCases.flatMap(\.acceptedOptions)
            .filter { option in option.value != nil && seenNames.insert(option.name).inserted }
            .map(\.name)
        var lines = [header(.fish), """

            function __graphite_using
                set -l words (commandline -opc)
                test (count $words) -ge 2; and test "$words[2]" = $argv[1]
            end

            # Whether the command is $argv[1] and $argv[2] arguments that are no options stand before the cursor.
            function __graphite_at
                __graphite_using $argv[1]; or return 1
                set -l words (commandline -opc)
                set -e words[1 2]
                set -l position 0
                set -l is_value 0
                for word in $words
                    if test $is_value = 1
                        set is_value 0
                        continue
                    end
                    switch $word
                        case \(valueNames.joined(separator: " "))
                            set is_value 1
                        case '-*'
                        case '*'
                            set position (math $position + 1)
                    end
                end
                test $position -eq $argv[2]
            end

            complete -c graphite -f
            """]
        lines += CommandName.allCases.map { command in
            "complete -c graphite -n __fish_use_subcommand -a \(command.rawValue) -d '\(command.summary)'"
        }
        for command in CommandName.allCases {
            let condition = "__graphite_using \(command.rawValue)"
            lines += command.options.map { option in fishOption(option, condition: condition) }
            if command == .pdf {
                for operation in PDFOperation.allCases {
                    let operationCondition = "\(condition); and __fish_seen_subcommand_from \(operation.rawValue)"
                    lines += operation.options.map { option in fishOption(option, condition: operationCondition) }
                }
            }
            for (index, argument) in command.arguments.enumerated() {
                let repeats = command.repeatsLastArgument && index == command.arguments.count - 1
                let place = repeats ? condition : "__graphite_at \(command.rawValue) \(index)"
                switch argument.value {
                case .choice(let choices):
                    lines += choices.map { choice in "complete -c graphite -n '\(place)' -a \(choice.word) -d '\(choice.summary)'" }
                case .file, .fileOrFolder, .folder, .text:
                    lines.append("complete -c graphite -n '\(place)' \(fishValue(argument.value))")
                }
            }
        }
        return lines
    }

    private static func fishOption(_ option: CommandOption, condition: String) -> String {
        let value = option.value.map { value in " -r " + fishValue(value) } ?? ""
        return "complete -c graphite -n '\(condition)' -l \(option.name.dropFirst(2))\(value) -d '\(option.summary)'"
    }

    /// The switches of `complete` that offer a value.
    private static func fishValue(_ value: ArgumentValue) -> String {
        switch value {
        case .file(let extensions) where extensions.isEmpty: "-F"
        case .file(let extensions):
            "-f -a '(\(extensions.map { fileExtension in "__fish_complete_suffix .\(fileExtension)" }.joined(separator: "; ")))'"
        case .fileOrFolder: "-F"
        case .folder: "-f -a '(__fish_complete_directories (commandline -ct))'"
        case .choice(let choices): "-f -a '\(choices.map(\.word).joined(separator: " "))'"
        case .text: "-f"
        }
    }
}
