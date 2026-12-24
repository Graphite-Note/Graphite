/**
 * File: StickerSettingsSection.swift
 * ----------------------------------
 * Layer: UI
 * Description: Settings › Files and Links › Stickers: the vault folder whose pictures are offered as stickers.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// The stickers folder as typed in Settings, kept by the page: a row's own state would be lost, and saved half typed, as
/// the row scrolls out of view.
struct TypedStickerFolder: Equatable {
    var text = ""
    /// The folder the text was filled in with: a text still equal to it was not typed, and saves nothing.
    private var folderShown = ""

    /// Shows the folder in use in the vault whose settings are open.
    @MainActor mutating func show(_ preferences: StickerPreferences, inVault vaultIdentifier: UUID? = nil) {
        folderShown = preferences.shownFolder(inVault: vaultIdentifier)
        text = folderShown
    }

    /// Shows a folder chosen elsewhere, as in another window's Settings; a name still being typed stays.
    @MainActor mutating func follow(_ preferences: StickerPreferences, inVault vaultIdentifier: UUID? = nil) {
        if text == folderShown { show(preferences, inVault: vaultIdentifier) }
    }

    /// Keeps what was typed. The answer says why a text that names no folder of the vault was refused, once.
    @MainActor mutating func save(to preferences: StickerPreferences, inVault vaultIdentifier: UUID? = nil) -> String? {
        guard text != folderShown else { return nil }
        let refusedText = preferences.chooseFolder(typed: text, inVault: vaultIdentifier) ? nil : text.trimmingCharacters(in: .whitespacesAndNewlines)
        show(preferences, inVault: vaultIdentifier)
        return refusedText.map { text in "“\(text)” is not a folder inside this vault. Stickers are still kept in “\(folderShown)”." }
    }
}

/// The stickers folder: picked from the vault's folders on a phone, typed elsewhere, as the attachment folder is.
struct StickerSettingsSection: View {
    let preferences: StickerPreferences
    let vaultRoot: URL?
    let vaultIdentifier: UUID?
    @Binding var typedFolder: TypedStickerFolder
    /// Keeps the typed folder on Return; the page does as it closes.
    let save: () -> Void

    var body: some View {
        Section {
            if SettingsDevice.current == .phone {
                SettingsFolderRow(title: "Folder", folder: preferences.folder(inVault: vaultIdentifier).rawValue, vaultRoot: vaultRoot) { folder in
                    // The phone's vault folder is an empty path, which typed would mean no choice.
                    _ = preferences.chooseFolder(typed: folder.isEmpty ? "/" : folder, inVault: vaultIdentifier) // A folder of the vault is always one.
                }
            } else {
                TextField("Folder path, for example Stickers", text: $typedFolder.text)
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(save)
                    .onChange(of: preferences.shownFolder(inVault: vaultIdentifier), initial: true) {
                        typedFolder.follow(preferences, inVault: vaultIdentifier)
                    }
            }
        } header: {
            Text("Stickers")
        } footer: {
            SettingsExplanation("Pictures in this folder are offered under Sticker… when you add an image to a page.",
                                detail: "Save as Sticker… puts a PNG file there, and any picture you add to the folder is a sticker too. "
                                    + "The folder is chosen on each device.")
        }
    }
}
