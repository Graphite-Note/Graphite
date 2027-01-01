/**
 * File: CommunityPluginMatches.swift
 * ----------------------------------
 * Layer: UI
 * Description: The plugins the browser of Settings > Community Plugins lists for what is typed in its search field.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
import GraphiteCore

/// The entries of the two lists of plugins that match a search. Obsidian's list has thousands, whose names, authors and
/// descriptions take longer to go through than one frame lasts, so they are searched away from the main actor.
struct CommunityPluginMatches: Equatable, Sendable {
    /// Of Graphite's own list.
    var graphiteEntries: [CommunityPluginDirectoryEntry] = []
    /// Of Obsidian's, without the plugins Graphite's own list already shows.
    var entries: [CommunityPluginDirectoryEntry] = []

    static let maximumEntryCount = 300

    @concurrent static func search(graphiteEntries: [CommunityPluginDirectoryEntry], entries: [CommunityPluginDirectoryEntry],
                                   for query: String) async -> CommunityPluginMatches {
        let graphiteIdentifiers = Set(graphiteEntries.map(\.id))
        let matchingEntries = CommunityPluginDirectoryEntry.search(entries, for: query).lazy.filter { entry in !graphiteIdentifiers.contains(entry.id) }
        return CommunityPluginMatches(graphiteEntries: CommunityPluginDirectoryEntry.search(graphiteEntries, for: query),
                                      entries: Array(matchingEntries.prefix(maximumEntryCount)))
    }
}
