/**
 * File: WorkspaceWindowOpening.swift
 * ----------------------------------
 * Layer: UI
 * Description: Opening the vault a window shows, one request after another.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// Opening the vault a window shows. A window can be asked twice at once, as a new window of
/// the iPad is: to restore the vault used last, and to open the vault of the file dragged out
/// to it. The requests run one after another (`inOrderOfWindowOpening`); two vault openings
/// interleaved on one workspace, and the one that ended last decided which tabs it showed.
extension WorkspaceModel {
    /// Opens the vault used most recently, at launch.
    func restoreVault() async {
        await inOrderOfWindowOpening { [self] in await restoreVaultNow() }
    }

    private func restoreVaultNow() async {
        if await finishOpeningVaultShownAtFirst() { return }
        guard folderAccess == nil, let vault = vaultLibrary.list.mostRecentlyOpened else { return }
        await reopen(vault, tabs: .vaultsLast)
    }

    /// Opens a vault the window was opened on (`GraphiteWindowContent`): with the vault's
    /// remembered tabs, or with one empty tab, or `file` at `fragment`, for a window opened from another.
    func openVaultOfWindow(_ vaultIdentifier: UUID, tabs: WindowTabsToRestore, showing file: VaultPath?, atFragment fragment: String? = nil) async {
        await inOrderOfWindowOpening { [self] in await openVaultOfWindowNow(vaultIdentifier, tabs: tabs, showing: file, atFragment: fragment) }
    }

    private func openVaultOfWindowNow(_ vaultIdentifier: UUID, tabs: WindowTabsToRestore, showing file: VaultPath?, atFragment fragment: String?) async {
        // A window opened for one file, or on an empty tab, opens its vault for that even when it shows it already.
        if await finishOpeningVaultShownAtFirst(), currentVaultIdentifier == vaultIdentifier, file == nil, tabs != .none { return }
        guard let vault = vaultLibrary.vault(withIdentifier: vaultIdentifier) else { return await restoreVaultNow() }
        await reopen(vault, tabs: tabsAtFirst(tabs, showing: file, atFragment: fragment, inVault: vaultIdentifier))
        // A file that shows already comes to the front there, as one chosen again.
        if let file, currentVaultIdentifier == vaultIdentifier { await open(file, atFragment: fragment) }
    }

    /// The tabs a window opened for `file` lays out: one with the file, so that it is read beside the rest of the vault. The file is
    /// opened after that, and not shown first, at a place in it, which it would jump to, and where a plugin may show it in its own view.
    private func tabsAtFirst(_ tabs: WindowTabsToRestore, showing file: VaultPath?, atFragment fragment: String?,
                             inVault vaultIdentifier: UUID) -> WindowTabsToRestore {
        guard tabs == .none, let file, fragment?.isEmpty != false,
              !processServices.communityPluginHosts.mayShowInPluginView(file, inVault: vaultIdentifier) else { return tabs }
        return .file(file)
    }

    /// Opens a file at what follows the `#` of a bookmark to it, or of a link opened in a new window: a heading or
    /// `^block` of a note, a page of a PDF or a place on it, a time in a recording, or a view of a base. A new window is
    /// told the place, which it goes to itself.
    @discardableResult
    func open(_ path: VaultPath, atFragment fragment: String?, placement: TabPlacement = .currentTab) async -> UUID? {
        if placement == .newWindow {
            newWindowRequest = .showing(storedPath(for: path), inVault: currentVaultIdentifier, atFragment: fragment)
            return nil
        }
        switch DocumentKind(path: path) {
        case .pdf:
            return await openPDF(path, atLinkFragment: fragment, placement: placement, takesFocus: true)
        case .base:
            return await openBase(path, viewName: fragment, placement: placement)
        case .media:
            guard let time = fragment.flatMap(MediaTimeFragment.init(fragment:)) else { return await open(path, placement: placement, takesFocus: true) }
            return await openRecording(path, at: time, placement: placement, takesFocus: true).tabID
        case .markdown, .image, .canvas, .other:
            guard let tabID = await open(path, placement: placement, takesFocus: true) else { return nil }
            guard let fragment, !fragment.isEmpty else { return tabID }
            if fragment.hasPrefix("^") { showBlock(String(fragment.dropFirst()), inTab: tabID) }
            else { document(for: tabID).headingScrollRequest = HeadingScrollRequest(anchor: NotePreviewDocument.anchor(forHeading: fragment)) }
            return tabID
        }
    }

    /// Runs `opening` once the window's earlier requests to open its vault have ended.
    private func inOrderOfWindowOpening(_ opening: @escaping @MainActor () async -> Void) async {
        let earlierOpening = windowVaultOpening
        let thisOpening = Task { @MainActor in
            await earlierOpening?.value
            await opening()
        }
        windowVaultOpening = thisOpening
        await thisOpening.value
        windowHasSettled()
    }

    /// The window has a vault, its tabs and its index, or none to open: the recording shortcuts can act in it.
    func windowHasSettled() {
        openWindow.recordingCommands = recordingWindowCommands
        processServices.openWindows.windowHasSettled(openWindow)
    }

    /// Shows the block with this `^id` in the tab's note and marks it.
    func showBlock(_ identifier: String, inTab tabID: UUID) {
        let document = document(for: tabID)
        guard let text = document.markdownSession?.text, let block = NoteBlocks.block(withIdentifier: identifier, in: text) else { return }
        document.headingScrollRequest = HeadingLocator.scrollRequest(showing: block.range, in: text as NSString)
    }

    /// Whether Graphite's folder in iCloud Drive can hold a new vault now: an iCloud account is
    /// signed in and iCloud Drive is on for Graphite. Found off the main thread.
    func isApplicationICloudFolderAvailable() async -> Bool {
        (try? await ApplicationICloudFolder.documentsFolderInBackground()) != nil // a failure means it is not available
    }
}

extension WindowTabsToRestore {
    /// Whether the window takes up its vault where it was left, instead of showing something new from it.
    var returnsToWhatWasLeft: Bool {
        switch self {
        case .vaultsLast, .window: true
        case .none, .file: false
        }
    }
}
