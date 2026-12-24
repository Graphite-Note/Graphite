/**
 * File: NotionAPIImportForm.swift
 * -------------------------------
 * Layer: UI
 * Description: Import from Another App's way through Notion's API: how to make the integration and share pages with it,
 *              its token kept in the device's keychain, a new folder or an earlier import to update, and Import.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteApple
import GraphiteCore

/// The sheet's sections for an import through Notion's API. A token typed here is kept in the keychain when the import
/// starts, never in the vault or a file, and the next import starts with it; Forget Token removes it. A keychain that does
/// not keep it is said here before the import starts (`NoteAppTokenKeeping`), since starting closes the sheet.
struct NotionAPIImportForm: View {
    let directory: VaultPath
    /// The folders of `directory` holding an earlier import through the API.
    let earlierImports: [VaultPath]
    let start: @MainActor (_ token: String, _ directory: VaultPath, _ earlierImport: VaultPath?) -> Void
    @State private var token: NoteAppTokenEntry
    /// The earlier import to update, nil for a new folder.
    @State private var earlierImport: VaultPath?

    init(directory: VaultPath, earlierImports: [VaultPath], tokenStore: NoteAppTokenStore = .notion(),
         start: @escaping @MainActor (_ token: String, _ directory: VaultPath, _ earlierImport: VaultPath?) -> Void) {
        self.directory = directory
        self.earlierImports = earlierImports
        self.start = start
        _token = State(initialValue: NoteAppTokenEntry(store: tokenStore))
    }

    var body: some View {
        Section {
            Text(NoteAppImportWording.apiSteps)
        } header: {
            Text("In Notion")
        }
        NoteAppTokenSection(entry: token, prompt: "Integration token (ntn_…)", app: .notionAPI, fieldIdentifier: "notion-import-token")
        Section {
            Picker("Into", selection: $earlierImport) {
                Text(NoteAppImportWording.destinationDescription(of: directory, app: .notionAPI)).tag(VaultPath?.none)
                ForEach(earlierImports, id: \.self) { folder in
                    Text(NoteAppImportWording.updateDescription(of: folder)).tag(VaultPath?.some(folder))
                }
            }
        } footer: {
            Text(earlierImport == nil ? NoteAppImportWording.apiWhatIsImported : NoteAppImportWording.updateWhatIsImported).explanatoryFooterText()
        }
        Section {
            NoteAppImportStartButton(title: NoteAppImportWording.startTitle(from: .notionAPI, updatesEarlierImport: earlierImport != nil,
                                                                            startsWithoutKeepingToken: token.startsWithoutKeepingToken),
                                     hasToken: token.hasToken, identifier: "notion-import-api-start", start: startImport)
        }
    }

    private func startImport() {
        guard let token = token.tokenForImport() else { return }
        start(token, directory, earlierImport)
    }
}
