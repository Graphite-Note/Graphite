/**
 * File: BaseVaultChoices.swift
 * ----------------------------
 * Layer: UI
 * Description: What a base's pickers offer from the vault: its folders with their note counts, its tags, its
 *              properties with their types, and the values a property takes, read from the index when asked.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation
import GraphiteCore

/// The reads a base's pickers and its first table make, the port this module declares and the index answers
/// (`BaseEmbedding.swift`), so the pickers need not know the index (Docs/solid/rewrite-foundations.md section 3.3 rule 3).
protocol BaseVaultLookup: Sendable {
    /// Every note of the vault, by path.
    func notePaths() async throws -> [VaultPath]
    /// The vault's tags, most used first, at most `limit`.
    func tagChoices(limit: Int) async throws -> [BaseCountedChoice]
    /// The values a property takes, most used first, at most `limit`.
    func valueChoices(of propertyName: String, limit: Int) async throws -> [BaseCountedChoice]
    /// The notes a filter for every view lets through, at most `limit`, read as a query run reads them.
    func records(passing filter: BaseFilter, environment: BaseEvaluationEnvironment, contextPath: VaultPath, limit: Int) async throws -> [BaseFileRecord]
}

/// A folder a new base can show the notes of.
struct BaseFolderChoice: Identifiable, Hashable {
    let path: String
    let noteCount: Int
    var id: String { path }
    var name: String { path.split(separator: "/").last.map(String.init) ?? path }
}

/// A tag or a value a picker offers, with how many notes use it.
struct BaseCountedChoice: Identifiable, Hashable {
    let text: String
    let noteCount: Int
    var id: String { text }
}

/// Reads from the vault what a base's pickers list. Each read is bounded and answers an empty list when the index
/// cannot be read, so a picker shows nothing rather than an error.
struct BaseVaultChoices {
    let folders: @MainActor () async -> [BaseFolderChoice]
    let tags: @MainActor () async -> [BaseCountedChoice]
    let values: @MainActor (_ propertyName: String) async -> [BaseCountedChoice]
    let properties: @MainActor () async -> [BasePropertyChoice]

    static let maximumTagCount = 500
    static let maximumValueCount = 40

    /// The folders holding notes, each counted with the notes inside it at any depth, by path.
    nonisolated static func folders(holdingNotesAt notePaths: [VaultPath]) -> [BaseFolderChoice] {
        var counts: [String: Int] = [:]
        for notePath in notePaths {
            var folder = notePath.parent
            while !folder.rawValue.isEmpty {
                counts[folder.rawValue, default: 0] += 1
                folder = folder.parent
            }
        }
        return counts.map { path, count in BaseFolderChoice(path: path, noteCount: count) }
            .sorted { leftFolder, rightFolder in leftFolder.path.localizedStandardCompare(rightFolder.path) == .orderedAscending }
    }
}

extension BaseDocumentModel {
    /// The vault's folders, tags, properties and values, as this base's pickers list them.
    func vaultChoices(services: BaseNoteServices?) -> BaseVaultChoices {
        let lookup = vaultLookup
        return BaseVaultChoices(
            folders: {
                let notePaths = (try? await lookup.notePaths()) ?? [] // An index that cannot be read: no folder offered.
                return await Task.detached(priority: .userInitiated) { BaseVaultChoices.folders(holdingNotesAt: notePaths) }.value
            },
            tags: { (try? await lookup.tagChoices(limit: BaseVaultChoices.maximumTagCount)) ?? [] }, // No index: no tag.
            values: { propertyName in
                (try? await lookup.valueChoices(of: propertyName, limit: BaseVaultChoices.maximumValueCount)) ?? [] // No index: no value.
            },
            properties: { [weak self] in await self?.propertyChoices(services: services) ?? [] })
    }

    /// The properties the base's pickers offer: the vault's and the base's notes', the file's and the base's formulas.
    func propertyChoices(services: BaseNoteServices?) async -> [BasePropertyChoice] {
        let vaultTypes = await services?.vaultPropertyTypes() ?? [:]
        let types = vaultTypes.merging(declaredTypes) { _, declaredType in declaredType }
        let names = Array(Set(vaultTypes.keys).union(availablePropertyKeys).union(declaredTypes.keys))
        return BasePropertyCatalog.choices(noteNames: names, declaredTypes: types, definition: definition)
    }
}
