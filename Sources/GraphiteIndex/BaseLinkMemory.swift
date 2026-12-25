/**
 * File: BaseLinkMemory.swift
 * --------------------------
 * Layer: Index
 * Description: What one run of a base remembers of its lookups: the vault's names, and its links, each once it asked
 *              for enough of them, and the first error a lookup met.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation
import GRDB
import GraphiteCore
import Synchronization

/// The vault's names and links as one run of a base uses them: each taken once, when the run asks for
/// enough of them, and the same until its end. Counted apart: finding the file a link names takes the index a
/// fraction of a millisecond, and the links of the whole vault answer nothing about it. The evaluator may call from any thread.
final class BaseLinkMemory: Sendable {
    struct LoadedLinks: Sendable {
        let resolver: GraphLinkResolver
        /// The notes linking to each file, sorted, as `VaultIndex.backlinkSources` finds them.
        let backlinks: [String: [VaultPath]]

        /// - Parameter resolver: The names of the same transaction.
        init(resolver: GraphLinkResolver, database: Database) throws {
            self.resolver = resolver
            var sourcesByDestination: [String: [VaultPath]] = [:]
            var destinationsByLink: [GraphLinkResolver.FolderLink: [String]] = [:]
            try GraphLinkResolver.readEveryLink(in: database) { source, link in
                let destinations: [String]
                if let knownDestinations = destinationsByLink[link] {
                    destinations = knownDestinations
                } else {
                    destinations = resolver.backlinkDestinations(ofTarget: link.target, from: source, isWiki: link.isWiki)
                    destinationsByLink[link] = destinations
                }
                for destination in destinations { Self.add(source, to: &sourcesByDestination[destination, default: []]) }
            }
            backlinks = sourcesByDestination.mapValues(Self.sortedOnce)
        }

        private static func sortedOnce(_ sources: [VaultPath]) -> [VaultPath] {
            sources.sorted().reduce(into: []) { once, source in add(source, to: &once) }
        }

        /// Adds a note unless it is the last one added: a note's links mostly come together.
        private static func add(_ source: VaultPath, to sources: inout [VaultPath]) {
            if sources.last != source { sources.append(source) }
        }
    }

    private struct State {
        var nameLookupCount = 0
        var backlinkLookupCount = 0
        var readCount = 0
        var names: GraphLinkResolver?
        var backlinks: [String: [VaultPath]]?
        var hasFailedToLoad = false
    }

    private let lookupsBeforeLoadingNames: Int
    private let lookupsBeforeLoadingLinks: Int
    private let state = Mutex(State())

    init(lookupsBeforeLoadingNames: Int, lookupsBeforeLoadingLinks: Int) {
        self.lookupsBeforeLoadingNames = lookupsBeforeLoadingNames
        self.lookupsBeforeLoadingLinks = lookupsBeforeLoadingLinks
    }

    var readCount: Int { state.withLock { state in state.readCount } }

    func countRead() {
        state.withLock { state in state.readCount += 1 }
    }

    /// The vault's names, for one more link to resolve; nil while the index is asked for each.
    func namesAfterLookup(load: () -> GraphLinkResolver?) -> GraphLinkResolver? {
        let shouldLoad = state.withLock { state -> Bool in
            state.nameLookupCount += 1
            return state.names == nil && !state.hasFailedToLoad && state.nameLookupCount > lookupsBeforeLoadingNames
        }
        guard shouldLoad else { return state.withLock { state in state.names } }
        let names = load()
        state.withLock { state in
            state.names = names
            state.hasFailedToLoad = names == nil
        }
        return names
    }

    /// The notes linking to each file, for one more file asked about; nil while the index is asked for each.
    func backlinksAfterLookup(load: () -> LoadedLinks?) -> [String: [VaultPath]]? {
        let shouldLoad = state.withLock { state -> Bool in
            state.backlinkLookupCount += 1
            return state.backlinks == nil && !state.hasFailedToLoad && state.backlinkLookupCount > lookupsBeforeLoadingLinks
        }
        guard shouldLoad else { return state.withLock { state in state.backlinks } }
        let loadedLinks = load()
        state.withLock { state in
            state.backlinks = loadedLinks?.backlinks
            // The links came with the names they were resolved by, which answer the run's other links from here on.
            if state.names == nil { state.names = loadedLinks?.resolver }
            state.hasFailedToLoad = loadedLinks == nil
        }
        return loadedLinks?.backlinks
    }
}

/// The first error of a provider's lookups, shared by every copy of the provider. The
/// evaluator may call the provider from any thread, so the error sits behind a mutex.
final class BaseLookupFailure: Sendable {
    private let storedError = Mutex<(any Error)?>(nil)

    var firstError: (any Error)? { storedError.withLock { error in error } }

    func record(_ error: any Error) {
        storedError.withLock { storedError in
            if storedError == nil { storedError = error }
        }
    }
}
