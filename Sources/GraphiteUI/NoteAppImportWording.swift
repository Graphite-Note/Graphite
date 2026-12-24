/**
 * File: NoteAppImportWording.swift
 * -------------------------------
 * Layer: UI
 * Description: The words of Import from Another App: how to export from Notion or reach its API, the progress, the
 *              summary of an import, and the offer of the Notion Importer plugin.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// The words Import from Another App shows, kept apart from its views so that tests read them.
enum NoteAppImportWording {
    static let notionExportSteps = """
        In Notion's Settings, choose Export all workspace content (or Export in a page's ••• menu), with the format HTML \
        and Include subpages on. Notion gives a .zip file, or several Part zips for a large workspace: choose them all.
        """

    static func whatIsImported(from app: ImportableNoteApp) -> String {
        let contents = switch app {
        case .notion, .notionAPI: "Pages become notes, databases become bases with their rows as notes, and attachments are copied beside them."
        case .airtable: "Each table becomes a base with a note for each record, and attachments are downloaded beside them."
        case .appleNotes, .oneNote, .evernote, .bear, .googleKeep, .roam, .logseq, .appleJournal, .tomboy, .files:
            "Notes are written as Markdown with their files, tags, dates and links."
        }
        return contents + " Nothing already in the vault is changed, and a report note lists what was simplified or left out."
    }

    static let apiSteps = """
        In Notion, open Settings › Connections › Develop or manage integrations, make an internal integration for your \
        workspace and copy its token. Then share each page to import with it: in the page's ••• menu, Connections, and \
        choose the integration. Subpages and databases inside a shared page come with it.
        """

    static let airtableSteps = """
        At airtable.com/create/tokens, create a token with the scopes data.records:read and schema.bases:read, and add \
        the bases to import under Access. Every base the token reaches is imported.
        """

    static let appleNotesSteps = """
        Quit Notes on the Mac first. In the Open dialog, press Shift-Command-G, enter ~/Library/Group Containers, and \
        choose the folder group.com.apple.notes. It is only read. On an iPad or iPhone, choose a copy of that folder. \
        Locked notes are left out and named in the report.
        """

    static let oneNoteSteps = """
        In OneNote on Windows, choose File › Export › Section › OneNote 2010-2016 Section for each section, then choose \
        those files, which end in .one, or a folder that holds them. With a personal account, OneNote for the web may \
        offer Export notebook when you right-click a notebook: its .zip file works too. Remove a section's password \
        before the export: a protected section is left out and named in the report.
        """

    static func tokenFooter(of app: ImportableNoteApp) -> String {
        "The token is kept in this device's keychain, never in the vault, and sent to \(app.name)'s API alone."
    }

    static let apiWhatIsImported = """
        Pages become notes, databases become bases with their views, formulas and rows, and files Notion holds are \
        downloaded beside them. A report note lists what was simplified or left out.
        """

    static let updateWhatIsImported = """
        Each page and database goes where the earlier import put it. A note is replaced only when nobody changed it \
        since: a note changed in the vault is kept, and the report lists it. New pages are added.
        """

    static let tokenNotKept =
        "The keychain did not keep the token. Press the import button again to go on without that: the next import asks for the token again."
    static let tokenNotForgotten = "The keychain did not forget the token. Try again, or remove it in Keychain Access."

    /// The button that starts an import through the API; the second press after `tokenNotKept` goes on all the same.
    static func startTitle(from app: ImportableNoteApp, updatesEarlierImport: Bool = false, startsWithoutKeepingToken: Bool) -> String {
        let title = updatesEarlierImport ? "Update the Import" : "Import from \(app.name)"
        return startsWithoutKeepingToken ? title + " Anyway" : title
    }

    /// An earlier import offered for updating, as the sheet's folder menu says it.
    static func updateDescription(of folder: VaultPath) -> String {
        "Update the import in “\(folder.rawValue)”"
    }

    /// Where the export goes, as the sheet says it: a new folder named after the app, in the folder chosen.
    static func destinationDescription(of directory: VaultPath, app: ImportableNoteApp) -> String {
        let folder = "A new folder “\(app.name)”"
        return directory.rawValue.isEmpty ? folder : "\(folder) in “\(directory.rawValue)”"
    }

    static func progressTitle(of app: ImportableNoteApp?, isPaused: Bool, isCancelling: Bool) -> String {
        if isCancelling { return "Stopping the Import…" }
        if isPaused { return "Import Paused" }
        guard let app, app != .files else { return "Importing" }
        return "Importing from \(app.name)"
    }

    static func progressDetail(_ progress: NoteAppImportProgress) -> String {
        guard progress.pageCount > 0 else { return "Reading the export…" }
        let unit = progress.app == .notion || progress.app == .notionAPI ? "pages" : progress.app == .airtable ? "records" : "notes"
        return "\(progress.finishedPageCount.formatted()) of \(progress.pageCount.formatted()) \(unit)"
    }

    static func title(of summary: NoteAppImportSummary) -> String {
        if summary.failureMessage != nil { return "Import Failed" }
        return summary.wasCancelled || summary.stoppedBecause != nil ? "Import Stopped" : "Import Finished"
    }

    static func headline(of summary: NoteAppImportSummary) -> String {
        if let failureMessage = summary.failureMessage { return failureMessage }
        let written = [counted(summary.noteCount, "note", "notes"), counted(summary.baseCount, "base", "bases"),
                       counted(summary.attachmentCount, "attachment", "attachments")].compactMap { phrase in phrase }
        let folder = summary.folder.map { folder in " into “\(folder.rawValue)”" } ?? ""
        guard !written.isEmpty else { return "Nothing was imported\(folder)." }
        return "Imported \(ListFormatter.localizedString(byJoining: written))\(folder)."
    }

    static func details(of summary: NoteAppImportSummary) -> [String] {
        // Without a report, what was written before the end is said here.
        guard summary.failureMessage == nil, summary.reportPath != nil else {
            let writtenFiles = counted(summary.writtenFileCount, "file", "files").map { files in "What was written before stays in the vault: \(files)." }
            guard summary.failureMessage == nil else { return writtenFiles.map { sentence in [sentence] } ?? [] }
            return summary.wasCancelled ? ["The import was stopped. " + (writtenFiles ?? "Nothing in the vault was changed.")] : []
        }
        var details: [String] = []
        if summary.wasCancelled { details.append("The import was stopped: what it wrote before stays, and the report says what was not imported.") }
        if let stoppedBecause = summary.stoppedBecause {
            details.append("The import ended early: \(stoppedBecause) What it wrote before stays.")
        }
        if summary.updatedEarlierImport {
            details.append("Notes that changed in the vault since the earlier import were kept, as the report lists.")
        }
        if summary.findingCount > 0 {
            details.append(summary.findingCount == 1 ? "The report lists 1 thing that was simplified or left out."
                : "The report lists \(summary.findingCount.formatted()) things that were simplified or left out.")
        }
        return details
    }

    private static func counted(_ count: Int, _ singular: String, _ plural: String) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 \(singular)" : "\(count.formatted()) \(plural)"
    }

    // MARK: The plugin

    static let pluginOffer = """
        The same Notion importer is also Graphite's community plugin Notion Importer, which imports from the plugin panel. \
        Import from Another App stays in Graphite either way, and works where the plugin cannot, as in Lockdown Mode, which \
        turns off the WebAssembly the plugin runs on.
        """

    /// "Download Notion Importer 0.2.1?"
    static func pluginQuestionTitle(_ question: NotionImporterPluginOffer.Question) -> String {
        let release = question.release
        return "\(question.installedVersion == nil ? "Download" : "Update") \(release.currentManifest.name) \(release.version)?"
    }

    /// The size, the source and where it goes, said before anything is downloaded.
    static func pluginQuestion(_ question: NotionImporterPluginOffer.Question) -> String {
        let source = "github.com/\(question.release.repository)"
        let size = question.byteCount.map { byteCount in byteCount.formatted(.byteCount(style: .file)) }
        let download = size.map { size in "\(size) from \(source)" } ?? "From \(source), whose size GitHub did not give"
        guard let installedVersion = question.installedVersion else {
            return "\(download), written into this vault's community plugins. Nothing of it runs until it is turned on in Community Plugins."
        }
        return "\(download), replacing version \(installedVersion) in this vault's community plugins. Its settings are kept."
    }

    static func pluginIsInstalled(name: String, version: String) -> String {
        "\(name) \(version), the newest release, is already in this vault's community plugins."
    }

    static func pluginReleaseUnreadable(because error: any Error) -> String {
        "The plugin's release could not be read, so nothing was downloaded. \(pluginFailureReason(error))"
    }

    static func pluginNotInstalled(because error: any Error) -> String {
        "The plugin was not installed. \(pluginFailureReason(error))"
    }

    /// Why GitHub's answer or the install failed, from the failure's kind: the installer's own reasons name the file and
    /// the release, and the network's say only that GitHub could not be reached.
    static func pluginFailureReason(_ error: any Error) -> String {
        switch error {
        case GraphiteError.unavailable(let reason), GraphiteError.invalidFile(let reason), GraphiteError.oversized(let reason): reason
        case GraphiteError.conflict: "A file of the plugin changed in the vault while it was written. Try again."
        case is URLError: "GitHub could not be reached. Check the connection and try again."
        default: "Try again later, or install it from Settings › Community Plugins › Browse."
        }
    }
}
