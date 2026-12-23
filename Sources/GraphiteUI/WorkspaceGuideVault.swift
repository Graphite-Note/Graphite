/**
 * File: WorkspaceGuideVault.swift
 * -------------------------------
 * Layer: UI
 * Description: Opening the Graphite Guide vault from the Guide: the reader's copy of the downloaded pack, brought up
 *              to a newer pack first, at a note.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteApple

extension WorkspaceModel {
    /// `graphite://guide`: opens the reader's copy of the Graphite Guide vault (`GuideVaultCopy`), making it from the
    /// downloaded pack the first time or when `freshCopy` asks, then the note `file` resolves to, or `Start here`. A
    /// copy made from an earlier pack is brought up to this one first (`GuideVaultCopyUpdate`), and the notice says once
    /// what changed. The Guide's buttons download the pack before they send the link; for a link that comes without it, as
    /// one guide's link to another device's does, it is downloaded here.
    func openGuideVault(at file: String?, freshCopy: Bool, of device: GuideDevice) async {
        guard let pack = GuideVaultPack.pack(for: device, on: .current), let packFolder = await guideFolder(of: pack, for: device) else { return }
        do {
            let copy = GuideVaultCopy(of: device, on: .current, documentsFolder: try VaultLocator.applicationDocumentsFolder(), defaults: deviceDefaults)
            var updateSummary: String?
            let name: String
            if !freshCopy, let existingName = copy.existingCopyName() {
                name = existingName
                if copy.recordedRevision() != pack.revision {
                    updateSummary = try await bringGuideCopyUp(to: pack, from: packFolder, copy: copy, named: name, device: device)
                }
            } else {
                name = try copy.makeCopy(of: pack, from: packFolder)
            }
            let vaultFolder = try VaultLocator.applicationDocumentsFolder().appendingPathComponent(name, isDirectory: true)
            if folderAccess?.root.standardizedFileURL != vaultFolder.standardizedFileURL { try await openFolderAsVault(vaultFolder) }
            // A newer choice of vault, made while this one waited its turn, wins.
            guard folderAccess?.root.lastPathComponent == name else { return }
            await openLinkedFile(file ?? GuideVaultPack.startNote)
            if let updateSummary {
                notice = updateSummary
                noticeComesWithSelection = selection
            }
        } catch let refusal as VaultSwitchRefusal {
            showVaultSwitchProblem(refusal.errorDescription, after: refusal)
        } catch let graphiteError as GraphiteError {
            // Such as a recording under way, which keeps the vault that is open.
            errorMessage = graphiteError.errorDescription
        } catch {
            // A copy needs room on the device; opening it, a readable folder in Graphite's own Documents.
            errorMessage = "Graphite could not copy or open the Graphite Guide vault. Check that this device has room, then try again from the Guide."
        }
    }

    /// The downloaded pack's folder, downloading it first if it is not here. Nil when it could not be, which the window says,
    /// or when the reader opened another vault while it came.
    private func guideFolder(of pack: AddOnPack, for device: GuideDevice) async -> URL? {
        if let folder = processServices.addOns.downloadedFolder(of: pack) { return folder }
        let openRoot = folderAccess?.root
        notice = "Downloading the \(device.name) guide…"
        let folder = await processServices.addOns.downloadedFolderOnceFetched(of: pack)
        guard folderAccess?.root == openRoot else { return nil }
        notice = nil
        if folder == nil, case .failed(let failure) = processServices.addOns.state(of: pack) {
            errorMessage = failure.explanation + " Try again when you are online."
        }
        return folder
    }

    /// Opening another document clears the notice, unless it is the document the notice came with, whose selection
    /// the window sees after the notice was set (the Guide's update, said over the note it opened).
    func clearNoticeOnSelectionChange() {
        if selection == nil || selection != noticeComesWithSelection { notice = nil }
        noticeComesWithSelection = nil
    }

    /// Brings the reader's copy `name` up to `pack` off the main thread, records it, and returns the words that say what
    /// changed, or nil when nothing the reader would notice did.
    private func bringGuideCopyUp(to pack: AddOnPack, from packFolder: URL, copy: GuideVaultCopy, named name: String,
                                  device: GuideDevice) async throws -> String? {
        let update = GuideVaultCopyUpdate(packFolder: packFolder, copyFolder: copy.documentsFolder.appendingPathComponent(name, isDirectory: true),
                                          files: pack.files, earlierFiles: GuideVaultPack.earlierFiles(for: device),
                                          previousFileNames: copy.recordedFileNames(),
                                          previousFileHashes: copy.recordedFileHashes())
        let changes = try await Task.detached(priority: .userInitiated) { try update.apply() }.value
        copy.record(pack)
        return GuideVaultUpdateSummary.text(for: changes)
    }
}
