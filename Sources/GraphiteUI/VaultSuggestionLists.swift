/**
 * File: VaultSuggestionLists.swift
 * --------------------------------
 * Layer: UI
 * Description: The vault's property names, values and tags that typing suggests, read once per change of the index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import GraphiteCore

/// The lists that suggestions are filtered from as each key is typed, each read once for each version of the index:
/// in a vault of 33,000 notes on a Mac, reading a property's values takes about 0.1 s and the tags 10 to 20 ms, a frame or
/// more, while filtering them takes well under one.
///
/// A list whose index changed while it was read is given and not kept, so the next keystroke reads the new one.
@MainActor
final class VaultSuggestionLists {
    /// The index of the window's open vault and its version. The version alone can be the same in the vault a window left,
    /// whose index stays until the next one's is open (HUNT-384).
    struct IndexState: Equatable {
        let index: ObjectIdentifier?
        let version: Int
    }

    /// What property names are kept for: a name comes with its type, which the index does not hold.
    struct NamesState: Equatable {
        let index: IndexState
        let propertyTypesVersion: Int
    }

    /// The reads of the open vault, each nil without one.
    struct Reads {
        /// Every property with its type.
        let propertySummaries: @MainActor () async throws -> [PropertySummary]?
        /// The values of the property named, most used first.
        let propertyValues: @MainActor (_ key: String) async throws -> [PropertyValueCount]?
        /// Every tag, most used first.
        let tagCounts: @MainActor () async throws -> [TagCount]?
    }

    private let currentState: @MainActor () -> NamesState
    private let reads: Reads
    private var keptPropertySummaries = KeptAnswer<NamesState, [PropertySummary]>()
    private var keptPropertyValues = KeptAnswer<IndexState, [String: [PropertyValueCount]]>()
    private var keptTagCounts = KeptAnswer<IndexState, [TagCount]>()

    init(currentState: @escaping @MainActor () -> NamesState, reads: Reads) {
        self.currentState = currentState
        self.reads = reads
    }

    /// The vault's property names with their types.
    func propertySummaries() async -> [PropertySummary] {
        let state = currentState()
        if let summaries = keptPropertySummaries.answer(to: state) { return summaries }
        guard let summaries = try? await reads.propertySummaries() else { return [] } // No answer: no suggestions, nothing kept.
        if currentState() == state { keptPropertySummaries.keep(summaries, for: state) }
        return summaries
    }

    /// A property's values, most used first.
    func propertyValues(of key: String) async -> [PropertyValueCount] {
        let state = currentState().index, foldedKey = key.lowercased()
        if let values = keptPropertyValues.answer(to: state)?[foldedKey] { return values }
        guard let values = try? await reads.propertyValues(key) else { return [] } // No answer: none kept.
        if currentState().index == state { keep(values, ofFoldedKey: foldedKey, for: state) }
        return values
    }

    /// The vault's tags, most used first.
    func tagCounts() async -> [TagCount] {
        let state = currentState().index
        if let tags = keptTagCounts.answer(to: state) { return tags }
        guard let tags = try? await reads.tagCounts() else { return [] } // No answer: none kept.
        if currentState().index == state { keptTagCounts.keep(tags, for: state) }
        return tags
    }

    /// Adds one property's values to those kept for the same version of the index.
    private func keep(_ values: [PropertyValueCount], ofFoldedKey foldedKey: String, for state: IndexState) {
        var valuesByKey = keptPropertyValues.answer(to: state) ?? [:]
        valuesByKey[foldedKey] = values
        keptPropertyValues.keep(valuesByKey, for: state)
    }
}
