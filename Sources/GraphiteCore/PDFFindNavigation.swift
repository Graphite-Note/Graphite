/**
 * File: PDFFindNavigation.swift
 * -----------------------------
 * Layer: Core
 * Description: Which match of a search in a PDF is shown, as plain values: the first one on or after the page in
 *              view while matches are still being found, and the next or previous one, wrapping at both ends.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/11/2026
 */

/// Which way Find Next and Find Previous move through a PDF's matches.
public enum PDFFindDirection: Hashable, Sendable {
    case forward, backward
}

/// Which match of a search in a PDF is shown. Matches are numbered in the order they are
/// found, which is the order of the pages and of the text on each page.
public enum PDFFindNavigation {
    /// The match shown first: the first one on or after the page in view, as Preview shows it.
    /// While the search is still running, nil until such a match is found, so a match before
    /// that page is not shown only to be replaced moments later. Once the search is complete,
    /// the first match of the document when none comes after the page in view.
    public static func firstMatchIndex(matchPageIndexes: [Int], startingPageIndex: Int, isSearchComplete: Bool) -> Int? {
        if let index = matchPageIndexes.firstIndex(where: { pageIndex in showsMatchAsFound(onPageIndex: pageIndex, startingPageIndex: startingPageIndex) }) {
            return index
        }
        return isSearchComplete && !matchPageIndexes.isEmpty ? 0 : nil
    }

    /// Whether a match just found is shown at once while no match is shown yet: matches come in
    /// page order, so the first one on or after the page in view is the one `firstMatchIndex` picks.
    public static func showsMatchAsFound(onPageIndex pageIndex: Int, startingPageIndex: Int) -> Bool {
        pageIndex >= startingPageIndex
    }

    /// The match after or before `currentIndex`, wrapping past the last match to the first and
    /// past the first to the last. With no match shown yet, forward starts at the first match
    /// and backward at the last. Nil when there is no match.
    public static func matchIndex(after currentIndex: Int?, moving direction: PDFFindDirection, matchCount: Int) -> Int? {
        guard matchCount > 0 else { return nil }
        guard let currentIndex, currentIndex >= 0, currentIndex < matchCount else {
            switch direction {
            case .forward: return 0
            case .backward: return matchCount - 1
            }
        }
        switch direction {
        case .forward: return (currentIndex + 1) % matchCount
        case .backward: return (currentIndex - 1 + matchCount) % matchCount
        }
    }
}
