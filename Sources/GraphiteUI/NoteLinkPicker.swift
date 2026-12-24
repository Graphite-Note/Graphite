/**
 * File: NoteLinkPicker.swift
 * --------------------------
 * Layer: UI
 * Description: The Link to Note sheet: a search field ready to type in, the vault's notes under it, and the note chosen
 *              written as a link into the note being edited. The Opening Note setting chooses its note in the same sheet.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.3
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The notes a search of the Link to Note sheet found, and what the sheet says before there are any.
struct NoteLinkPickerResults: Equatable {
    /// What the notes were searched for; nil until the first search has ended.
    private(set) var searchedQuery: String?
    private(set) var paths: [VaultPath] = []

    /// What stands where the list is empty.
    enum EmptyState: Equatable {
        /// The first search has not ended: nothing is known yet, so nothing is said to be missing.
        case searching
        case noNotes
        case noMatches(query: String)
    }

    /// Nil while there are notes to list. A search under way keeps the last one's answer, with the words it was for.
    var emptyState: EmptyState? {
        guard paths.isEmpty else { return nil }
        guard let searchedQuery else { return .searching }
        return searchedQuery.isEmpty ? .noNotes : .noMatches(query: searchedQuery)
    }

    /// Only a search after the first waits for typing to pause.
    var nextSearchWaitsForTyping: Bool { searchedQuery != nil }

    mutating func show(_ paths: [VaultPath], for query: String) {
        self.paths = paths
        searchedQuery = query
    }
}

struct NoteLinkPicker: View {
    /// A choice that is no note, listed before the notes until something is typed, as Last Opened Note is for the opening note.
    struct OtherChoice {
        let title: String
        let isChosen: Bool
        let choose: () -> Void
    }

    /// The notes a query finds, the best first.
    let search: (String) async throws -> [VaultPath]
    let displayName: (VaultPath) -> String
    let choose: (VaultPath) -> Void
    let reportError: (any Error) -> Void
    var title = "Link to Note"
    /// Nil for a link, which needs a note. With it the sheet opens on its list, the search field without the keyboard.
    var otherChoice: OtherChoice?
    /// The note chosen now, marked in the list.
    var chosenPath: VaultPath?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results = NoteLinkPickerResults()
    @FocusState private var isSearchFieldFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                if let otherChoice, query.isEmpty { row(isChosen: otherChoice.isChosen, choose: otherChoice.choose) { Text(otherChoice.title) } }
                ForEach(results.paths) { path in
                    row(isChosen: path == chosenPath, choose: { choose(path) }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName(path))
                            if !path.parent.rawValue.isEmpty { Text(path.parent.rawValue).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .overlay { emptyState }
            .searchable(text: $query, prompt: "Find a note")
            .searchFocused($isSearchFieldFocused)
            .onAppear { isSearchFieldFocused = otherChoice == nil }
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: query) { await searchNotes() }
        }
        .sheetMinimumSize(width: 340, height: 450)
    }

    private func row(isChosen: Bool, choose: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button {
            // The sheet leaves with the tap; the link is written meanwhile.
            dismiss()
            choose()
        } label: {
            HStack {
                label()
                if isChosen {
                    Spacer(minLength: 8)
                    Image(systemName: "checkmark").accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var emptyState: some View {
        switch results.emptyState {
        case .searching: ProgressView().appearsAfterDelay()
        // The list has the choice that is no note.
        case .noNotes where otherChoice != nil: EmptyView()
        case .noNotes: ContentUnavailableView("No Notes", systemImage: "doc.text", description: Text("This vault has no notes to link to yet."))
        case .noMatches(let searchedQuery): ContentUnavailableView.search(text: searchedQuery)
        case nil: EmptyView()
        }
    }

    private func searchNotes() async {
        let searchedQuery = query
        do {
            if results.nextSearchWaitsForTyping { try await Task.sleep(for: .milliseconds(150)) }
            let paths = try await search(searchedQuery)
            guard !Task.isCancelled else { return }
            results.show(paths, for: searchedQuery)
        } catch is CancellationError {
        } catch { reportError(error) }
    }
}

extension WorkspaceModel {
    /// The sheet that picks a note to link from the note at `notePath`; `insert` gets the finished link, in the vault's link style.
    func noteLinkPicker(for notePath: VaultPath, insert: @escaping (String) -> Void) -> NoteLinkPicker {
        NoteLinkPicker(search: { [weak self] query in
            try await self?.notesToLink(matching: query, from: notePath) ?? []
        }, displayName: { [preferences] path in preferences.displayName(for: path) }, choose: { [weak self] path in
            // Wikilink or Markdown link, and the path format, as the vault's settings ask.
            Task { if let link = await self?.linkText(for: path, in: notePath) { insert(link) } }
        }, reportError: { [weak self] error in self?.errorMessage.report(error) })
    }
}
