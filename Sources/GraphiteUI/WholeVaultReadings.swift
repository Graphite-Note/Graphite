/**
 * File: WholeVaultReadings.swift
 * ------------------------------
 * Layer: UI
 * Description: The vault's link graph and the notes its map places, each read once per change of the vault's structure.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// What the graph and the map read of the whole vault, kept until the vault's files, links, tags, aliases or properties
/// change, and where the graph left its nodes.
///
/// An answer is kept with the index it was read from: a vault being left keeps its index until the next one's is open, and
/// a graph asked for meanwhile is the old vault's, whatever the structure version (HUNT-384).
@MainActor
final class WholeVaultReadings {
    /// The index of the vault a window shows, and the reads the graph and the map need of it.
    struct OpenVault {
        let index: ObjectIdentifier
        let readLinkGraph: () async throws -> LinkGraph
        /// Reads the notes the properties named give a place.
        let readPlacedNotes: (_ propertyNames: [String]) async throws -> [PlacedNote]
    }

    /// What the link graph was read from.
    private struct GraphQuestion: Equatable {
        let index: ObjectIdentifier
        let structureVersion: Int
    }

    /// What the placed notes were read from, and the properties that place a note.
    private struct PlacedNotesQuestion: Equatable {
        let index: ObjectIdentifier
        let structureVersion: Int
        let propertyNames: [String]
    }

    /// The vault the window shows now, which may be another one by the time an answer arrives.
    private let openVault: @MainActor () -> OpenVault?
    private var keptGraph = KeptAnswer<GraphQuestion, LinkGraph>()
    private var keptPlacedNotes = KeptAnswer<PlacedNotesQuestion, [PlacedNote]>()
    /// Where the graph view left its nodes, so it opens as it was.
    private(set) var graphPositions: [String: SIMD2<Double>] = [:]

    init(openVault: @escaping @MainActor () -> OpenVault?) {
        self.openVault = openVault
    }

    /// The vault's notes and links at `structureVersion`; nil when the vault was left while they were read.
    func linkGraph(atStructureVersion structureVersion: Int) async throws -> LinkGraph? {
        guard let vault = openVault() else { return nil }
        let question = GraphQuestion(index: vault.index, structureVersion: structureVersion)
        if let graph = keptGraph.answer(to: question) { return graph }
        guard let graph = try await answer(of: vault, readingWith: vault.readLinkGraph) else { return nil }
        keptGraph.keep(graph, for: question)
        return graph
    }

    /// The notes `propertyNames` give a place at `structureVersion`; nil when the vault was left while they were read.
    func placedNotes(propertyNames: [String], atStructureVersion structureVersion: Int) async throws -> [PlacedNote]? {
        guard let vault = openVault() else { return nil }
        let question = PlacedNotesQuestion(index: vault.index, structureVersion: structureVersion, propertyNames: propertyNames)
        if let notes = keptPlacedNotes.answer(to: question) { return notes }
        guard let notes = try await answer(of: vault, readingWith: { try await vault.readPlacedNotes(propertyNames) }) else { return nil }
        keptPlacedNotes.keep(notes, for: question)
        return notes
    }

    func rememberGraphPositions(_ positions: [String: SIMD2<Double>]) {
        graphPositions.merge(positions) { _, newPosition in newPosition }
    }

    /// Another vault opens: nothing read of the one being left is kept.
    func forgetVault() {
        keptGraph.forget()
        keptPlacedNotes.forget()
        graphPositions = [:]
    }

    /// What `read` answers, or nil when its vault was left meanwhile: neither an answer nor a failure of that vault is the
    /// next one's.
    private func answer<Answer: Sendable>(of vault: OpenVault, readingWith read: () async throws -> Answer) async throws -> Answer? {
        do {
            let answer = try await read()
            return openVault()?.index == vault.index ? answer : nil
        } catch {
            guard openVault()?.index == vault.index else { return nil }
            throw error
        }
    }
}
