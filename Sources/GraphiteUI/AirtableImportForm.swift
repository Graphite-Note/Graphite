/**
 * File: AirtableImportForm.swift
 * ------------------------------
 * Layer: UI
 * Description: Import from Another App's way through Airtable's API: how to make the token and choose its bases, the token
 *              kept in the device's keychain, the folder the bases go into, and Import.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteApple
import GraphiteCore

/// The sheet's sections for an import through Airtable's API. The bases are chosen where the token is made: every base it
/// reaches is imported.
struct AirtableImportForm: View {
    let directory: VaultPath
    let start: @MainActor (_ token: String, _ directory: VaultPath) -> Void
    @State private var token: NoteAppTokenEntry

    init(directory: VaultPath, tokenStore: NoteAppTokenStore = .airtable(), start: @escaping @MainActor (_ token: String, _ directory: VaultPath) -> Void) {
        self.directory = directory
        self.start = start
        _token = State(initialValue: NoteAppTokenEntry(store: tokenStore))
    }

    var body: some View {
        Section {
            Text(ImportableNoteApp.airtable.exportSteps)
        } header: {
            Text(ImportableNoteApp.airtable.stepsHeading)
        }
        NoteAppTokenSection(entry: token, prompt: "Personal access token (pat…)", app: .airtable, fieldIdentifier: "airtable-import-token")
        Section {
            LabeledContent("Into", value: NoteAppImportWording.destinationDescription(of: directory, app: .airtable))
        } footer: {
            Text(NoteAppImportWording.whatIsImported(from: .airtable)).explanatoryFooterText()
        }
        Section {
            NoteAppImportStartButton(title: NoteAppImportWording.startTitle(from: .airtable, startsWithoutKeepingToken: token.startsWithoutKeepingToken),
                                     hasToken: token.hasToken, identifier: "airtable-import-start") {
                if let token = token.tokenForImport() { start(token, directory) }
            }
        }
    }
}
