/**
 * File: NoteAppTokenKeeping.swift
 * ------------------------------
 * Layer: UI
 * Description: Which token an import through Notion's API starts with, and when it waits because the keychain did not
 *              keep the token typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import Foundation

/// Keeps the token typed in the import's form when its button is pressed. A keychain that does not keep it is said in
/// the form, which stays open for that: starting closes it. The next press with the same token imports all the same.
struct NoteAppTokenKeeping: Equatable {
    /// The token the keychain did not keep at the last press, nil when it kept it.
    private(set) var refusedToken: String?

    /// Whether the next press starts the import although the keychain did not keep `typedToken`.
    func startsWithoutKeeping(_ typedToken: String) -> Bool {
        refusedToken != nil && refusedToken == Self.trimmed(typedToken)
    }

    /// The token to start the import with, nil when there is none or the form has to say that this one was not kept.
    mutating func tokenToStart(typedToken: String, storedToken: () -> String?, keep: (String) throws -> Void) -> String? {
        let token = Self.trimmed(typedToken)
        guard !token.isEmpty else {
            refusedToken = nil
            return storedToken()
        }
        let hasBeenTold = startsWithoutKeeping(token)
        do {
            try keep(token)
            refusedToken = nil
            return token
        } catch {
            // Said in the form through `refusedToken`; the import itself needs only the token typed.
            refusedToken = token
            return hasBeenTold ? token : nil
        }
    }

    private static func trimmed(_ token: String) -> String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
