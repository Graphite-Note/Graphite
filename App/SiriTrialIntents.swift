/**
 * File: SiriTrialIntents.swift
 * ----------------------------
 * Layer: App
 * Description: The Siri device test (Docs/Siri-vault-answers-todo.md, section 1): the notes of the vault opened last,
 *              described with Apple's Notes schema and sent to Spotlight, where Siri looks for answers. Nothing is sent
 *              until the person runs Send Notes to Siri in the Shortcuts app; Remove Notes from Siri takes it all back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import AppIntents
import CoreSpotlight
import GraphiteUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Why an action of the device test did nothing, in words the system shows.
struct SiriTrialError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// A vault, as the Notes schema describes the account that owns folders. Its identifier is the vault's identifier.
@available(macOS 27, *)
@AppEntity(schema: .notes.account)
struct VaultEntity {
    static let defaultQuery = VaultEntityQuery()

    let id: String
    @Property(indexingKey: \.displayName)
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

@available(macOS 27, *)
struct VaultEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [VaultEntity] {
        identifiers.map { identifier in VaultEntity(id: identifier, name: identifier) }
    }
}

/// A folder of the vault, as the Notes schema describes it. Its identifier is the vault's identifier and the folder's
/// path; the vault's own folder, which holds the notes outside every folder, has the vault's identifier alone.
@available(macOS 27, *)
@AppEntity(schema: .notes.folder)
struct FolderEntity: IndexedEntity {
    static let defaultQuery = FolderEntityQuery()

    let id: String
    @Property(indexingKey: \.displayName)
    var name: String
    var parentFolder: FolderEntity?
    var account: VaultEntity?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(vault: VaultEntity, pathComponents: [String]) {
        id = ([vault.id] + pathComponents).joined(separator: "/")
        name = pathComponents.last ?? vault.name
        parentFolder = pathComponents.isEmpty ? nil : FolderEntity(vault: vault, pathComponents: pathComponents.dropLast())
        account = vault
    }
}

@available(macOS 27, *)
struct FolderEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [FolderEntity] {
        identifiers.compactMap { identifier in
            let components = identifier.split(separator: "/").map(String.init)
            guard let vaultIdentifier = components.first else { return nil }
            return FolderEntity(vault: VaultEntity(id: vaultIdentifier, name: vaultIdentifier), pathComponents: Array(components.dropFirst()))
        }
    }
}

/// A note, as the Notes schema describes it, with the search keys the schema names. The text carries `textContent`:
/// without it the index holds little more than the name, and the test would answer the wrong question.
@available(macOS 27, *)
@AppEntity(schema: .notes.note)
struct NoteEntity: IndexedEntity {
    static let defaultQuery = NoteEntityQuery()

    let id: String
    @Property(indexingKey: \.displayName)
    var name: String
    @Property(indexingKey: \.textContent)
    var content: AttributedString?
    var attachments: [IntentFile]
    var isPinned: Bool
    @Property(indexingKey: \.contentCreationDate)
    var creationDate: Date?
    @Property(indexingKey: \.contentModificationDate)
    var modificationDate: Date?
    var folder: FolderEntity?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(folder?.name ?? "")")
    }

    init(note: SiriTrialNote) {
        id = note.identifier
        name = note.name
        content = AttributedString(note.text)
        attachments = []
        isPinned = false
        creationDate = note.creationDate
        modificationDate = note.modificationDate
        let vaultIdentifier = note.identifier.split(separator: "/").first.map(String.init) ?? ""
        folder = FolderEntity(
            vault: VaultEntity(id: vaultIdentifier, name: note.vaultName),
            pathComponents: note.folderPath.split(separator: "/").map(String.init))
    }
}

/// Finds notes by reading their files, so it answers when the system starts Graphite without a window.
@available(macOS 27, *)
struct NoteEntityQuery: IndexedEntityQuery {
    func entities(for identifiers: [String]) async throws -> [NoteEntity] {
        await SiriTrialNotes.notes(identifiedBy: identifiers).map(NoteEntity.init(note:))
    }

    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        try await SiriTrialIndex.send(identifiers)
    }

    /// The system lost its copy: the vault sent before is the one to send again, and a device where the test was never
    /// run, or where its notes were taken back, sends none.
    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        guard let vaultIdentifier = SiriTrialNotes.sentVault() else { return }
        try await SiriTrialIndex.send(await SiriTrialNotes.identifiersOfNotes(inVault: vaultIdentifier))
    }
}

/// The test's own Spotlight index, apart from the app's default one, so taking everything back is one call.
@available(macOS 27, *)
enum SiriTrialIndex {
    private static let notesPerBatch = 100
    private static var index: CSSearchableIndex { CSSearchableIndex(name: "SiriTrial") }

    static func send(_ identifiers: [String]) async throws {
        for batchStart in stride(from: 0, to: identifiers.count, by: notesPerBatch) {
            try Task.checkCancellation()
            let batch = Array(identifiers[batchStart..<min(batchStart + notesPerBatch, identifiers.count)])
            try await index.indexAppEntities(await SiriTrialNotes.notes(identifiedBy: batch).map(NoteEntity.init(note:)))
        }
    }

    /// Sends every note of the vault opened last, in place of whatever the test sent before.
    static func replaceEverything() async throws -> Int {
        let vaultIdentifier = try await SiriTrialNotes.vaultOpenedLast()
        let identifiers = try await SiriTrialNotes.identifiersOfNotes(inVault: vaultIdentifier)
        try await removeEverything()
        SiriTrialNotes.recordSending(ofVault: vaultIdentifier)
        try await send(identifiers)
        return identifiers.count
    }

    static func removeEverything() async throws {
        SiriTrialNotes.recordSending(ofVault: nil)
        try await index.deleteAllSearchableItems()
    }
}

/// Copies the notes of the vault opened last into the system's index. In front, since a large vault takes longer than the
/// system gives a background action. The descriptions of both actions name neither Siri nor Apple, which App Store Connect
/// refuses in a description (`InfoPropertyListDeclarationsTests`).
@available(macOS 27, *)
struct SendNotesToSiriIntent: AppIntent {
    static let title: LocalizedStringResource = "Send Notes to Siri (Test)"
    static let description = IntentDescription(
        """
        Copies the notes of the vault you opened last into this device's system index, so the system's assistant can answer from them. \
        The assistant may send parts of them off this device, to Private Cloud Compute.
        """,
        categoryName: "Siri Test")
    static var supportedModes: IntentModes { .foreground }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            let count = try await SiriTrialIndex.replaceEverything()
            return .result(dialog: "Sent \(count) notes to Siri.")
        } catch let failure as SiriTrialNotes.Failure {
            throw SiriTrialError(message: failure.message)
        }
    }
}

/// Takes back everything the test sent.
@available(macOS 27, *)
struct RemoveNotesFromSiriIntent: AppIntent {
    static let title: LocalizedStringResource = "Remove Notes from Siri (Test)"
    static let description = IntentDescription("Deletes every note this test copied into this device's system index.", categoryName: "Siri Test")
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await SiriTrialIndex.removeEverything()
        return .result(dialog: "Removed the notes from Siri.")
    }
}

/// Opens a note Siri answered from, through Graphite's own link.
@available(macOS 27, *)
@AppIntent(schema: .system.open)
struct OpenNoteIntent: OpenIntent {
    static var supportedModes: IntentModes { .foreground }

    var target: NoteEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let link = SiriTrialNotes.openingLink(toNoteIdentifiedBy: target.id) else {
            throw SiriTrialError(message: "Graphite could not open this note.")
        }
        #if os(macOS)
        // To this app by its place: with two copies of Graphite on the Mac, the system would pick one for the scheme.
        _ = try await NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        #else
        await UIApplication.shared.open(link)
        #endif
        return .result()
    }
}
