/**
 * File: CorePluginPhoneText.swift
 * -------------------------------
 * Layer: UI
 * Description: The core plugins as a phone's Settings shows them: grouped by what they do (writing, organizing, links
 *              and views, media, importing and copying) with plain summaries that name no Pencil, pointer, external
 *              display, sidebar or Markdown syntax.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import Foundation

/// What a core plugin does, the sections of a phone's Core Plugins page. Twenty-eight switches in one list, in no
/// order, were hard to read on a phone (the iPhone review of 2026-12-01).
enum CorePluginGroup: CaseIterable, Identifiable {
    case writing, organizing, linksAndViews, media, importingAndCopying

    var id: Self { self }

    var title: String {
        switch self {
        case .writing: "Writing"
        case .organizing: "Organizing"
        case .linksAndViews: "Links and Views"
        case .media: "Drawings, Sound and Reading Aloud"
        case .importingAndCopying: "Importing and Copying"
        }
    }

    /// The group's plugins, in the order the page lists them.
    var plugins: [CorePlugin] {
        switch self {
        case .writing: [.properties, .templates, .slashCommands, .mathSnippets, .colors, .footnotes, .wordCount, .pageLook]
        case .organizing: [.tags, .bookmarks, .dailyNotes, .calendar, .calendarCopy, .bases, .fileRecovery]
        case .linksAndViews: [.backlinks, .outgoingLinks, .outline, .pagePreview, .askGraphite, .graph, .map, .canvas, .slides]
        case .media: [.drawings, .audioRecorder, .recordingTranscripts]
        case .importingAndCopying: [.notebookImport, .noteAppImport, .postgreSQLMirror]
        }
    }

    /// The group a plugin is listed in.
    static func group(of plugin: CorePlugin) -> CorePluginGroup {
        allCases.first { group in group.plugins.contains(plugin) } ?? .writing
    }
}

extension CorePlugin {
    /// The name a phone shows: a phone draws with a finger, so the drawings are not "Pencil" drawings there.
    var phoneTitle: String {
        switch self {
        case .drawings: "Drawings"
        case .pageLook: "Emoji, Covers and Columns"
        case .backlinks, .outgoingLinks, .outline, .properties, .tags, .wordCount, .colors, .audioRecorder, .bases, .slashCommands,
             .templates, .dailyNotes, .calendar, .calendarCopy, .footnotes, .fileRecovery, .bookmarks, .graph, .map, .canvas, .notebookImport,
             .postgreSQLMirror, .pagePreview, .slides, .noteAppImport, .mathSnippets, .recordingTranscripts, .askGraphite: title
        }
    }

    /// The plugin's name on `device`.
    func title(on device: SettingsDevice) -> String { device == .phone ? phoneTitle : title }

    /// What the plugin does, in a phone's words.
    var phoneSummary: String {
        switch self {
        case .backlinks: "Lists the notes that link to this note, under Links."
        case .outgoingLinks: "Lists the links in this note, under Links."
        case .outline: "Lists the note's headings, to jump to one."
        case .properties: "Shows a note's details, such as dates, tags and status, as fields to fill in."
        case .tags: "Lists the note's tags, and every tag in the vault with how often it is used."
        case .wordCount: "Counts the words and characters of the note."
        case .colors: "Colors words of a note, in colors Obsidian shows too."
        case .drawings: "Draw with your finger and keep the drawing in a note."
        case .audioRecorder: "Records sound and video into ordinary files in the vault."
        case .bases: "Shows notes as tables, cards, lists and maps, sorted and filtered by their details."
        case .templates: "Starts a note from a template, with its title, date and time filled in."
        case .slashCommands: "Typing / at the start of a line lists what can be inserted."
        case .dailyNotes: "Opens a note for today, and the notes of other days."
        case .calendar: "A month of daily notes, with the day's events from Calendar and tasks for Reminders."
        case .calendarCopy: "Puts dated notes into a calendar of their own in the Calendar app, for widgets and the Lock Screen."
        case .footnotes: "Lists the note's footnotes, under Links."
        case .fileRecovery: "Keeps earlier versions of notes on this phone, to get one back."
        case .bookmarks: "Keeps notes, headings, folders and searches at hand."
        case .graph: "Draws your notes and the links between them."
        case .map: "Puts notes that have a place on a map."
        case .canvas: "Opens canvases: boards of cards joined by arrows."
        case .postgreSQLMirror: "Copies notes into a PostgreSQL database for other apps to read. Your notes are not changed."
        case .notebookImport: "Turns Goodnotes and Notability notebooks into PDFs when they are imported."
        case .noteAppImport: "Imports notes from Notion, Evernote, Bear, Google Keep and other apps, with their files."
        case .pagePreview: "Shows a note when you touch and hold a link to it."
        case .slides: "Presents a note as full-screen slides."
        case .pageLook: "Shows a note's emoji, its cover picture, and callouts side by side as columns."
        case .mathSnippets: "Turns short triggers into math as you type, as LaTeX Suite does in Obsidian."
        case .recordingTranscripts: "Writes what was said in a recording into a note, on this phone. Each time plays it from there."
        case .askGraphite: "Answers a question from your notes, on this phone. Say “Ask Graphite” to Siri, or use the command."
        }
    }
}
