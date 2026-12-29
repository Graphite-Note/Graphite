/**
 * File: FileNameRules.swift
 * -------------------------
 * Layer: Core
 * Description: Which names a file or folder of the vault can have, and how a name is shortened to one the disk takes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import Foundation

/// Names Graphite accepts for new and renamed files, following Obsidian's rules.
public enum FileNameRules {
    /// Characters no file name may contain on the platforms a vault syncs to.
    static let forbiddenCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|")
    /// Characters that would break links to a note (`[[Name#Heading]]`, `[[Name|alias]]`).
    static let linkBreakingCharacters = CharacterSet(charactersIn: "#^[]|")
    /// Line breaks, tabs and the other C0 and C1 control characters. No link syntax can
    /// contain a line break, and none of them can be typed into a name field on purpose.
    /// Format characters such as the zero-width joiner in emoji stay allowed.
    static let controlCharacters = CharacterSet(charactersIn: "\u{0}"..."\u{1F}")
        .union(CharacterSet(charactersIn: "\u{7F}"..."\u{9F}"))
        .union(.newlines)
    /// The longest file name Apple file systems store, in UTF-8 bytes.
    static let maximumFileNameBytes = 255
    /// Room kept for what Graphite adds to a typed name: an extension of up to eight
    /// characters (".md", ".base", ".markdown") and a number that tells it from an
    /// existing file (" 100000" at most).
    static let reservedSuffixBytes = 16
    /// What the name of a copy of edits that could not be saved adds to the file's own.
    static let separateCopySuffix = " Graphite edits"

    /// The stem of a copy of a file's edits: the file's own, shortened when it would otherwise
    /// make a name no file system stores, as a name that is already the longest allowed would.
    public static func separateCopyStem(of stem: String) -> String {
        let maximumStemBytes = maximumFileNameBytes - reservedSuffixBytes - separateCopySuffix.utf8.count
        var shortenedStem = stem
        while shortenedStem.utf8.count > maximumStemBytes { shortenedStem.removeLast() }
        return shortenedStem + separateCopySuffix
    }

    /// The stem of a file that belongs to another and is named after it, as a notebook's recording is ("Lecture 3 - Recording
    /// 1"). Names that together are longer than a file name may be are shortened at their ends, whole characters at a time:
    /// the owned file's own name first, and the owner's only past half of the room.
    public static func ownedFileStem(ownerStem: String, separator: String, name: String) -> String {
        let roomInBytes = maximumFileNameBytes - reservedSuffixBytes - separator.utf8.count
        guard ownerStem.utf8.count + name.utf8.count > roomInBytes else { return ownerStem + separator + name }
        func shortened(_ text: String, toBytes byteCount: Int) -> String {
            guard text.utf8.count > byteCount else { return text }
            var shortenedText = text
            while shortenedText.utf8.count > byteCount { shortenedText.removeLast() }
            return shortenedText.trimmingCharacters(in: .whitespaces)
        }
        let shortenedName = shortened(name, toBytes: max(roomInBytes - ownerStem.utf8.count, roomInBytes / 2))
        return shortened(ownerStem, toBytes: roomInBytes - shortenedName.utf8.count) + separator + shortenedName
    }

    /// Whether `name` holds a character that ends the target of a wikilink, so that no wikilink could name the file.
    public static func breaksLinks(_ name: String) -> Bool { name.rangeOfCharacter(from: linkBreakingCharacters) != nil }

    /// Why `name` cannot be used, or nil when it can.
    public static func problem(with name: String, isNote: Bool) -> String? {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        if trimmedName.isEmpty { return "Enter a name." }
        if trimmedName.hasPrefix(".") { return "A name cannot start with a dot, or the file would be hidden." }
        if trimmedName.rangeOfCharacter(from: forbiddenCharacters) != nil { return "A name cannot contain any of these characters: / \\ : * ? \" < > |" }
        if trimmedName.rangeOfCharacter(from: controlCharacters) != nil { return "A name cannot contain line breaks or tabs." }
        if isNote, breaksLinks(trimmedName) { return "A note's name cannot contain # ^ [ ] or |, which would break links to it." }
        if trimmedName.utf8.count > maximumFileNameBytes - reservedSuffixBytes { return "The name is too long." }
        return nil
    }
}
