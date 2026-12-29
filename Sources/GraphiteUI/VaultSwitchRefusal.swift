/**
 * File: VaultSwitchRefusal.swift
 * ------------------------------
 * Layer: UI
 * Description: Why a window keeps its vault open when another one is chosen, and why a vault stays in the vault list,
 *              in words for the person.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// Why the open vault cannot be left yet.
enum VaultSwitchRefusal: LocalizedError, Equatable {
    /// A drawing is open in its editor, and it saves through the open vault.
    case drawingIsOpen
    /// Notebooks are being imported into the open vault.
    case notebookImportIsRunning
    /// Another app's export is being imported into the open vault.
    case noteAppImportIsRunning
    /// The transcript of a recording is being written into the open vault.
    case transcriptIsRunning
    /// Something is being edited in a sheet over Settings, which belongs to the open vault.
    case settingsSheetIsOpen

    var errorDescription: String? {
        switch self {
        case .drawingIsOpen: "Insert or cancel the drawing before switching vaults."
        case .notebookImportIsRunning: "Wait for the notebook import to finish, or stop it, before switching vaults."
        case .noteAppImportIsRunning: "Wait for the import to finish, or stop it, before switching vaults."
        case .transcriptIsRunning: "Wait for the transcript to finish, or cancel it, before switching vaults."
        case .settingsSheetIsOpen: "Finish or cancel what is open in Settings before switching vaults."
        }
    }
}

/// Why a vault cannot be removed from the vault list.
enum VaultRemovalRefusal: LocalizedError, Equatable {
    /// Another window has the vault open.
    case openInAnotherWindow

    var errorDescription: String? {
        switch self {
        case .openInAnotherWindow: "This vault is open in another window. Close it there before removing it from the list."
        }
    }
}

extension WorkspaceModel {
    /// Refuses while something runs that is saved through the open vault's store.
    func refuseToLeaveDuringWork(isReopeningCurrentVault: Bool) throws {
        guard !recording.state.isActive else { throw GraphiteError.unavailable("Finish the current recording before switching vaults.") }
        guard notebookImport?.isImporting != true else { throw VaultSwitchRefusal.notebookImportIsRunning }
        guard noteAppImport?.isImporting != true else { throw VaultSwitchRefusal.noteAppImportIsRunning }
        guard !recordingTranscripts.isWorking else { throw VaultSwitchRefusal.transcriptIsRunning }
        guard isReopeningCurrentVault || drawingBeingEdited.request == nil else { throw VaultSwitchRefusal.drawingIsOpen }
        // The sheet would go with the vault its page belongs to, and what is typed in it too.
        guard isReopeningCurrentVault || !hasSettingsSheet else { throw VaultSwitchRefusal.settingsSheetIsOpen }
    }

    /// Says why a link's vault did not open. Settings' own alert waits until the sheet over Settings closes, so a refusal for
    /// that sheet is shown over it, and on the Mac, where Settings is a window beside this one, in this window.
    func showVaultSwitchProblem(_ problem: String?, after error: any Error) {
        if error as? VaultSwitchRefusal == .settingsSheetIsOpen {
            #if os(macOS)
            openWindow.bringToFront?()
            #else
            if let problem, settingsSheetWatch?.show(problem) == true { return }
            #endif
        }
        if let problem { errorMessage = problem } // Nil would dismiss the message shown.
    }
}
