import Foundation
import GraphiteCore
import GraphiteIndex

/// Everything a copy reads from the open vault, taken when the copy is asked for: its name in
/// the database, its index and store, its folder (for the plugins that name its place
/// properties) and the server settings.
public struct PostgreSQLMirrorSource: Sendable {
    public let vaultName: String
    public let index: VaultIndex
    public let store: VaultStore
    public let vaultRoot: URL
    public let configuration: PostgreSQLMirrorConfiguration
    /// Which vault of this device's list it is, whatever its folder is named; nil when its copies are not remembered.
    public let vaultIdentifier: UUID?
    /// The folder names of the list's other vaults, whose rows are never taken for this vault's old ones.
    public let otherVaultNames: Set<String>

    public init(vaultName: String, index: VaultIndex, store: VaultStore, vaultRoot: URL, configuration: PostgreSQLMirrorConfiguration,
                vaultIdentifier: UUID? = nil, otherVaultNames: Set<String> = []) {
        self.vaultName = vaultName
        self.index = index
        self.store = store
        self.vaultRoot = vaultRoot
        self.configuration = configuration
        self.vaultIdentifier = vaultIdentifier
        self.otherVaultNames = otherVaultNames
    }
}
