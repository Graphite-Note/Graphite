/**
 * File: InlineTitleRenaming.swift
 * -------------------------------
 * Layer: UI
 * Description: The phone's inline title as the note's name: shown above the properties in every view, edited in Live
 *              Preview and Source mode, where a typed name renames the file through the workspace's rename (links
 *              follow as the vault says), with a short message under the title when the name cannot be used.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import Foundation
import GraphiteCore

/// What a finished edit of the inline title does with the text typed in it.
enum InlineTitleEdit: Equatable {
    /// Nothing typed, or the note's own name: the title shows the note's name again and nothing is renamed.
    case keep
    /// The note is renamed to this name (without `.md`).
    case rename(to: String)

    /// The edit of `typed`, for the note now named `currentName`. Line breaks pasted into the field read as spaces, and
    /// the spaces around the name go, as the file list's Rename trims them.
    static func outcome(typed: String, currentName: String) -> InlineTitleEdit {
        let name = typed.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == currentName { return .keep }
        return .rename(to: name)
    }
}

/// Whether a note shows its name above its text: on the phone always, as the name's only place and where New Note puts
/// the cursor; elsewhere as Settings › Appearance › Show Inline Title (the vault's `showInlineTitle`) says.
enum InlineTitleVisibility {
    static func isShown(settingShowsIt: Bool, device: SettingsDevice) -> Bool {
        switch device {
        case .phone: true
        case .pad, .mac: settingShowsIt
        }
    }

    /// Whether `text` opens, after its frontmatter and blank lines, with a top-level heading that is `name` (letter case and
    /// spaces aside). The phone and the Mac then leave the inline title out, so the name shows once, as that heading. Reads only up to
    /// the first line of text, however long the note.
    static func openingHeadingRepeats(_ name: String, in text: String) -> Bool {
        var remainder = Substring(text)
        func nextLine() -> Substring? {
            guard !remainder.isEmpty else { return nil }
            let end = remainder.firstIndex(of: "\n") ?? remainder.endIndex
            let line = remainder[..<end]
            remainder = end < remainder.endIndex ? remainder[remainder.index(after: end)...] : ""
            return line.hasSuffix("\r") ? line.dropLast() : line
        }
        var line = nextLine()
        if line?.trimmingCharacters(in: .whitespaces) == "---" {
            repeat { line = nextLine() } while line.map({ $0.trimmingCharacters(in: .whitespaces) != "---" }) ?? false
            line = nextLine()
        }
        while let blank = line, blank.trimmingCharacters(in: .whitespaces).isEmpty { line = nextLine() }
        guard let heading = line, heading.hasPrefix("# ") else { return false }
        return heading.dropFirst(2).trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }
}

/// What the phone's editable inline title needs to rename its note.
struct InlineTitleRenaming {
    /// Why a typed name cannot be the note's (a character a file name cannot hold, a name taken in its folder), said
    /// under the title; nil when it can.
    let problem: @MainActor (String) -> String?
    /// Renames the note and returns its name afterwards: the new one, or the old one when the rename did not happen.
    let rename: @MainActor (String) async -> String
}

extension WorkspaceModel {
    /// The renaming of `session`'s note from its inline title: the file list's own rename, so links follow the vault's
    /// "Automatically update internal links", and the note keeps its tab, its text and its undo history.
    func inlineTitleRenaming(of session: MarkdownSession) -> InlineTitleRenaming {
        InlineTitleRenaming(problem: { [weak self, weak session] name in
            guard let self, let session else { return nil }
            return self.inlineTitleProblem(name, renaming: session.path)
        }, rename: { [weak self, weak session] name in
            guard let session else { return name }
            await self?.rename(session.path, to: name)
            return session.path.stem
        })
    }

    /// Why `name` cannot be the name of the note at `path`, said in a few words under the title; nil when it can.
    func inlineTitleProblem(_ name: String, renaming path: VaultPath) -> String? {
        if let problem = FileNameRules.problem(with: name, isNote: true) { return problem }
        let fileExtension = (path.name as NSString).pathExtension
        let fileName = fileExtension.isEmpty ? name : name + "." + fileExtension
        guard fileName != path.name, let destination = try? path.parent.appending(fileName) else { return nil } // Refused above if unusable.
        guard isTakenByAnotherItem(destination, movingFrom: path) else { return nil }
        return "A note named “\(name)” is already in this folder."
    }
}
