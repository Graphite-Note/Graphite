/**
 * File: VaultSwitcherMenuItems.swift
 * ----------------------------------
 * Layer: UI
 * Description: The known vaults and the vault manager as menu items: the vault bar's menu, the phone's title menu and
 *              File › Open Vault.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// Every known vault for a one-tap switch, and the vault manager: the vault bar's menu, and
/// on a phone the file list's title menu, which also says how far indexing has come.
struct VaultSwitcherMenuItems: View {
    @Bindable var workspace: WorkspaceModel
    let manageVaults: () -> Void
    var showsIndexingMessage = true
    /// The shortcut Manage Vaults… shows and answers in the menu bar, whose items make a shortcut work.
    var manageVaultsShortcut: KeyboardShortcut? = nil

    var body: some View {
        if !workspace.vaultLibrary.vaults.isEmpty {
            Picker("Vaults", selection: Binding(get: { workspace.currentVaultIdentifier }, set: { identifier in
                guard let identifier, let vault = workspace.vaultLibrary.vault(withIdentifier: identifier) else { return }
                Task {
                    do {
                        try await workspace.openVault(vault)
                        if workspace.currentVaultIdentifier == identifier { workspace.commitFeedback.play() }
                    } catch { workspace.errorMessage.report(error) }
                }
            })) {
                ForEach(workspace.vaultLibrary.vaults) { vault in
                    Text(vault.name).tag(Optional(vault.id))
                }
            }
            .pickerStyle(.inline)
        }
        Button("Manage Vaults…", systemImage: "folder.badge.gearshape") { manageVaults() }
            .keyboardShortcut(manageVaultsShortcut)
        if workspace.store != nil { RevealInFinderButton(path: .root, vaultRoot: workspace.folderAccess?.root, title: "Reveal Vault in Finder") }
        if showsIndexingMessage, workspace.store != nil, !workspace.indexScan.message.isEmpty {
            Section { Text(workspace.indexScan.message) }
        }
    }
}
