/**
 * File: ImportableNoteApp.swift
 * -----------------------------
 * Layer: UI
 * Description: The apps Import from Another App lists: each one's name, how to export from it, and the folder its
 *              notes go into.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

/// What Import from Another App reads. The choice names the export to make and the folder it goes into; which app the
/// chosen files really come from is told from the files themselves (`NoteAppImportRun`).
enum ImportableNoteApp: String, CaseIterable, Identifiable, Sendable {
    case notion, notionAPI, airtable, appleNotes, oneNote, evernote, bear, googleKeep, roam, logseq, appleJournal, tomboy, files

    var id: Self { self }

    /// The app's name, and its folder's.
    var name: String {
        switch self {
        case .notion, .notionAPI: "Notion"
        case .airtable: "Airtable"
        case .appleNotes: "Apple Notes"
        case .oneNote: "OneNote"
        case .evernote: "Evernote"
        case .bear: "Bear"
        case .googleKeep: "Google Keep"
        case .roam: "Roam Research"
        case .logseq: "Logseq"
        case .appleJournal: "Apple Journal"
        case .tomboy: "Tomboy"
        case .files: "Imported Files"
        }
    }

    /// The choice in the sheet's From menu.
    var choiceTitle: String {
        switch self {
        case .notion: "Notion (Export File)"
        case .notionAPI: "Notion (API)"
        case .airtable: "Airtable (API)"
        case .files: "Markdown, HTML or CSV Files"
        case .appleNotes, .oneNote, .evernote, .bear, .googleKeep, .roam, .logseq, .appleJournal, .tomboy: name
        }
    }

    /// Where the steps are followed, as their heading says it.
    var stepsHeading: String { self == .files ? "Files" : "In \(name)" }

    /// How to get the export, or which files to choose.
    var exportSteps: String {
        switch self {
        case .notion: NoteAppImportWording.notionExportSteps
        case .notionAPI: NoteAppImportWording.apiSteps
        case .airtable: NoteAppImportWording.airtableSteps
        case .appleNotes: NoteAppImportWording.appleNotesSteps
        case .oneNote: NoteAppImportWording.oneNoteSteps
        case .evernote:
            "In Evernote on a computer, open a notebook's menu and choose Export, with the format ENEX. Each notebook gives one .enex file: choose them all."
        case .bear: "In Bear on the Mac, choose File › Backup Notes, and choose the .bear2bk file it gives. Notes exported as TextBundle work too."
        case .googleKeep: "At takeout.google.com, select Keep alone and make the export. Choose the .zip file Google gives."
        case .roam: "In Roam's ••• menu, choose Export All, with the format JSON, and choose the file it gives."
        case .logseq: "Choose the graph's own folder, which holds the folders journals and pages."
        case .appleJournal: "In the Settings app, open Apps › Journal and choose Export All Entries. Choose the folder or .zip file it gives."
        case .tomboy: "Choose the folder that holds Tomboy's or Gnote's .note files."
        case .files: "Choose a folder, a .zip file or single files. A CSV file becomes a base with a note for each row."
        }
    }
}
