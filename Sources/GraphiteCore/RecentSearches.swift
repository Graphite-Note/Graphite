/**
 * File: RecentSearches.swift
 * --------------------------
 * Layer: Core
 * Description: The searches a vault's search field ran last, newest first, for the list it shows before anything is typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

/// The searches the search field ran last in a vault: most recent first, each once, at most `maximumCount`.
public struct RecentSearches: Equatable, Sendable {
    public private(set) var queries: [String]
    public static let maximumCount = 8

    public init(queries: [String] = []) {
        self.queries = []
        for query in queries { appendIfNew(query) }
    }

    /// Puts `query` first, as typed but with its edges trimmed. A query that is only spaces is not a search, and one in the
    /// list already moves up instead of repeating (compared without regard to capitals).
    public mutating func record(_ query: String) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return }
        queries.removeAll { existing in existing.caseInsensitiveCompare(trimmedQuery) == .orderedSame }
        queries.insert(trimmedQuery, at: 0)
        if queries.count > Self.maximumCount { queries.removeLast(queries.count - Self.maximumCount) }
    }

    public mutating func remove(_ query: String) {
        queries.removeAll { existing in existing == query }
    }

    public mutating func removeAll() { queries = [] }

    private mutating func appendIfNew(_ query: String) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, queries.count < Self.maximumCount,
              !queries.contains(where: { existing in existing.caseInsensitiveCompare(trimmedQuery) == .orderedSame }) else { return }
        queries.append(trimmedQuery)
    }
}
