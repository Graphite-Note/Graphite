/**
 * File: LastVaultReading.swift
 * ----------------------------
 * Layer: UI
 * Description: Reads the vault used last while the first window is being made, so that the window's first frame can
 *              show its note instead of an empty column that is then drawn again and again.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import Foundation
import Synchronization
import GraphiteCore
import GraphiteApple

/// The vault used last, being read off the main actor from the moment Graphite starts.
///
/// SwiftUI takes a few hundred milliseconds to make the first window, and the vault was opened only after it had drawn
/// once: the window was then drawn again as the vault, its settings, its tabs and its file list arrived one by one.
/// The window shows what is read when it is made, or when it starts to open its vault, which waits for the reading no longer
/// than for the settings of any vault. When it has not ended by then, as when iCloud still downloads a settings file, or when
/// the vault cannot be read, the window opens the vault as it always did, and says what went wrong.
public final class LastVaultReading: Sendable {
    /// What a window needs to show the vault's tabs, in the vault's fonts.
    struct Vault: Sendable {
        let identifier: UUID
        let location: VaultLocation
        /// Open since before anything was read; the folder's security scope ends when nobody keeps this.
        let access: FolderAccess
        let settings: ObsidianSettings
        let appearance: ObsidianAppearance
    }

    /// The root's items in the vault's own order.
    struct RootListing: Sendable {
        let date: Date?
        let entries: [VaultEntry]
    }

    /// The note that was in front as the vault was left. It has no draft: text that could not be saved comes back as a note
    /// opens in the usual way.
    struct FrontNote: Sendable {
        let path: VaultPath
        let snapshot: FileSnapshot
    }

    /// The reading for the window that shows its vault, and that window's tabs in it.
    struct InWindow {
        let reading: LastVaultReading
        let tabs: WindowTabsToRestore
    }

    private struct Progress {
        var vault: Vault?
        var rootListing: RootListing?
        var frontNote: FrontNote?
        /// The reading itself, nil once it is taken.
        var underWay: Task<Void, Never>?
        /// Whether a window took the vault, or opened its own without it: what is read after that is let go of.
        var isOver = false
    }

    /// The note's text is laid out before the window's first frame, which a longer one would hold back. A constant of this class:
    /// one of the main actor's would be read only once the first window is made.
    static let largestNoteAtStart = 200_000

    private let progress = Mutex(Progress())
    let vaultIdentifier: UUID

    /// Starts reading the vault a launch reopens; nil for a launch that reopens none, or when none was opened yet.
    @MainActor
    public static func start(for launchMode: LaunchMode, processServices: ProcessServices) -> LastVaultReading? {
        guard launchMode.restoresLastVault, let vault = processServices.vaultLibrary.list.mostRecentlyOpened else { return nil }
        let reading = LastVaultReading(vaultIdentifier: vault.id)
        let updatesLinksWhenKeyIsAbsent = SettingsDevice.current == .phone
        // Not on an iPhone, where the note came no sooner with it and the first frame 0.2 seconds later.
        let layoutData = SettingsDevice.current == .phone ? nil : processServices.defaults.data(forKey: WorkspaceModel.tabLayoutKey(for: vault.id))
        let drafts = processServices.unsavedDrafts
        reading.progress.withLock { progress in
            progress.underWay = Task.detached(priority: .userInitiated) {
                async let noteReading: Void = reading.readFrontNote(of: vault, layoutData: layoutData, drafts: drafts)
                await reading.read(vault, updatesLinksWhenKeyIsAbsent: updatesLinksWhenKeyIsAbsent)
                await noteReading
            }
        }
        return reading
    }

    init(vaultIdentifier: UUID) { self.vaultIdentifier = vaultIdentifier }

    /// Reads `vault`. Whatever fails here is left out: the window then opens the vault itself, and reports it.
    func read(_ vault: KnownVault, updatesLinksWhenKeyIsAbsent: Bool) async {
        guard let (access, refreshedLocation) = try? VaultLocator.access(vault.location) else { return } // See above.
        let store = VaultStore(root: access.root)
        guard (try? await store.checkFolderCanBeListed()) != nil else { return } // See above.
        async let settingsReading = store.settings(updatesLinksWhenKeyIsAbsent: updatesLinksWhenKeyIsAbsent)
        async let appearanceReading = store.appearance()
        guard let settings = try? await settingsReading, let appearance = try? await appearanceReading else { return } // See above.
        let readVault = Vault(identifier: vault.id, location: refreshedLocation ?? vault.location, access: access, settings: settings, appearance: appearance)
        let isOver = progress.withLock { progress in
            if !progress.isOver { progress.vault = readVault }
            return progress.isOver
        }
        if isOver { return }
        let date = await store.listingDate(of: .root)
        guard let entries = try? await store.children(of: .root, sortedBy: settings.fileSortOrder) else { return } // See above.
        progress.withLock { progress in
            if !progress.isOver { progress.rootListing = RootListing(date: date, entries: entries) }
        }
    }

    /// Reads the note in front of the vault's tabs as last left. Whatever fails here is left out, as is any other file, a longer
    /// note, one only in iCloud and one with a draft: the tab then loads its file itself.
    func readFrontNote(of vault: KnownVault, layoutData: Data?, drafts: UnsavedDocumentDraftStore) async {
        guard let layoutData, let saved = try? JSONDecoder().decode(SavedTabLayout.self, from: layoutData), // See above.
              let path = TabLayout(saved: saved, fileExists: { _ in true }).activeTab.path, DocumentKind(path: path) == .markdown,
              !drafts.hasDraft(of: path, inVault: vault.id),
              let (access, _) = try? VaultLocator.access(vault.location) else { return } // See above.
        defer { withExtendedLifetime(access) {} } // A folder outside Graphite's own can be read only as long as this is held.
        let store = VaultStore(root: access.root)
        guard !store.isOnlyInTheCloud(path), let snapshot = try? await store.read(path, maximumBytes: Self.largestNoteAtStart) else { return } // See above.
        progress.withLock { progress in
            if !progress.isOver { progress.frontNote = FrontNote(path: path, snapshot: snapshot) }
        }
    }

    /// The reading, to wait for; nil once a window took the vault or opened its own.
    var underWay: Task<Void, Never>? { progress.withLock { progress in progress.underWay } }

    /// What is read by now, given to the first window that asks and to no other; nil when the vault is not read yet.
    func take() -> (vault: Vault, rootListing: RootListing?, frontNote: FrontNote?)? {
        progress.withLock { progress in
            guard let vault = progress.vault else { return nil }
            defer { progress = Progress(isOver: true) }
            return (vault, progress.rootListing, progress.frontNote)
        }
    }

    /// Lets go of what is read, and of what still will be: the window opens its vault itself.
    func leave() {
        progress.withLock { progress in progress = Progress(isOver: true) }
    }
}

extension WorkspaceModel {
    /// Puts the note read with the vault into the tab in front, so that the window's first frame shows it. Nothing happens when
    /// another file is in front, as in a window with tabs of its own, or when the text cannot be shown: the tab then loads its
    /// file itself, and says why it cannot.
    func showNoteReadAtStart(_ note: LastVaultReading.FrontNote) {
        let tab = layout.activeTab
        guard tab.path == note.path, let store,
              let session = try? noteSession(at: note.path, snapshot: note.snapshot, store: store) else { return } // See above.
        giveDraftKeeper(to: session)
        returnToHowItWasLeft(session)
        let document = document(for: tab.id)
        document.requestedPath = note.path
        document.markdownSession = session
        document.loadedPath = note.path
        noteFileShown(note.path)
        // In the first frame already, with the window's controls: nothing is waited for.
        documentsOnTheirWay.waitForFile(ofRestoredTab: nil)
        // The vault's folder is watched since now: what another app wrote after the note was read is told by nobody.
        Task { await session.checkExternalChange() }
    }
}
