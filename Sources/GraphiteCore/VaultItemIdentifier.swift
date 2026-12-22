/**
 * File: VaultItemIdentifier.swift
 * -------------------------------
 * Layer: Core
 * Description: The name a note, a file or a folder has outside Graphite, in the system's index and in shortcuts: the
 *              identifier of its vault and its path in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// What names one file or folder of one vault outside Graphite: `<vault identifier>/<path in the vault>`. Two vaults with a
/// note at the same path give two identifiers, and the vault itself is the identifier with an empty path.
///
/// The system stores the text in its index and in saved shortcuts, so its form is a contract: it never changes.
public struct VaultItemIdentifier: Hashable, Sendable {
    public let vaultIdentifier: UUID
    /// The vault's root for the vault itself.
    public let path: VaultPath

    public init(vaultIdentifier: UUID, path: VaultPath) {
        self.vaultIdentifier = vaultIdentifier
        self.path = path
    }

    /// Reads the text the system hands back; nil for text that names no file of a vault.
    public init?(text: String) {
        guard let separator = text.unicodeScalars.firstIndex(of: "/"), let vaultIdentifier = UUID(uuidString: String(text[..<separator])) else { return nil }
        let writtenPath = String(text.unicodeScalars[text.unicodeScalars.index(after: separator)...])
        guard let path = try? VaultPath(writtenPath) else { return nil } // No path of a vault, such as one that leaves it.
        self.init(vaultIdentifier: vaultIdentifier, path: path)
    }

    public var text: String { vaultIdentifier.uuidString + "/" + path.rawValue }

    /// The folder holding the item; nil for the vault itself.
    public var parent: VaultItemIdentifier? {
        path == .root ? nil : VaultItemIdentifier(vaultIdentifier: vaultIdentifier, path: path.parent)
    }
}
