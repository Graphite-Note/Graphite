import Foundation
import GraphiteCore

/// Folder colors and symbols follow their folders when Graphite renames, moves or deletes
/// them, as bookmarks do. The library reads them again on its next listing.
extension WorkspaceModel {
    func followMoveInFolderStyles(from oldPath: VaultPath, to newPath: VaultPath) {
        guard let store else { return }
        Task { await updateFolderStyles(in: store) { styles in styles.followMove(from: oldPath, to: newPath) } }
    }

    func forgetFolderStyles(inside removedPath: VaultPath) {
        guard let store, let currentVaultIdentifier else { return }
        let changes = processServices.folderLookChanges(forVault: currentVaultIdentifier)
        changes.stylesOfDeletedFolders[removedPath] = Task {
            let styles = (try? await store.folderStyles())?.styles.filter { folder, _ in folder.isInside(removedPath) } ?? [:] // Not readable: reported below.
            await updateFolderStyles(in: store) { styles in styles.forget(removedPath) }
            if styles.isEmpty { changes.stylesOfDeletedFolders[removedPath] = nil }
            return styles
        }
    }

    /// Gives a folder put back by Undo, and the folders inside it, the looks they had when it was deleted.
    func bringBackFolderStyles(inside restoredPath: VaultPath) async {
        guard let store, let currentVaultIdentifier else { return }
        let changes = processServices.folderLookChanges(forVault: currentVaultIdentifier)
        guard let deletedStyles = await changes.stylesOfDeletedFolders.removeValue(forKey: restoredPath)?.value, !deletedStyles.isEmpty else { return }
        await updateFolderStyles(in: store) { styles in
            for (folder, style) in deletedStyles where styles.style(for: folder) == nil { styles.setStyle(style, for: folder) }
        }
    }

    private func updateFolderStyles(in store: VaultStore, _ change: @escaping @Sendable (inout FolderStyleList) -> Void) async {
        do { _ = try await store.updateFolderStyles(change) }
        catch { errorMessage = "Folder colors in “.obsidian/graphite-folder-styles.json” could not be updated. The folders themselves are unchanged." }
    }
}
