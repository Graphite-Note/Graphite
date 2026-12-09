/**
 * File: BaseNewItemSettingsChoices.swift
 * --------------------------------------
 * Layer: UI
 * Description: On the phone, where New makes its notes and the template it starts from are chosen from the vault's
 *              own folders and notes instead of typed as paths.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore

/// The vault's folders and its notes found by name, for New's settings.
struct BaseNewItemSettingsChoices {
    let folders: @MainActor () async -> [BaseFolderChoice]
    /// The notes a search finds, as the quick switcher finds them; nil when the vault cannot search.
    let notes: (@MainActor (_ query: String, _ limit: Int) async -> [VaultPath])?

    static let maximumTemplateResults = 30
}

/// "Choose a Folder": the vault's folders with their note counts.
struct BaseNewItemFolderChoiceLink: View {
    let choices: BaseNewItemSettingsChoices
    @Binding var folder: String
    @State private var folders: [BaseFolderChoice] = []
    @State private var searchText = ""

    var body: some View {
        NavigationLink("Choose a Folder") {
            List {
                Button("From the View's Filters") { folder = "" }
                ForEach(folders.filter(matches)) { choice in
                    Button {
                        folder = choice.path
                    } label: {
                        HStack {
                            Label(choice.path, systemImage: "folder").foregroundStyle(Color.primary)
                            Spacer()
                            if choice.path == folder { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .frame(minHeight: GraphiteChrome.minimumTarget)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Find a folder")
            .navigationTitle("Folder")
            .task { folders = await choices.folders() }
        }
    }

    private func matches(_ choice: BaseFolderChoice) -> Bool {
        searchText.isEmpty || choice.path.range(of: searchText, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

/// "Choose a Template": the vault's notes found by name.
struct BaseNewItemTemplateChoiceLink: View {
    let choices: BaseNewItemSettingsChoices
    @Binding var template: String
    @State private var notes: [VaultPath] = []
    @State private var searchText = ""

    var body: some View {
        if let findNotes = choices.notes {
            NavigationLink("Choose a Template") {
                List {
                    Button("No Template") { template = "" }
                    ForEach(notes, id: \.self) { note in
                        Button {
                            template = note.rawValue
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(note.stem).foregroundStyle(Color.primary)
                                    Text(note.parent.rawValue).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if note.rawValue == template { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                            .frame(minHeight: GraphiteChrome.minimumTarget)
                        }
                    }
                }
                .searchable(text: $searchText, prompt: "Find a note")
                .navigationTitle("Template")
                .task(id: searchText) {
                    notes = await findNotes(searchText.isEmpty ? "template" : searchText, BaseNewItemSettingsChoices.maximumTemplateResults)
                }
            }
        }
    }
}
