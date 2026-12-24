/**
 * File: InlineTitleRenaming.swift
 * -------------------------------
 * Layer: UI
 * Description: The phone's inline title as the note's name: shown above the properties in every view, edited in Live
 *              Preview and Source mode, where a typed name renames the file through the workspace's rename (links
 *              follow as the vault says), with a short message under the title when the name cannot be used.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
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

    /// Whether the field, holding `typed`, takes the name a rename made elsewhere (another window, iCloud, the file
    /// list) gave the note, once `previousName`. A name being typed stays, but a field with only the cursor in it takes
    /// the new name: keeping the old one, it renamed the note back when the cursor left.
    static func showsNameGivenElsewhere(typed: String, previousName: String, isEditing: Bool) -> Bool {
        !isEditing || typed == previousName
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

    /// Whether the heading a note opens with (`openingHeading(of:)`) is `name`, letter case and spaces aside. A name cannot
    /// hold a colon, so "Week 1: Sampling" is the name of "Week 1 - Sampling" too. The phone and the Mac then leave the
    /// inline title out, so the name shows once, as that heading.
    static func isName(_ name: String, openingHeading: String?) -> Bool {
        guard let openingHeading else { return false }
        let name = name.trimmingCharacters(in: .whitespaces)
        return openingHeading.caseInsensitiveCompare(name) == .orderedSame
            || openingHeading.replacingOccurrences(of: ": ", with: " - ").caseInsensitiveCompare(name) == .orderedSame
    }

    /// The top-level heading `text` opens with, after its frontmatter and blank lines, nil when it opens with anything
    /// else. Reads only up to the first line of text, however long the note.
    static func openingHeading(of text: String) -> String? {
        var remainder = Substring(text)
        func nextLine() -> Substring? {
            guard !remainder.isEmpty else { return nil }
            let end = remainder.firstIndex(where: NoteLineBreaks.isLineBreak) ?? remainder.endIndex
            let line = remainder[..<end]
            remainder = end < remainder.endIndex ? remainder[remainder.index(after: end)...] : ""
            return line
        }
        var line = nextLine()
        if line?.trimmingCharacters(in: .whitespaces) == "---" {
            repeat { line = nextLine() } while line.map({ $0.trimmingCharacters(in: .whitespaces) != "---" }) ?? false
            line = nextLine()
        }
        while let blank = line, blank.trimmingCharacters(in: .whitespaces).isEmpty { line = nextLine() }
        guard let heading = line, heading.hasPrefix("# ") else { return nil }
        return heading.dropFirst(2).trimmingCharacters(in: .whitespaces)
    }
}

/// What the phone's editable inline title needs to rename its note.
struct InlineTitleRenaming {
    /// Why a typed name cannot be the note's (a character a file name cannot hold, a name taken in its folder), said
    /// under the title; nil when it can.
    let problem: @MainActor (String) -> String?
    /// Renames the note and returns its name afterwards: the new one, or the old one when the rename did not happen.
    let rename: @MainActor (String) async -> String
    /// Told of the field the cursor came into, whose name is kept when another vault opens.
    var typingBegan: @MainActor (any NameBeingTyped) -> Void = { _ in }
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
            // The field can be left only once another vault has opened, where the same path is another note.
            guard let self, session.store === self.store else { return session.path.stem }
            await self.rename(session.path, to: Self.name(typed: name, for: session.path))
            return session.path.stem
        }, typingBegan: { [weak self] title in self?.titleNaming = title })
    }

    /// Why `name` cannot be the name of the note at `path`, said in a few words under the title; nil when it can.
    func inlineTitleProblem(_ typedName: String, renaming path: VaultPath) -> String? {
        let name = Self.name(typed: typedName, for: path)
        if let problem = FileNameRules.problem(with: name, isNote: true) { return problem }
        let fileExtension = (path.name as NSString).pathExtension
        let fileName = fileExtension.isEmpty ? name : name + "." + fileExtension
        guard fileName != path.name, let destination = try? path.parent.appending(fileName) else { return nil } // Refused above if unusable.
        guard isTakenByAnotherItem(destination, movingFrom: path) else { return nil }
        return "A note named “\(name)” is already in this folder."
    }

    /// The note keeps its extension, so one typed after the name is dropped, as the file list drops it: the title "Plan.md"
    /// made "Plan.md.md".
    private static func name(typed: String, for path: VaultPath) -> String {
        RenamedFileName.withoutTypedExtension(typed, fileExtension: (path.name as NSString).pathExtension)
    }
}
