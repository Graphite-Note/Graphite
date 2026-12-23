/**
 * File: SwitcherQuery.swift
 * -------------------------
 * Layer: UI
 * Description: What the quick switcher's field says: the file to find, a heading or block to jump to, and the folder and name of a new note.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// The quick switcher's field read as Obsidian reads it: `Note#Heading` and `Note#^block` go to a
/// place in a note, and `Folder/New note` makes a note in a folder.
struct SwitcherQuery: Equatable {
    /// The words the files are found by: the field without the place in the note.
    let noteQuery: String
    /// The place in the note, `Heading` or `^block`; nil when the field names only a file.
    let fragment: String?
    /// The folder a new note goes in, or nil for the vault's usual place for new notes.
    let folder: VaultPath?
    /// The name a new note gets, without a `.md` typed after it, which it gets anyway.
    let newName: String
    /// The ways to read a field with “#” or “^” in it, the longest name first: `C#/Topic#Loops` may name the file `C#/Topic#Loops`,
    /// the place `Loops` in `C#/Topic`, or the place `/Topic#Loops` in `C`. One reading, the whole field, for any other text.
    let readings: [Reading]

    /// One way to read the field: the text that names the file, and the place in the file that the rest names.
    struct Reading: Equatable {
        let nameText: String
        let place: String?
    }

    init(_ text: String) {
        let trimmedText = text.trimmingCharacters(in: .whitespaces)
        var notePart = trimmedText
        var fragment: String?
        var readings = [Reading(nameText: trimmedText, place: nil)]
        for separator in trimmedText.indices.dropFirst().reversed() where trimmedText[separator] == "#" || trimmedText[separator] == "^" {
            notePart = String(trimmedText[..<separator]).trimmingCharacters(in: .whitespaces)
            let rest = String(trimmedText[separator...])
            // `#^id` is a block as `^id` is; `#Heading` is a heading.
            let place = rest.hasPrefix("#") ? String(rest.dropFirst()) : rest
            fragment = place.isEmpty ? nil : place
            readings.append(Reading(nameText: notePart, place: fragment))
        }
        self.readings = readings
        noteQuery = notePart
        self.fragment = fragment
        if let slash = notePart.lastIndex(of: "/") {
            let folderText = String(notePart[..<slash])
            folder = folderText.isEmpty ? nil : (try? VaultPath(folderText)) // Typed text; not a path: no folder, and the reason is given.
            newName = RenamedFileName.withoutTypedExtension(String(notePart[notePart.index(after: slash)...]), fileExtension: "md")
        } else {
            folder = nil
            newName = RenamedFileName.withoutTypedExtension(notePart, fileExtension: "md")
        }
    }

    /// Why no note is created from the field, or nil when one can be.
    var creationProblem: String? {
        if fragment != nil { return "A note is created from a name; “#” and “^” go to a place in a note that exists." }
        if newName.isEmpty { return nil }
        if noteQuery.contains("/"), folder == nil { return "The folder name is not valid." }
        return FileNameRules.problem(with: newName, isNote: true)
    }
}
