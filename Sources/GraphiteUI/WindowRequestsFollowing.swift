/**
 * File: WindowRequestsFollowing.swift
 * -----------------------------------
 * Layer: UI
 * Description: Parts of a window's root view that read what changes on its own while a vault opens or is worked in, so
 *              that such a change updates them and not the whole window.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

import SwiftUI
import GraphiteCore

/// What was asked to be shown in a window; a value that changes asks for it.
struct WindowRequests {
    let searchFocus: Int
    /// Results asked for from outside the sidebar, and the Files panel's filter (⌥⌘J).
    let searchResultsAndFileFilter: [Int]
    let pluginSidebarView: CommunityPluginSidebarRequest?
    /// "Reveal current file", from the palette, a tab's menu or the file list's menu.
    let fileReveal: FileRevealRequest?
    /// A file a link opened that was already the selection, as with the list in front (iPhone review, 2026-12-02).
    let linkedFile: Int
    let coreView: WorkspaceTab.CoreView?
    let savedLayoutChangeCount: Int
}

extension WorkspaceModel {
    var windowRequests: WindowRequests {
        WindowRequests(searchFocus: searchFocusRequest, searchResultsAndFileFilter: [searchResultsRevealRequest, fileTreeContents.filter.focusRequest],
                       pluginSidebarView: communityPlugins.sidebarViewRequest, fileReveal: fileRevealRequest, linkedFile: linkedFileShowRequest,
                       coreView: activeCoreView, savedLayoutChangeCount: savedLayoutChangeCount)
    }

    /// What Export to PDF and Print work on in the window.
    var notePDFExportSource: WindowNotePDFExport.Source {
        WindowNotePDFExport.Source(note: markdownSession, openNote: { [weak self] path in self?.openMarkdownSession(at: path) },
                                   vault: ReadingVault(folderAccess?.root, index, store: store), preferences: preferences,
                                   vaultSettings: vaultSettings, appearance: notePDFAppearance)
    }
}

/// Brings what a request names in front of the window: the sidebar for a search, a plugin's view or a file to reveal, and
/// the document column on a phone. The root view would be made again, with both columns and every bar, for each request it
/// read itself.
struct WindowRequestsFollowing: ViewModifier {
    let requests: () -> WindowRequests
    /// Whether the window is the one its plugins act on.
    let takesPluginRequests: () -> Bool
    /// Chooses the view a plugin asked to show in the sidebar (`revealLeaf`), whether or not the sidebar is made yet.
    let showPluginView: (String) -> Void
    let showSidebar: () -> Void
    let showDocumentColumn: () -> Void
    /// Shows the file a link opened, with nothing over it.
    let showLinkedFile: () -> Void
    /// The window's tabs changed and are saved.
    let layoutWasSaved: () -> Void

    func body(content: Content) -> some View {
        let requests = requests()
        content
            // A search asked for from anywhere (⇧⌘F, a tag, a link) shows where it happens.
            .onChange(of: requests.searchFocus) { showSidebar() }
            .onChange(of: requests.searchResultsAndFileFilter) { showSidebar() }
            .onChange(of: requests.pluginSidebarView) { _, request in
                guard let request, takesPluginRequests() else { return }
                showPluginView(request.viewIdentifier)
                showSidebar()
            }
            .onChange(of: requests.fileReveal) { _, request in if request?.showsHiddenSidebar == true { showSidebar() } }
            .onChange(of: requests.linkedFile) { showLinkedFile() }
            // The graph, opened from the file list's button or the palette.
            .onChange(of: requests.coreView) { _, coreView in if coreView != nil { showDocumentColumn() } }
            .onChange(of: requests.savedLayoutChangeCount) { layoutWasSaved() }
    }
}

/// Export to PDF and Print for the note in front or a note in the file list, over the vault as it is open now.
struct WindowNotePDFExport: ViewModifier {
    struct Source {
        let note: MarkdownSession?
        let openNote: @MainActor (VaultPath) -> MarkdownSession?
        let vault: ReadingVault?
        let preferences: GraphitePreferences
        let vaultSettings: ObsidianSettings
        let appearance: NotePDFAppearance
    }

    let source: () -> Source
    let cover: WindowCover

    func body(content: Content) -> some View {
        let source = source()
        content.notePDFExport(note: source.note, openNote: source.openNote, vault: source.vault, preferences: source.preferences,
                              vaultSettings: source.vaultSettings, appearance: source.appearance, cover: cover)
    }
}
