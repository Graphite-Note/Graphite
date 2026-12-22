/**
 * File: BaseLinkMemory.swift
 * --------------------------
 * Layer: Index
 * Description: What one run of a base remembers of its lookups: the vault's names and links once it asked for enough
 *              of them, and the first error a lookup met.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore
import Synchronization

/// The vault's names and links as one run of a base uses them: taken once, when the run asks for
/// enough of them, and the same until its end. The evaluator may call from any thread.
final class BaseLinkMemory: Sendable {
    struct LoadedLinks: Sendable {
        let resolver: GraphLinkResolver
        /// The notes linking to each file, sorted, as `VaultIndex.backlinkSources` finds them.
        let backlinks: [String: [VaultPath]]

        init(database: Database) throws {
            let resolver = try GraphLinkResolver(database: database)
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
        var lookupCount = 0
        var readCount = 0
        var loadedLinks: LoadedLinks?
        var hasFailedToLoad = false
    }

    private let lookupsBeforeLoading: Int
    private let state = Mutex(State())

    init(lookupsBeforeLoading: Int) {
        self.lookupsBeforeLoading = lookupsBeforeLoading
    }

    var readCount: Int { state.withLock { state in state.readCount } }

    func countRead() {
        state.withLock { state in state.readCount += 1 }
    }

    func loadedLinksAfterLookup(load: () -> LoadedLinks?) -> LoadedLinks? {
        let shouldLoad = state.withLock { state -> Bool in
            state.lookupCount += 1
            return state.loadedLinks == nil && !state.hasFailedToLoad && state.lookupCount > lookupsBeforeLoading
        }
        guard shouldLoad else { return state.withLock { state in state.loadedLinks } }
        let loadedLinks = load()
        state.withLock { state in
            state.loadedLinks = loadedLinks
            state.hasFailedToLoad = loadedLinks == nil
        }
        return loadedLinks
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
