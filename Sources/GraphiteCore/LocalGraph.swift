/**
 * File: LocalGraph.swift
 * ----------------------
 * Layer: Core
 * Description: A note's local graph, worked out from its direct links first when filtering
 *              cannot break a path, as the whole vault's filter would give it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import Foundation

extension LinkGraph {
    /// A note's local graph. A direct neighbor survives filtering exactly when its node
    /// is visible, because the edge to the visible center stays. Beyond one hop, filtering
    /// can break a path, so those requests still filter before walking the graph.
    public func localGraph(of center: String, filters: GraphFilterOptions, options: LocalGraphOptions) -> LinkGraph {
        guard options.depth == 1, filters.searchText.isEmpty, filters.showsOrphans,
              nodes.contains(where: { node in node.id == center && node.kind == .note }) else {
            return filtered(by: filters).neighborhood(of: center, options: options)
        }
        return directNeighborhood(of: center, options: options).filtered(by: filters)
    }

    /// Preserve the order of the vault's nodes and edges without building two adjacency
    /// dictionaries for every file. Reverse edges count separately when directions differ.
    private func directNeighborhood(of center: String, options: LocalGraphOptions) -> LinkGraph {
        func follows(_ edge: GraphEdge) -> Bool {
            (options.followsOutgoingLinks && edge.source == center) || (options.followsIncomingLinks && edge.target == center)
        }

        var reached: Set<String> = [center]
        for edge in edges where follows(edge) {
            reached.insert(edge.source)
            reached.insert(edge.target)
        }
        let localNodes = nodes.filter { node in reached.contains(node.id) }
        let localEdges = edges.filter { edge in
            if options.showsNeighborLinks { return reached.contains(edge.source) && reached.contains(edge.target) }
            return follows(edge)
        }
        return LinkGraph(nodes: localNodes, edges: localEdges)
    }
}
