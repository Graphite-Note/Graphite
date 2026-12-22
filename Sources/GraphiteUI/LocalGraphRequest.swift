/**
 * File: LocalGraphRequest.swift
 * -----------------------------
 * Layer: UI
 * Description: What the local graph panel asks of the vault's graph (note, filters, depth and
 *              vault version), worked out away from the main actor.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import GraphiteCore

/// The sidebar can change notes or filters while the graph is being read. Only an
/// answer matching every input, including the vault and its structure version, is kept.
struct LocalGraphRequest: Equatable, Sendable {
    let structure: VaultStructureKey
    let center: String
    let filters: GraphFilterOptions
    let options: LocalGraphOptions

    @concurrent
    func neighborhood(in graph: LinkGraph) async -> LinkGraph {
        graph.localGraph(of: center, filters: filters, options: options)
    }

    /// What the answer shows, whichever version of the vault's files it was read from.
    var subject: GraphCanvasSubject {
        GraphCanvasSubject(vaultIdentifier: structure.vaultIdentifier, filters: filters, center: center, localOptions: options)
    }

    /// Whether the answer to this request may stay on screen while `newer` is worked out:
    /// another note, filter or version of the same vault may, another vault's graph never does.
    func canStandIn(for newer: LocalGraphRequest) -> Bool {
        structure.vaultIdentifier == newer.structure.vaultIdentifier
    }
}
