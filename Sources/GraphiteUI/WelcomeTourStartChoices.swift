/**
 * File: WelcomeTourStartChoices.swift
 * -----------------------------------
 * Layer: UI
 * Description: The iPhone's welcome tour ends in these three buttons: try the Guide Vault, create a new vault, open a
 *              folder as a vault. They are the one place to choose how to start, so no second welcome screen follows the
 *              tour; a vault opened from any of them closes the tour.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import UniformTypeIdentifiers

/// The tour's last page's choices, each a button with a line under it saying what it does. Creating a vault shows the new
/// vault's sheet over the tour, and opening a folder shows the system's folder picker; once a vault is open the tour closes.
/// Without vault actions (a tour laid out in a test) only the Guide Vault is offered.
struct WelcomeTourStartChoices: View {
    let vaultActions: WelcomeTourVaultActions?
    let closeTour: () -> Void
    /// Whether the page is short, as on iPhone Duo's outer display: less room between the choices, so the last one's line is seen.
    var isShort = false
    @Environment(\.accent) private var accent
    @State private var showsNewVaultForm = false
    @State private var showsFolderPicker = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: isShort ? 10 : 16) {
            GuideVaultButton(title: "Try the Guide Vault", note: nil, fillsWidth: true, didOpen: closeTour)
                .buttonStyle(.borderedProminent)
            if vaultActions != nil {
                choice("Create New Vault", systemImage: "plus.rectangle.on.folder",
                       detail: "On this iPhone, or in iCloud Drive for all your devices.") { showsNewVaultForm = true }
                choice("Open Folder as Vault", systemImage: "folder",
                       detail: "Such as an Obsidian vault in iCloud Drive.") { showsFolderPicker = true }
            }
        }
        .controlSize(.large)
        .padding(.top, isShort ? 0 : 4)
        .sheet(isPresented: $showsNewVaultForm) {
            if let vaultActions { vaultActions.newVaultForm(closeTour).tint(accent) }
        }
        .fileImporter(isPresented: $showsFolderPicker, allowedContentTypes: [.folder]) { pickedFolder in
            switch pickedFolder {
            case .success(let folder): openFolder(folder)
            case .failure(let error): errorMessage.report(error)
            }
        }
        .errorAlert($errorMessage)
    }

    private func choice(_ title: String, systemImage: String, detail: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: isShort ? 4 : 6) {
            Button(action: action) {
                Label(title, systemImage: systemImage).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Text(detail).font(.footnote).foregroundStyle(GraphiteChrome.explanatoryText).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func openFolder(_ folder: URL) {
        guard let vaultActions else { return }
        Task {
            do {
                try await vaultActions.openFolder(folder)
                closeTour()
            } catch { errorMessage.report(error) }
        }
    }
}

/// What the tour's last page does with the window's vaults, as closures so the tour's views hold no workspace model: whether a
/// vault is open, the form that creates one, and opening a folder as one.
struct WelcomeTourVaultActions {
    let hasOpenVault: @MainActor () -> Bool
    let newVaultForm: @MainActor (_ didCreate: @escaping () -> Void) -> AnyView
    let openFolder: @MainActor (URL) async throws -> Void

    @MainActor
    fileprivate init(hasOpenVault: @escaping @MainActor () -> Bool, newVaultForm: @escaping @MainActor (_ didCreate: @escaping () -> Void) -> AnyView,
                     openFolder: @escaping @MainActor (URL) async throws -> Void) {
        self.hasOpenVault = hasOpenVault
        self.newVaultForm = newVaultForm
        self.openFolder = openFolder
    }
}

extension WorkspaceModel {
    /// What the welcome tour's last page does with this window's vaults.
    @MainActor var welcomeTourVaultActions: WelcomeTourVaultActions {
        WelcomeTourVaultActions(hasOpenVault: { [self] in store != nil },
                                newVaultForm: { [self] didCreate in AnyView(NewVaultForm(workspace: self, didCreate: didCreate)) },
                                openFolder: { [self] folder in try await openFolderAsVault(folder) })
    }
}
