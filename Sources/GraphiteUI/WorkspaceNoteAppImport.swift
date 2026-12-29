/**
 * File: WorkspaceNoteAppImport.swift
 * ---------------------------------
 * Layer: UI
 * Description: Opens Import from Another App's sheet and hands the chosen export, or the workspace read through Notion's
 *              API with the integration's token, to an import session, and makes the sheet's offer of the
 *              Notion Importer plugin.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore
import NoteAppImport
import NotionImport

/// The sheet of Import from Another App, for one vault folder.
struct NoteAppImportChoice: Identifiable, Equatable {
    let id = UUID()
    /// The folder the export goes into, in a new folder named after the app.
    let directory: VaultPath
}

/// Importing another app's export: the New menu's Import from Another App, the sidebar's, and the Mac's File menu open its
/// sheet (`chooseNoteAppExport`), whose chosen export reaches `importNoteAppExport`.
extension WorkspaceModel {
    /// Shows Import from Another App's sheet for `directory` (the vault's folder for new files when nil), while its core
    /// plugin is on.
    func chooseNoteAppExport(into directory: VaultPath?) {
        guard preferences.isEnabled(.noteAppImport), store != nil else { return }
        noteAppImportChoice = NoteAppImportChoice(directory: newFileDirectory(directory))
    }

    /// Import from Another App's action for a menu, for the vault's folder for new files; nil while its core plugin is off.
    var noteAppImportOpener: (@MainActor () -> Void)? {
        guard preferences.isEnabled(.noteAppImport) else { return nil }
        return { [weak self] in self?.chooseNoteAppExport(into: nil) }
    }

    /// Imports the files of `sources`, chosen as `app`'s export, into `directory`, away from the main actor, while the vault stays usable; the
    /// progress shows over the window and a summary follows (`NoteAppImportPresentation`). One import runs at a
    /// time: while one runs, the person is told to wait.
    /// - Returns: Whether the import started.
    @discardableResult
    func importNoteAppExport(_ sources: [URL], from app: ImportableNoteApp, into directory: VaultPath) -> Bool {
        guard let store, !sources.isEmpty else { return false }
        guard noteAppImport == nil else {
            errorMessage = "An export is already being imported. Import this one when that import has finished."
            return false
        }
        // The one read of the wall clock for an import: its report is dated the day it began.
        let run = NoteAppImportRun(store: store, pause: NoteAppImportPause(), filesDidChange: { [weak self] paths in
            self?.refreshIndex(for: paths)
            await self?.listings.listAgain()
        }, importDate: WallClock.currentDate(), calendar: BaseDateFormatting.displayCalendar)
        noteAppImport = NoteAppImportSession(sources: sources, app: app, directory: directory, run: run)
        return true
    }

    /// The offer of the Notion Importer plugin for Import from Another App's sheet, installing into this vault's plugins;
    /// nil without a vault.
    func makeNotionImporterPluginOffer() -> NotionImporterPluginOffer? {
        guard let store else { return nil }
        let host = communityPlugins
        let identifier = NotionImporterPluginOffer.identifier
        return NotionImporterPluginOffer(installer: CommunityPluginInstaller(store: store), installedVersion: {
            await host.reloadInventory()
            return host.inventory.plugins.first { plugin in plugin.id == identifier }?.manifest.version
        }, pluginsDidChange: { installation in
            await host.reloadInventory()
            let compatibility = host.inventory.plugins.first { plugin in plugin.id == identifier }?.compatibility
            return CommunityPluginTurningOn.installationOutcome("Installed \(installation.manifest.name) \(installation.manifest.version).",
                compatibility: compatibility, isTurnedOn: host.enabledList.isEnabled(identifier), isRunning: host.loadStates[identifier] == .loaded)
        })
    }

    /// Imports the Notion workspace the integration's `token` reads, through Notion's API, into a new folder in
    /// `directory`, or over the earlier import in `earlierImport`. The token stays in memory, handed to the transport
    /// alone (`NotionURLSessionTransport`); tests give a transport of their own.
    /// - Returns: Whether the import started.
    @discardableResult
    func importFromNotionAPI(token: String, into directory: VaultPath, updating earlierImport: VaultPath?,
                             transport: (any NotionTransport)? = nil) -> Bool {
        guard let store, !token.isEmpty || transport != nil else { return false }
        guard noteAppImport == nil else {
            errorMessage = "An import is already running. Start this one when that import has finished."
            return false
        }
        let pause = NoteAppImportPause()
        let run = NoteAppImportRun(store: store, pause: pause, filesDidChange: { [weak self] paths in
            // An update replaces notes that may be open.
            self?.filesSavedOutsideEditors(paths)
            await self?.listings.listAgain()
        }, importDate: WallClock.currentDate(), calendar: BaseDateFormatting.displayCalendar)
        let client = NotionAPIClient(transport: transport ?? NotionURLSessionTransport(token: token), clock: ImportContinuousClock())
        noteAppImport = NoteAppImportSession(pause: pause) { progress in
            await run.runAPI(client: client, into: directory, updating: earlierImport, progress: progress)
        }
        return true
    }

    /// The imports Import from Another App's sheet starts, with the app's own transports.
    var noteAppImportStarts: NoteAppImportStarts {
        NoteAppImportStarts(
            export: { sources, app, directory in self.importNoteAppExport(sources, from: app, into: directory) },
            notionAPI: { token, directory, earlierImport in self.importFromNotionAPI(token: token, into: directory, updating: earlierImport) },
            airtable: { token, directory in self.importFromAirtable(token: token, into: directory) })
    }

    /// Imports the bases `token` reaches, through Airtable's API, into a new folder in `directory`. The token stays in
    /// memory, handed to the transport alone (`AirtableURLSessionTransport`); tests give a transport of their own.
    /// - Returns: Whether the import started.
    @discardableResult
    func importFromAirtable(token: String, into directory: VaultPath, transport: (any AirtableTransport)? = nil) -> Bool {
        guard let store, !token.isEmpty || transport != nil else { return false }
        guard noteAppImport == nil else {
            errorMessage = "An import is already running. Start this one when that import has finished."
            return false
        }
        let pause = NoteAppImportPause()
        let run = NoteAppImportRun(store: store, pause: pause, filesDidChange: { [weak self] paths in
            self?.refreshIndex(for: paths)
            await self?.listings.listAgain()
        }, importDate: WallClock.currentDate(), calendar: BaseDateFormatting.displayCalendar)
        let client = AirtableAPIClient(transport: transport ?? AirtableURLSessionTransport(token: token), clock: ImportContinuousClock())
        noteAppImport = NoteAppImportSession(pause: pause) { progress in
            await run.runAirtable(client: client, into: directory, progress: progress)
        }
        return true
    }

    /// The folders of `directory` holding an earlier import through Notion's API, which Import from Another App can update.
    func earlierNotionImports(in directory: VaultPath) -> [VaultPath] {
        guard let root = folderAccess?.root ?? store.map({ store in store.root }) else { return [] }
        return NoteAppImportRun.earlierImports(in: directory, root: root)
    }

    /// Lets the import go once its summary is closed, so nothing of it stays.
    func endNoteAppImport() {
        noteAppImport?.stopImportAndObservation()
        noteAppImport = nil
    }
}
