/**
 * File: SidebarSearch.swift
 * -------------------------
 * Layer: UI
 * Description: The sidebar's search of the open vault: what is typed, the results shown for it, and their further pages.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import Foundation
import Observation
import GraphiteCore
import GraphiteIndex

/// One window's search of its open vault: the query as typed, its results, and where more of them start. It reads the
/// index it is given and changes nothing in the vault; the workspace says which index, and reports what it throws.
@MainActor @Observable
final class SidebarSearch {
    /// What a search was asked for. Results that come back once it changed belong to an older search and are not shown.
    private struct Request: Equatable {
        let query: String
        let sortOrder: SearchSortOrder
    }

    /// The results of one search, and where the page after them starts.
    private struct Findings {
        let results: [SearchResult]
        let continuation: SearchContinuation?
    }

    var query = ""
    var results: [SearchResult] = []
    /// Where more results start; nil when every result is shown.
    private(set) var continuation: SearchContinuation?
    private(set) var isLoadingMore = false
    /// The index's version when the last search that ended was asked for, and how long that search took; the sidebar runs an open
    /// search again by them. No view draws them.
    @ObservationIgnored private(set) var searchedIndexVersion: Int?
    @ObservationIgnored private(set) var lastDuration: Duration = .zero

    @ObservationIgnored private let preferences: GraphitePreferences
    @ObservationIgnored private let clock: any ApplicationClock

    init(preferences: GraphitePreferences, clock: any ApplicationClock) {
        self.preferences = preferences
        self.clock = clock
    }

    /// Why the search as typed cannot run, such as a `/pattern/` that is not a valid
    /// regular expression; nil when it can. The sidebar shows it in place of results.
    var queryProblem: String? {
        guard let invalidPattern = SearchQueryParser.parse(query)?.invalidRegularExpressionPatterns.first else { return nil }
        return "/\(invalidPattern)/ is not a valid regular expression."
    }

    /// Runs the search as typed. `followsChanges` is for the search that runs again unasked because files changed: it reads as many
    /// files as the list shows, so a list scrolled past its first page does not jump, and one that fails leaves the list as it is
    /// and throws nothing, since a message would come back with every save.
    func run(in index: VaultIndex, atIndexVersion indexVersion: Int, followsChanges: Bool = false) async throws {
        let request = currentRequest, startTime = clock.now
        func recordEnd() { searchedIndexVersion = indexVersion; lastDuration = clock.now - startTime }
        // An invalid pattern matches nothing, so excluding it would list every file.
        guard queryProblem == nil else {
            clearResults()
            recordEnd()
            return
        }
        do {
            let findings = try await findings(for: request, in: index, readsAsManyFilesAsShown: followsChanges)
            guard !Task.isCancelled, request == currentRequest else { return }
            show(findings)
            recordEnd()
        } catch is CancellationError {
            // The query changed while this search ran; the next search shows its results.
        } catch {
            recordEnd()
            if !followsChanges { throw error }
        }
    }

    /// Adds the next page of results, as the list scrolls to its end.
    func loadMore(from index: VaultIndex) async throws {
        guard let continuation, !isLoadingMore else { return }
        let request = currentRequest
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await index.search(request.query, sortOrder: request.sortOrder, after: continuation)
            guard request == currentRequest, self.continuation == continuation else { return }
            let shownPaths = Set(results.map(\.path))
            results += page.results.filter { result in !shownPaths.contains(result.path) }
            self.continuation = page.continuation
        } catch is CancellationError {
            // Scrolling away or a new query stopped this page; nothing went wrong.
        }
    }

    /// Empties the search, when another vault opens.
    func clear() {
        query = ""
        clearResults()
    }

    private var currentRequest: Request { Request(query: query, sortOrder: preferences.searchSortOrder) }

    /// The folders `folder:` found, which lead as results of their own, and the first page of files.
    private func findings(for request: Request, in index: VaultIndex, readsAsManyFilesAsShown: Bool) async throws -> Findings {
        let folders = try await index.folderResults(for: request.query)
        var page = try await index.search(request.query, sortOrder: request.sortOrder)
        var files = page.results
        // Counted anew each time: the list may have read its next page meanwhile.
        while readsAsManyFilesAsShown, files.count < shownFileCount, let continuation = page.continuation {
            page = try await index.search(request.query, sortOrder: request.sortOrder, after: continuation)
            files += page.results
        }
        return Findings(results: folders + files, continuation: page.continuation)
    }

    private var shownFileCount: Int { results.count(where: { result in result.kind == .file }) }

    private func show(_ findings: Findings) {
        // Most saves change no result, and then no row is drawn again.
        if results != findings.results { results = findings.results }
        continuation = findings.continuation
    }

    private func clearResults() {
        results = []
        continuation = nil
    }
}

extension WorkspaceModel {
    /// Searches the open vault as typed in the sidebar (`SidebarSearch.run`).
    func search(followsChanges: Bool = false) async {
        guard let index else { return }
        do {
            try await sidebarSearch.run(in: index, atIndexVersion: indexVersion, followsChanges: followsChanges)
        } catch { errorMessage.report(error) }
    }

    /// Adds the next page of the search's results.
    func loadMoreSearchResults() async {
        guard let index else { return }
        do { try await sidebarSearch.loadMore(from: index) } catch { errorMessage.report(error) }
    }
}
