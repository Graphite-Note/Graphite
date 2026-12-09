/**
 * File: SettingsFolderPicker.swift
 * --------------------------------
 * Layer: UI
 * Description: A folder setting on a phone: a row showing the folder chosen, which opens the vault's folders to pick
 *              one from, with a search field, in place of a typed path.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore

/// Which folders the picker lists for a search.
enum SettingsFolderChoices {
    /// Folders listed at most; in a vault with more, the others are found by searching.
    static let maximumListedCount = 2_000

    /// The vault folder first, then the folders whose path contains `query`, in the order given.
    static func matching(_ folders: [VaultPath], query: String) -> [VaultPath] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        let candidates = [VaultPath.root] + folders.filter { folder in folder != .root }
        guard !trimmedQuery.isEmpty else { return Array(candidates.prefix(maximumListedCount)) }
        let matches = candidates.lazy.filter { folder in !folder.rawValue.isEmpty && folder.rawValue.localizedCaseInsensitiveContains(trimmedQuery) }
        return Array(matches.prefix(maximumListedCount))
    }

    /// What a row shows for a folder setting: the folder's path, or `emptyFolderName` for an empty one (the vault
    /// folder, or a setting with no folder chosen yet).
    static func shownName(of folder: String, emptyFolderName: String) -> String {
        let trimmedFolder = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return trimmedFolder.isEmpty ? emptyFolderName : trimmedFolder
    }
}

/// A folder setting's row: its name and the folder chosen, opening the vault's folders. Every folder in a phone's
/// Settings was a typed path (the iPhone review of 2026-12-01).
struct SettingsFolderRow: View {
    let title: String
    /// The folder's path in the vault, empty for the vault folder.
    let folder: String
    let vaultRoot: URL?
    /// What the vault folder is called in this setting, such as "Vault Folder".
    var vaultFolderName = "Vault Folder"
    /// What the row shows while the folder is empty; nil shows `vaultFolderName`, as an empty folder is the vault's.
    var emptyFolderName: String? = nil
    let choose: (String) -> Void

    var body: some View {
        NavigationLink {
            SettingsFolderPickerPage(title: title, chosenFolder: folder, vaultRoot: vaultRoot, vaultFolderName: vaultFolderName, choose: choose)
        } label: {
            LabeledContent(title, value: SettingsFolderChoices.shownName(of: folder, emptyFolderName: emptyFolderName ?? vaultFolderName))
        }
        .disabled(vaultRoot == nil)
    }
}

/// The vault's folders, the chosen one marked; a tap chooses one and goes back.
private struct SettingsFolderPickerPage: View {
    let title: String
    let chosenFolder: String
    let vaultRoot: URL?
    let vaultFolderName: String
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var folders: [VaultPath] = []
    @State private var query = ""
    @State private var isLoading = true

    var body: some View {
        let chosen = chosenFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        List(SettingsFolderChoices.matching(folders, query: query), id: \.rawValue) { folder in
            Button {
                choose(folder.rawValue)
                dismiss()
            } label: {
                HStack {
                    Label(folder.rawValue.isEmpty ? vaultFolderName : folder.rawValue,
                          systemImage: folder.rawValue.isEmpty ? "building.columns" : "folder")
                        .foregroundStyle(Color.primary)
                    Spacer()
                    if folder.rawValue == chosen { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
                }
                .frame(minHeight: GraphiteChrome.minimumTarget)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(folder.rawValue == chosen ? .isSelected : [])
        }
        .overlay { if isLoading { ProgressView() } }
        .searchable(text: $query, prompt: "Find a folder")
        .navigationTitle(title)
        #if canImport(UIKit)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await loadFolders() }
    }

    private func loadFolders() async {
        guard let vaultRoot else { return }
        // A detached walk does not follow this task's cancellation, so it is told when the page goes.
        let folderWalk = Task.detached(priority: .userInitiated) { try VaultFolderListing.folders(in: vaultRoot) }
        let walk = { try await folderWalk.value }
        let walked = try? await withTaskCancellationHandler(operation: walk, onCancel: { folderWalk.cancel() }) // Nil when cancelled: the page is gone.
        guard let walkedFolders = walked else { return }
        folders = walkedFolders
        isLoading = false
    }
}
