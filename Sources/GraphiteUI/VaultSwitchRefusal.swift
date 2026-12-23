/**
 * File: VaultSwitchRefusal.swift
 * ------------------------------
 * Layer: UI
 * Description: Why a window keeps its vault open when another one is chosen, and why a vault stays in the vault list,
 *              in words for the person.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation

/// Why the open vault cannot be left yet.
enum VaultSwitchRefusal: LocalizedError, Equatable {
    /// A drawing is open in its editor, and it saves through the open vault.
    case drawingIsOpen
    /// Notebooks are being imported into the open vault.
    case notebookImportIsRunning
    /// Notion's export is being imported into the open vault.
    case notionImportIsRunning
    /// Something is being edited in a sheet over Settings, which belongs to the open vault.
    case settingsSheetIsOpen

    var errorDescription: String? {
        switch self {
        case .drawingIsOpen: "Insert or cancel the drawing before switching vaults."
        case .notebookImportIsRunning: "Wait for the notebook import to finish, or stop it, before switching vaults."
        case .notionImportIsRunning: "Wait for the Notion import to finish, or stop it, before switching vaults."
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
        errorMessage = problem
    }
}
