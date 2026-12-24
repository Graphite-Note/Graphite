/**
 * File: WorkspaceVaultLeaving.swift
 * ---------------------------------
 * Layer: UI
 * Description: The names still being typed when the window leaves its vault for another: each goes to the item it was
 *              typed for, without a question and without holding up the vault that opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// A name field that is not a row's of the file list, such as a note's title on the iPhone and the iPad.
@MainActor
protocol NameBeingTyped: AnyObject {
    /// Keeps the name as when the field is left, and returns once the item has it.
    func keepNameBeingTyped() async
}

/// The window's vault on its way out, from the moment another is about to open.
@MainActor
final class VaultLeaving {
    /// Whether the window is leaving its vault now: a rename then asks nothing and waits for no scan.
    private(set) var isUnderWay = false
    /// What was done without asking, said once the next vault shows.
    var notice: String?
    private var waits: [AsyncStream<Void>.Continuation] = []

    func begin() { isUnderWay = true }

    /// Ends once the vault is left, or stays open after all.
    func decision() -> AsyncStream<Void> {
        let (decision, decided) = AsyncStream.makeStream(of: Void.self)
        waits.append(decided)
        return decision
    }

    func end() {
        isUnderWay = false
        for wait in waits { wait.finish() }
        waits = []
    }
}

extension WorkspaceModel {
    /// The vault is left for another: a name still being typed in a row, a library tile or a note's title goes to the item it
    /// was typed for. The keyboard stays in the field when a menu or a shortcut opens the vault, and the field went with its
    /// row, or named an item of the next vault.
    func keepNameBeingTypedBeforeLeavingVault() async {
        // Where the vault's folder is gone, a new item would make it again.
        guard let root = folderAccess?.root, FileManager.default.fileExists(atPath: root.path) else { return }
        vaultLeaving.begin()
        endRunningScanWaits() // A rename that waits for the scan goes on once the vault is left.
        await fileTreeNaming?.keepNameBeingTyped()
        await libraryNaming?.keepNameBeingTyped()
        await titleNaming?.keepNameBeingTyped()
    }

    /// The vault is left, or stays open after all.
    func endLeavingVault() {
        vaultLeaving.end()
        tellAboutNamesKept()
    }

    /// Says what became of a name kept as the vault was left, over the document the next one shows.
    func tellAboutNamesKept() {
        guard let noticeOfVaultLeft = vaultLeaving.notice else { return }
        vaultLeaving.notice = nil
        notice = noticeOfVaultLeft
        noticeComesWithSelection = selection
    }

    /// Finishes a rename behind the next vault: the links to the item are known only once the vault being left has been read
    /// whole, which can take from seconds to minutes. Quitting and closing the window wait for it as for any rename.
    func moveOnceVaultIsRead(_ path: VaultPath, to destination: VaultPath) -> FileMoveOutcome {
        guard let store, let currentVaultIdentifier, let folderAccess else { return .refused(.noVaultOpen) }
        let vault = VaultBeingLeft(identifier: currentVaultIdentifier, access: folderAccess, store: store,
                                   asksAboutLinks: !vaultSettings.updatesLinksAutomatically)
        let decision = vaultLeaving.decision()
        Task {
            await vaultChangesAskedFor.including {
                do { try await finishMove(of: path, to: destination, in: vault, leavingDecided: decision) } catch { errorMessage.report(error) }
            }
        }
        return .queued
    }

    private struct VaultBeingLeft {
        let identifier: UUID
        /// Holds Graphite's permission for the folder until the move is done.
        let access: FolderAccess
        let store: VaultStore
        let asksAboutLinks: Bool
    }

    private func finishMove(of path: VaultPath, to destination: VaultPath, in vault: VaultBeingLeft, leavingDecided decision: AsyncStream<Void>) async throws {
        let changesInTurn = processServices.vaultChangesInTurn(forVault: vault.identifier)
        let request = changesInTurn.request(path, to: destination)
        // Held before the window lets go of its own, so the scan under way goes on.
        let lease = try await processServices.vaultIndexes.lease(forVault: vault.identifier, root: vault.access.root)
        defer { lease.end() }
        for await _ in decision {}
        lease.requestScan(.unlessScanned)
        guard await lease.waitForScanOfWholeVault() else {
            throw GraphiteError.unavailable(FileMoveRefusal.vaultStillBeingRead(movedName: path.name).message)
        }
        await waitUntilWindowKnowsOfScan(ofVault: vault.identifier)
        // The vault stayed, or is back: its open documents have to follow.
        if currentVaultIdentifier == vault.identifier {
            _ = await planMove(request, asking: nil)
            return
        }
        try await changesInTurn.inTurn {
            let path = request.path, destination = request.destination
            let savedPaths = await saveNotesOfOtherWindows(in: vault) + changesInTurn.planningBegins(for: request)
            if !savedPaths.isEmpty { try await lease.index.refresh(paths: savedPaths, root: vault.access.root) }
            await changesInTurn.indexRefreshFollowingMoves?.value
            let fileOperations = lease.fileOperations(in: vault.store)
            let plan = try await fileOperations.linkUpdates(forMoving: path, to: destination)
            if plan.hasNameThatBreaksWikilinks {
                throw GraphiteError.invalidFile(FileMoveRefusal.nameBreaksWikilinks(newName: destination.name, movedName: path.name).message)
            }
            let report = try await vaultChangesUnderWay.including {
                try await changesInTurn.moveItem(clock: clock) { itemDidMove in
                    try await fileOperations.move(path, to: destination, applying: plan, didMove: itemDidMove)
                }
            }
            changesInTurn.itemMoved(from: path, to: destination)
            // Before the next move, which finds the notes linking to its item through the index. A scan makes up for what is not read.
            try? await lease.index.refresh(paths: Array(report.moves.keys) + Array(report.moves.values) + report.updatedNotes, root: vault.access.root)
            _ = finishMoveInClosedVault(vault.identifier, report, from: path, to: destination, updatesLinks: true)
            if vault.asksAboutLinks, plan.changedLinkCount > 0 {
                notice = Self.linksUpdatedUnasked(renaming: path, to: destination, inVaultNamed: vault.access.root.lastPathComponent)
            }
        }
    }

    /// A vault opened again shows before the window has its index back, and refuses renames until it has heard that the
    /// scan, which has ended by now, did.
    private func waitUntilWindowKnowsOfScan(ofVault identifier: UUID) async {
        while !hasCompletedIndexScan, currentVaultIdentifier == identifier {
            let (changes, changed) = AsyncStream.makeStream(of: Void.self)
            withObservationTracking {
                _ = hasCompletedIndexScan
                _ = currentVaultIdentifier
            } onChange: { changed.finish() }
            for await _ in changes {}
        }
    }

    /// What Graphite keeps on the device for a vault no longer open here follows an item moved in it: its recovery copies,
    /// and the tabs the vault was left with, where the item's tab was missing once the vault opened again.
    func followMoveInWhatIsKept(forVault identifier: UUID, from path: VaultPath, to destination: VaultPath) {
        processServices.unsavedDrafts.moveDrafts(from: path, to: destination, inVault: identifier)
        if let copies = try? FileRecoveryStore.forVault(identifier: identifier, in: applicationFolders.applicationSupportFolder) { // No copies then.
            workOnRecoveryCopies { try? copies.followMove(from: path, to: destination) } // Copies left there are still listed.
        }
        let tabsKey = Self.tabLayoutKey(for: identifier)
        guard let storedTabs = deviceDefaults.data(forKey: tabsKey),
              var tabs = try? JSONDecoder().decode(SavedTabLayout.self, from: storedTabs) else { return } // None, or another build's.
        for groupIndex in tabs.groups.indices {
            for tabIndex in tabs.groups[groupIndex].tabs.indices {
                guard let shownPath = tabs.groups[groupIndex].tabs[tabIndex].path.flatMap({ path in try? VaultPath(path) }), // Not a path: left as it is.
                      shownPath.isInside(path), let movedPath = try? shownPath.replacingPrefix(path, with: destination) else { continue }
                tabs.groups[groupIndex].tabs[tabIndex].path = movedPath.rawValue
            }
        }
        if let movedTabs = try? JSONEncoder().encode(tabs) { deviceDefaults.set(movedTabs, forKey: tabsKey) } // Plain values that always encode.
    }

    func refuseMoveInClosedVault(of path: VaultPath) -> FileMoveOutcome {
        let refusal = FileMoveRefusal.vaultClosed(movedName: path.name)
        errorMessage = refusal.message
        return .refused(refusal)
    }

    /// Another window may have the vault open too, with links just typed. Returns the notes saved.
    private func saveNotesOfOtherWindows(in vault: VaultBeingLeft) async -> [VaultPath] {
        var savedPaths: [VaultPath] = []
        for note in processServices.openNotes.sessions(inFolder: vault.access.root) {
            note.takeInEverythingTyped()
            guard note.hasUnsavedChanges else { continue }
            do { try await note.save() } catch { continue } // The note itself says why and keeps its text.
            if note.vaultRoot.standardizedFileURL == vault.access.root.standardizedFileURL { savedPaths.append(note.path) }
        }
        return savedPaths
    }

    /// Links were changed in a vault whose settings ask first, but the question would have gone with the vault, and left as
    /// they were the links would no longer lead anywhere.
    static func linksUpdatedUnasked(renaming path: VaultPath, to destination: VaultPath, inVaultNamed vaultName: String) -> String {
        "“\(path.name)” in “\(vaultName)” is now “\(destination.name)”, and the links to it were updated."
    }
}
