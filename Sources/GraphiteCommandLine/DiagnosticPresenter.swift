/**
 * File: DiagnosticPresenter.swift
 * -------------------------------
 * Layer: Command Line
 * Description: The words of every diagnostic, for a person or an agent that reads the command's output.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// Puts a diagnostic into words. The rule's code beside them is what a program goes by.
enum DiagnosticPresenter {
    static func message(for problem: VaultProblem) -> String {
        switch problem {
        case .unresolvedTarget(let target, let isEmbed):
            return "No file in the vault answers the \(isEmbed ? "embed" : "link") “\(target)”."
        case .missingSection(let subpath, let note): return message(forMissing: subpath, in: note)
        case .invalidFrontmatter(let problem): return message(for: problem)
        case .invalidBase(let error): return error.localizedDescription
        case .incompleteBase(let issue): return "A part of the base cannot be read and is left out: \(issue)"
        case .invalidCanvas(let error): return error.localizedDescription
        case .propertyTypeMismatch(let key, let declaredType):
            return "The value of “\(key)” does not fit its type, \(name(of: declaredType)) (.obsidian/types.json)."
        case .drawingWithoutEditingData(let wasDiscarded):
            return wasDiscarded
                ? "The drawing's strokes can no longer be edited: another app changed the picture. It still shows."
                : "The drawing has no editing data, so its strokes cannot be edited. It still shows."
        case .unknownFile(let contents): return "The file was not checked: \(reason(for: contents))."
        case .unknownTarget(let target, let file, let contents):
            guard let file else {
                return "Whether a file answers “\(target)” is not known: a folder of the vault could not be listed, as \(reason(for: contents))."
            }
            return "Whether “\(target)” leads to its place is not known: \(file.rawValue) was not read, as \(reason(for: contents))."
        }
    }

    /// In a sentence, after "as" or a colon.
    static func reason(for contents: UnknownFileContents) -> String {
        switch contents {
        case .inTheCloud: "it is only in iCloud and is not downloaded for a check"
        case .tooLarge(let maximumBytes): "it is larger than \(maximumBytes / 1_048_576) MB"
        case .permissionDenied: "macOS refused access to it"
        case .notText: "it is not UTF-8 text"
        case .damagedPicture: "its picture is damaged"
        case .failed(let code): "reading it failed (\(String(cString: strerror(code.rawValue))))"
        }
    }

    private static func message(forMissing subpath: NoteSubpath, in note: VaultPath) -> String {
        switch subpath {
        case .heading(let heading): "\(note.rawValue) has no heading “\(heading)”."
        case .block(let identifier): "\(note.rawValue) has no block “^\(identifier)”."
        case .footnote(let identifier): "\(note.rawValue) has no footnote “[^\(identifier)]”."
        }
    }

    private static func message(for problem: FrontmatterProblem) -> String {
        switch problem {
        case .invalidYAML(let reason): "The properties are not valid YAML: \(reason)."
        case .notAMapping: "The properties are not a list of names and values, so Obsidian reads none of them."
        case .tooComplex: "The properties nest or repeat themselves too much to be read safely."
        }
    }

    private static func name(of type: PropertyType) -> String {
        switch type {
        case .text: "text"
        case .multitext: "a list"
        case .number: "a number"
        case .checkbox: "a checkbox (true or false)"
        case .date: "a date (YYYY-MM-DD)"
        case .datetime: "a date and time (YYYY-MM-DDTHH:mm:ss)"
        case .tags: "tags (text or a list of texts)"
        case .aliases: "aliases (text or a list of texts)"
        }
    }
}
