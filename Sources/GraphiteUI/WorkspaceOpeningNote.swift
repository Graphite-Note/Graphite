/**
 * File: WorkspaceOpeningNote.swift
 * --------------------------------
 * Layer: UI
 * Description: The note a phone opens a vault on when no file was left open: the opening note chosen in Settings, or the note
 *              opened last, or in a vault not read here yet its Home, Index or README note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import GraphiteCore

extension WorkspaceModel {
    /// The open vault's opening note as chosen in Settings, whether or not the file is still there.
    var openingNote: VaultPath? {
        get { currentVaultIdentifier.flatMap { vaultIdentifier in processServices.openingNoteStore.openingNote(forVault: vaultIdentifier) } }
        set {
            guard let currentVaultIdentifier else { return }
            processServices.openingNoteStore.setOpeningNote(newValue, forVault: currentVaultIdentifier)
        }
    }

    /// The note a phone opens the vault on when no file was left open: the opening note, or the note opened last that is still
    /// there, or the vault's own first page (`frontPage`). Nil for a vault with none, such as a new one, whose file list shows.
    ///
    /// Only a note: a picture or a PDF looked at and left for the list would come back at every launch (#220). With the library
    /// in the list's place, chosen in Settings as the way into the vault, only an opening note comes before it.
    var landingNote: VaultPath? {
        if let openingNote, fileExistsInVault(openingNote) { return openingNote }
        guard preferences.library.presentation == .list else { return nil }
        return recentFiles.paths.first { path in DocumentKind(path: path) == .markdown && fileExistsInVault(path) } ?? frontPage
    }

    /// The names a vault's first page goes by, the first one found taken. Written out in both cases, since an iPhone's files keep
    /// them apart, and looked up one by one: a vault's folder can hold thousands of files.
    static let frontPageNames = ["Home.md", "home.md", "Index.md", "index.md", "README.md", "Readme.md", "readme.md"]

    /// The note at the top of the vault made to be read first, for a vault no note was opened in yet.
    private var frontPage: VaultPath? {
        guard let root = folderAccess?.root else { return nil }
        for name in Self.frontPageNames {
            // The name as the disk has it: where the cases are not kept apart, "Home.md" also finds "home.md".
            let location = root.appendingPathComponent(name, isDirectory: false)
            guard let values = try? location.resourceValues(forKeys: [.nameKey, .isRegularFileKey]), // Not there: the next name.
                  values.isRegularFile == true else { continue }
            return try? VaultPath(values.name ?? name) // One of the names above, which are all paths.
        }
        return nil
    }

    /// Puts the landing note in front of the tabs just restored, where the device lands on one (`landsOnNote`).
    func landOnNoteIfNothingIsOpen() {
        guard landsOnNote, selection == nil else { return }
        layout = showingLandingNote(in: layout)
        noteLandedOn = selection
    }

    /// The tabs just restored, with the landing note in front when the tab in front has nothing to show. The list of files
    /// was the first screen of a launch after Home until 2026-12-24, which showed the vault's folders in place of the notes.
    /// A tab that a plugin's view returns to once the plugins run has something to show.
    func showingLandingNote(in restoredLayout: TabLayout) -> TabLayout {
        let emptyTab = restoredLayout.activeTab
        guard emptyTab.path == nil, emptyTab.coreView == nil, restoredLayout.pluginViewsToRestore[emptyTab.id] == nil, let landingNote else {
            return restoredLayout
        }
        var layout = restoredLayout
        // A file is open in one tab of a side at most.
        if let openTab = layout.focusedGroup.tabs.first(where: { tab in tab.path == landingNote }) {
            layout.focus(tabID: openTab.id)
            // The empty tab was only the place of the list; one with a history can still go back.
            if emptyTab.history.entries.isEmpty { layout.closeTab(emptyTab.id) }
        } else {
            layout.show(landingNote, inTab: emptyTab.id, recordsHistory: true)
        }
        return layout
    }

    /// Where a file goes that a link, a shortcut or another app asks for, in a vault whose new files go beside the current one: a
    /// note Graphite landed on by itself (`noteLandedOn`) is no current file, so it goes where it went with only the list open.
    var directoryForFilesAskedForFromOutside: VaultPath {
        let currentFile = selection == noteLandedOn ? nil : selection
        return (try? vaultSettings.newNoteLocation.directory(currentFile: currentFile)) ?? .root // An unnamable setting: the vault's root.
    }

    /// Makes `path` the opening note, or takes the choice back when it is the one, as the note's ••• menu does on a phone.
    func toggleOpeningNote(_ path: VaultPath) { openingNote = openingNote == path ? nil : path }

    /// Keeps the opening note the same note when it, or a folder above it, is moved or renamed.
    func followMoveInOpeningNote(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let openingNote, let movedPath = try? openingNote.replacingPrefix(oldPath, with: newPath) else { return } // No place for it: it keeps its path.
        self.openingNote = movedPath
    }
}
