/**
 * File: NoteAppTokenSection.swift
 * -------------------------------
 * Layer: UI
 * Description: The token field of an import through an app's API: a token typed, or the one the device's keychain keeps,
 *              with Forget Token.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteApple

/// The token of an import through an app's API, typed or kept from the import before. It is kept in the keychain when an
/// import starts, never in the vault or a file, and the next import starts with it. A keychain that does not keep it is said
/// here before the import starts (`NoteAppTokenKeeping`), since starting closes the sheet.
@MainActor @Observable
final class NoteAppTokenEntry {
    var typedToken = ""
    private(set) var hasStoredToken = false
    /// What the keychain refused, as the person reads it.
    private(set) var keychainMessage: String?
    private var keeping = NoteAppTokenKeeping()
    @ObservationIgnored private let store: NoteAppTokenStore

    init(store: NoteAppTokenStore) {
        self.store = store
    }

    private var trimmedToken: String { typedToken.trimmingCharacters(in: .whitespacesAndNewlines) }

    var hasToken: Bool { !trimmedToken.isEmpty || hasStoredToken }

    func readStore() {
        hasStoredToken = store.token() != nil
    }

    /// Whether the next press imports although the keychain did not keep the token.
    var startsWithoutKeepingToken: Bool { keeping.startsWithoutKeeping(typedToken) }

    /// The token to import with, a typed one kept for the next import; nil when there is none, or when the form first has
    /// to say that the keychain did not keep it.
    func tokenForImport() -> String? {
        let token = keeping.tokenToStart(typedToken: typedToken, storedToken: store.token, keep: store.setToken)
        keychainMessage = keeping.refusedToken == nil ? nil : NoteAppImportWording.tokenNotKept
        return token
    }

    func forget() {
        do {
            try store.forgetToken()
            hasStoredToken = false
            keychainMessage = nil
        } catch {
            keychainMessage = NoteAppImportWording.tokenNotForgotten
        }
    }
}

struct NoteAppTokenSection: View {
    @Bindable var entry: NoteAppTokenEntry
    /// What the empty field asks for, "Integration token (ntn_…)".
    let prompt: String
    let app: ImportableNoteApp
    let fieldIdentifier: String

    var body: some View {
        Section {
            SecureField(entry.hasStoredToken ? "Saved in this device's keychain" : prompt, text: $entry.typedToken)
                // No content type: the system would offer to keep the token in Passwords, outside Graphite's own item.
                .autocorrectionDisabled()
                #if canImport(UIKit)
                .textInputAutocapitalization(.never)
                #endif
                .accessibilityIdentifier(fieldIdentifier)
            if entry.hasStoredToken {
                Button("Forget Token", systemImage: "key.slash", role: .destructive) { entry.forget() }
                    .frame(minHeight: GraphiteChrome.minimumTarget)
            }
            if let keychainMessage = entry.keychainMessage { Text(keychainMessage).foregroundStyle(.red) }
        } header: {
            Text("Token")
        } footer: {
            Text(NoteAppImportWording.tokenFooter(of: app)).explanatoryFooterText()
        }
        .onAppear { entry.readStore() }
    }
}

/// The row that starts an import through an app's API, dimmed until a token is there. A form's row draws the title of a
/// button with a symbol in the text's color, also while it is disabled, so on the iPhone and the iPad its colour is set here.
struct NoteAppImportStartButton: View {
    let title: String
    let hasToken: Bool
    let identifier: String
    let start: () -> Void

    var body: some View {
        Button(title, systemImage: "arrow.down.circle", action: start)
            #if canImport(UIKit)
            .foregroundStyle(hasToken ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            #endif
            .disabled(!hasToken)
            .frame(minHeight: GraphiteChrome.minimumTarget)
            .accessibilityIdentifier(identifier)
    }
}
