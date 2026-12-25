/**
 * File: DailyNoteCapture.swift
 * ----------------------------
 * Layer: Core
 * Description: A line of text added to the end of a day's daily note without opening it: the line as written (a bullet
 *              with the time), the note's text after it, and the note made first from the daily note template when
 *              the day has none. Used by the Daily Notes tab's Capture field and by the Add to Today's Note shortcut.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */

import Foundation

/// Why a line could not be added to a daily note, in words the Capture field and a shortcut show.
public enum DailyNoteCaptureError: Error, LocalizedError, Equatable, Sendable {
    case nothingToAdd
    /// - Parameter problem: What the note is instead (`TextEncodingProblem`).
    case noteNotUTF8Text(noteName: String, problem: String)
    case templateMissing(templatePath: String)

    public var errorDescription: String? {
        switch self {
        case .nothingToAdd: "There is nothing to add: the text is empty."
        case .noteNotUTF8Text(let noteName, let problem): "“\(noteName)” \(problem), so nothing was added to it."
        case .templateMissing(let templatePath):
            "The daily note template “\(templatePath)” is not in this vault. Choose another in Settings › Daily Notes."
        }
    }
}

public enum DailyNoteCapture {
    /// Adds `text` to the daily note of `date` as one line, and returns the note's path.
    ///
    /// The note is read and written again as a whole, so the write goes through `VaultStore.save` as every other save of the
    /// vault does (staged file, replaced atomically, refused when the file changed since it was read): a note Obsidian or
    /// another window changed meanwhile is read again once, then the capture is refused rather than written over it.
    /// - Parameters:
    ///   - path: The note's path when it is not the one `dailyNotes` names, as a note kept under another language's name.
    ///   - completingTemplate: Finishes a new note's rendered template, as the window fills in `{{events}}`; nil empties that
    ///     variable, as a shortcut without a window has no Calendar access to ask for.
    @discardableResult
    public static func append(_ text: String, to store: VaultStore, date: Date, dailyNotes: DailyNoteSettings, templates: TemplateSettings,
                              language: MomentDateLanguage = .english, timeZone: TimeZone = .current, path knownPath: VaultPath? = nil,
                              completingTemplate: TemplateCompletion? = nil) async throws -> VaultPath {
        guard let line = line(for: text, at: date, timeFormat: templates.timeFormat, timeZone: timeZone, language: language) else {
            throw DailyNoteCaptureError.nothingToAdd
        }
        let path = if let knownPath { knownPath } else {
            try await store.pathInFolderAsStored(dailyNotes.notePath(for: date, timeZone: timeZone, language: language))
        }
        for attempt in 1...2 {
            do {
                if try await store.fileExists(path) {
                    let snapshot = try await store.read(path, maximumBytes: maximumNoteBytes)
                    guard let existing = String(data: snapshot.data, encoding: .utf8) else {
                        throw DailyNoteCaptureError.noteNotUTF8Text(noteName: path.name, problem: TextEncodingProblem.description(of: snapshot.data))
                    }
                    // Foundation's decoder drops a byte-order mark the file starts with; it stays.
                    let byteOrderMark = Data([0xEF, 0xBB, 0xBF])
                    let updatedData = Data(self.text(appending: line, to: existing).utf8)
                    _ = try await store.save(snapshot.data.starts(with: byteOrderMark) ? byteOrderMark + updatedData : updatedData, at: path,
                                             expecting: .revision(snapshot.revision))
                } else {
                    let content = try await newNoteContent(at: path, date: date, dailyNotes: dailyNotes, templates: templates, language: language,
                                                          store: store, completingTemplate: completingTemplate)
                    try await store.createDirectory(path.parent)
                    _ = try await store.save(Data(self.text(appending: line, to: content).utf8), at: path, expecting: .absent)
                }
                return path
            } catch GraphiteError.conflict where attempt == 1 {
                continue // Changed since it was read: read it once more.
            }
        }
        throw GraphiteError.conflict
    }

    /// Finishes a new note's rendered template, given the note's path.
    public typealias TemplateCompletion = @Sendable (_ renderedTemplate: String, _ path: VaultPath) async -> String

    /// The largest daily note a capture reads, as large as the editor opens.
    static let maximumNoteBytes = 8 * 1_048_576

    /// The line for `text`: a bullet, the time of `date` in `timeFormat`, then the text. A text of several lines keeps them,
    /// each after the first indented under the bullet. A task (`- [ ] Buy milk`) stays one, the time after its checkbox. Nil
    /// for a text with nothing in it.
    public static func line(for text: String, at date: Date, timeFormat: String, timeZone: TimeZone = .current,
                            language: MomentDateLanguage = .english) -> String? {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
            .map { line in line.trimmingCharacters(in: .whitespaces) }
        guard let first = lines.first, !first.isEmpty else { return nil }
        let time = MomentDateFormat.string(from: date, format: timeFormat, timeZone: timeZone, language: language)
        let (checkbox, words) = taskParts(of: first)
        let heading = time.isEmpty ? "- " + checkbox + words : "- " + checkbox + time + " " + words
        return ([heading] + lines.dropFirst().map { line in line.isEmpty ? "" : "  " + line }).joined(separator: "\n")
    }

    /// The checkbox with a space after it and the words of a line typed as an open or ticked task, with its bullet or
    /// without; no checkbox, and the line as it is, for any other.
    private static func taskParts(of line: String) -> (checkbox: String, words: String) {
        let withoutBullet = ["- ", "* ", "+ "].contains { bullet in line.hasPrefix(bullet) }
            ? line.dropFirst(2).drop { character in character == " " } : line[...]
        guard let checkbox = ["[ ] ", "[x] ", "[X] "].first(where: { checkbox in withoutBullet.hasPrefix(checkbox) }) else { return ("", line) }
        return (checkbox, withoutBullet.dropFirst(checkbox.count).trimmingCharacters(in: .whitespaces))
    }

    /// `existing` with `line` after it: on a line of its own whether or not the note ended with a line break, and the note
    /// ending with one, as a text file does. The line breaks added are the note's own.
    public static func text(appending line: String, to existing: String) -> String {
        guard !existing.isEmpty else { return line + "\n" }
        let addition = NoteLineBreaks.rewriting(line + "\n", asIn: existing)
        return (NoteLineBreaks.endsWithLineBreak(existing) ? existing : existing + NoteLineBreaks.lineBreak(in: existing)) + addition
    }

    /// What the daily note at `path` starts with when it is made: the template rendered for the note's own day, or nothing
    /// when no template is chosen. Throws when the chosen template is not in the vault.
    public static func newNoteContent(at path: VaultPath, date: Date, dailyNotes: DailyNoteSettings, templates: TemplateSettings,
                                      language: MomentDateLanguage, store: VaultStore,
                                      completingTemplate: TemplateCompletion? = nil) async throws -> String {
        guard let templatePath = dailyNotes.templatePath else { return "" }
        guard try await store.fileExists(templatePath) else {
            throw DailyNoteCaptureError.templateMissing(templatePath: templatePath.rawValue)
        }
        let snapshot = try await store.read(templatePath, maximumBytes: maximumNoteBytes)
        let templateText = String(data: snapshot.data, encoding: .utf8) ?? ""
        // The note's own date, not today's, so earlier and later notes are right. `{{date}}` is a plain date as in
        // Obsidian, whatever the note is named; the days around it are named as their notes are.
        let rendered = TemplateRenderer.render(templateText, title: path.stem, date: date, dateFormat: MomentDateFormat.defaultDateFormat,
                                               timeFormat: templates.timeFormat, language: language, otherDayFormat: dailyNotes.format)
        if let completingTemplate { return await completingTemplate(rendered, path) }
        return CalendarTemplateVariable.appears(in: rendered) ? CalendarTemplateVariable.filled(rendered, eventList: "") : rendered
    }
}
