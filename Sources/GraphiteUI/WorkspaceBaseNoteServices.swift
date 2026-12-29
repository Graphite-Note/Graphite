/**
 * File: WorkspaceBaseNoteServices.swift
 * -------------------------------------
 * Layer: UI
 * Description: Makes and opens the open vault's bases, and gives those that link notes and make new ones their services:
 *              link format, search, templates, property types and opening a new note.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

extension WorkspaceModel {
    /// A new `.base` file with Obsidian's default: one table view of the whole vault.
    func createBase(named name: String, in directory: VaultPath? = nil, opens: Bool = true) async {
        guard let store else { return }
        do {
            if let problem = FileNameRules.problem(with: name, isNote: false) { throw GraphiteError.unavailable(problem) }
            let directory = newFileDirectory(directory)
            try await store.createDirectory(directory)
            let path = try await store.uniquePath(directory: directory, stem: name, extension: "base")
            _ = try await store.save(Data("views:\n  - type: table\n    name: Table\n".utf8), at: path, expecting: .absent)
            guard store === self.store else { return } // Another vault opened meanwhile: the new file is in the one left.
            refreshIndex(for: [path])
            if opens { await open(path) }
            await showInListings(path)
        } catch { errorMessage.report(error) }
    }

    /// What bases inside `note` need to run; nil when Bases are turned off or no vault is open.
    /// - Parameter tabID: The tab that shows the note, whose side its rows open their notes on; nil for the side in front.
    func baseEmbedContext(for note: VaultPath, inTab tabID: UUID? = nil) -> BaseEmbedContext? {
        guard preferences.isEnabled(.bases), let store, let index else { return nil }
        return BaseEmbedContext(store: store, index: index, embeddingNote: note, contentVersion: indexVersion, contentChange: lastIndexChange,
            isIndexComplete: indexScan.isIndexUsable,
                                open: { [weak self] path in
                                    if let self { open(path, fromTab: tabID ?? layout.activeTab.id) }
                                },
                                filesChanged: tellOpenNotesOfBaseChanges(),
                                openBase: { [weak self] basePath, viewName in
                                    if let tabID { self?.activateTab(tabID) }
                                    Task { await self?.openBase(basePath, viewName: viewName) }
                                },
                                modelCache: embeddedBaseModelCache, noteServices: baseNoteServices)
    }

    /// What a base calls with the notes it saved. It holds this window weakly, as the base's model keeps it. A change that ends
    /// after its window was closed is still told to the notes other windows show: they would ask which version to keep at
    /// the next word typed.
    func tellOpenNotesOfBaseChanges() -> ([VaultPath]) -> Void {
        { [weak self, openNotes = processServices.openNotes, vaultRoot = store?.root] paths in
            if let self {
                filesSavedOutsideEditors(paths)
            } else if let vaultRoot {
                Task {
                    for path in paths {
                        guard let location = try? path.url(in: vaultRoot) else { continue } // Outside the vault: not open.
                        for note in openNotes.sessions(ofFile: OpenNoteFiles.key(for: location)) { await note.takeInWriteMadeByGraphite() }
                    }
                }
            }
        }
    }

    /// Opens a `.base` file at the named view, as `[[Books.base#Gallery]]` and an embedded
    /// base's Open Base ask. A nil or unknown name shows the base's first view.
    @discardableResult
    func openBase(_ path: VaultPath, viewName: String?, placement: TabPlacement = .currentTab, takesFocus: Bool = true) async -> UUID? {
        guard let tabID = await open(path, placement: placement, takesFocus: takesFocus) else { return nil }
        let requestedViewName = viewName.flatMap { name in name.isEmpty ? nil : name }
        document(for: tabID).baseViewRequest = requestedViewName.map { name in BaseViewRequest(path: storedPath(for: path), viewName: name) }
        return tabID
    }

    /// What bases need to link and make notes in the open vault; nil when Bases are off or no vault is open.
    var baseNoteServices: BaseNoteServices? {
        guard preferences.isEnabled(.bases), index != nil, store != nil else { return nil }
        let suggestions = propertySuggestions
        return BaseNoteServices(
            linkTarget: { [weak self] path, note in
                guard let self else { return path.stem }
                return await self.linkTarget(for: path, from: note, isForWikilink: true)
            },
            searchNotes: { [weak self] query, limit in
                guard let index = self?.index else { return [] }
                let matches = (try? await index.quickSwitcherMatches(for: query, limit: limit, onlyFileExtensions: ["md"])) ?? [] // No answer, no notes.
                return matches.map(\.path)
            },
            fillTemplate: { [weak self] templateText, title in
                guard let self else { return templateText }
                let settings = self.templateSettings
                return TemplateRenderer.render(templateText, title: title, date: .now, dateFormat: settings.dateFormat, timeFormat: settings.timeFormat,
                                               language: self.preferences.dateNames.language)
            },
            newNoteLocation: vaultSettings.newNoteLocation,
            vaultPropertyTypes: {
                let summaries = await suggestions.vaultNames()
                return Dictionary(summaries.map { summary in (summary.key, summary.type) }, uniquingKeysWith: { first, _ in first })
            },
            showNewNote: { [weak self] path in
                guard let self else { return }
                self.refreshIndex(for: [path])
                Task {
                    await self.open(path, placement: .newTab)
                    await self.showInListings(path)
                }
            },
            makeBaseFile: { [weak self] yaml, note in
                guard let self else { return "The vault is closed." }
                return await self.makeBaseFile(fromBlockWithYAML: yaml, in: note)
            },
            saveOpenNote: { [weak self] note in await self?.saveOpenNote(note) },
            propertyTypesVersion: propertyTypesVersion)
    }

    /// Writes what is typed and not saved yet in the note, in whichever window it is open.
    private func saveOpenNote(_ note: VaultPath) async {
        guard let root = folderAccess?.root, let location = try? note.url(in: root) else { return } // Outside the vault: not open.
        let openSession = processServices.openNotes.sessions(ofFile: OpenNoteFiles.key(for: location)).first
        try? await openSession?.save() // Refused: the note itself says why, and its text stays in it.
    }
}
