/**
 * File: SiriTrialNotes.swift
 * --------------------------
 * Layer: UI
 * Description: The notes the Siri device test sends to the system (Docs/Siri-vault-answers-todo.md, section 1): the
 *              Markdown files of the vault opened last, read from their files without a window and without the index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

/// One note as the device test describes it to the system: its name, its folder and its raw Markdown.
public struct SiriTrialNote: Equatable, Sendable {
    /// The vault's identifier and the note's path in it, so notes of one name in two vaults stay apart.
    public let identifier: String
    public let name: String
    /// The path of the note's folder; empty at the vault's top.
    public let folderPath: String
    public let vaultName: String
    public let text: String
    public let creationDate: Date
    public let modificationDate: Date
}

/// Reads the notes of the device's vaults for the Siri device test. It writes nothing to a vault, and keeps one thing:
/// which vault's notes were sent and not taken back.
public enum SiriTrialNotes {
    private static let sentVaultKey = "GraphiteSiriTrialVault"

    public enum Failure: Error, Equatable, Sendable {
        case noVault
        case vaultUnreachable(vaultName: String)

        public var message: String {
            switch self {
            case .noVault: "Open a vault in Graphite first, then try again."
            case .vaultUnreachable(let vaultName): "Graphite can't reach the vault “\(vaultName)”. Open it in Graphite, then try again."
            }
        }
    }

    /// The vault whose notes the person sent. A rebuild the system asks for later sends this one again and no other: the
    /// vault opened last may by then be one that was never sent.
    public static func sentVault(defaults: UserDefaults = .standard) -> UUID? { defaults.string(forKey: sentVaultKey).flatMap(UUID.init(uuidString:)) }

    /// Records whose notes are being sent; nil once they are taken back.
    public static func recordSending(ofVault vaultIdentifier: UUID?, defaults: UserDefaults = .standard) {
        defaults.set(vaultIdentifier?.uuidString, forKey: sentVaultKey)
    }

    /// The vault Send Notes to Siri sends.
    @MainActor
    public static func vaultOpenedLast(defaults: UserDefaults = .standard) throws -> UUID {
        guard let vault = TodaysNoteShortcut.mostRecentlyOpenedVault(in: defaults) else { throw Failure.noVault }
        return vault.id
    }

    /// The identifiers of every note in the vault, in path order. Hidden files and folders are left out, as the index
    /// leaves them out, and so are notes still in iCloud, which reading would download.
    @MainActor
    public static func identifiersOfNotes(inVault vaultIdentifier: UUID, defaults: UserDefaults = .standard) async throws -> [String] {
        guard let vault = VaultLibrary(defaults: defaults).vault(withIdentifier: vaultIdentifier) else { throw Failure.noVault }
        let folderAccess = try await accessFolder(of: vault)
        let root = folderAccess.root
        let paths = await Task.detached(priority: .utility) { notePaths(in: root) }.value
        withExtendedLifetime(folderAccess) {}
        return paths.map { path in identifier(of: path, inVault: vault.id) }
    }

    /// The notes with these identifiers, each read from its file. One that is gone, or whose vault cannot be reached, is
    /// left out: the system drops an identifier it gets no note for.
    @MainActor
    public static func notes(identifiedBy identifiers: [String], defaults: UserDefaults = .standard) async -> [SiriTrialNote] {
        let vaults = VaultLibrary(defaults: defaults).vaults
        let pathsByVault = Dictionary(grouping: identifiers.compactMap(vaultAndPath(ofIdentifier:)), by: \.vaultIdentifier)
        var notes: [SiriTrialNote] = []
        for vault in vaults {
            guard let places = pathsByVault[vault.id], let folderAccess = try? await accessFolder(of: vault) else { continue } // Left out, as above.
            let root = folderAccess.root
            notes += await Task.detached(priority: .userInitiated) {
                places.compactMap { place in note(at: place.path, in: root, of: vault) }
            }.value
            withExtendedLifetime(folderAccess) {}
        }
        return notes
    }

    /// The `graphite://` link that opens the note, naming its vault by identifier.
    public static func openingLink(toNoteIdentifiedBy identifier: String) -> URL? {
        guard let place = vaultAndPath(ofIdentifier: identifier) else { return nil }
        return URL(string: VaultURI.openingLink(to: place.path, inVaultNamed: place.vaultIdentifier.uuidString))
    }

    // MARK: Private

    private struct NotePlace: Sendable {
        let vaultIdentifier: UUID
        let path: VaultPath
    }

    private static func identifier(of path: VaultPath, inVault vaultIdentifier: UUID) -> String {
        vaultIdentifier.uuidString + "/" + path.rawValue
    }

    private static func vaultAndPath(ofIdentifier identifier: String) -> NotePlace? {
        let parts = identifier.split(separator: "/", maxSplits: 1)
        guard parts.count == 2, let vaultIdentifier = UUID(uuidString: String(parts[0])),
              let path = try? VaultPath(String(parts[1])), !path.isHidden else { return nil } // Not one of the identifiers made above.
        return NotePlace(vaultIdentifier: vaultIdentifier, path: path)
    }

    private static func accessFolder(of vault: KnownVault) async throws -> FolderAccess {
        do {
            return try await VaultLocator.accessInBackground(vault.location).access
        } catch {
            throw Failure.vaultUnreachable(vaultName: vault.name)
        }
    }

    private static func notePaths(in root: URL) -> [VaultPath] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs]
        ) else { return [] }
        var paths: [VaultPath] = []
        for case let location as URL in enumerator {
            guard let path = try? VaultPath(location.relativePath), DocumentKind(path: path) == .markdown, // A name that is no vault path is no note.
                  let values = try? location.resourceValues(forKeys: [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey]), // Gone since it was listed.
                  values.isRegularFile == true, values.ubiquitousItemDownloadingStatus != .notDownloaded else { continue }
            paths.append(path)
        }
        return paths.sorted { first, second in first.rawValue < second.rawValue }
    }

    private static func note(at path: VaultPath, in root: URL, of vault: KnownVault) -> SiriTrialNote? {
        let location = root.appendingPathComponent(path.rawValue)
        guard DocumentKind(path: path) == .markdown,
              let text = try? String(contentsOf: location, encoding: .utf8), // Deleted since, or not UTF-8: no note to describe.
              let values = try? location.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey]) else { return nil } // Deleted since.
        let modificationDate = values.contentModificationDate ?? .distantPast
        return SiriTrialNote(identifier: identifier(of: path, inVault: vault.id), name: path.stem, folderPath: path.parent.rawValue, vaultName: vault.name,
                             text: text, creationDate: values.creationDate ?? modificationDate, modificationDate: modificationDate)
    }
}
