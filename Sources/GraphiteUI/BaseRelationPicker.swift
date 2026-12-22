/**
 * File: BaseRelationPicker.swift
 * ------------------------------
 * Layer: UI
 * Description: Chooses the notes a relation property of a base's row links to: the linked notes, removable, and the
 *              notes the vault offers, found as they are typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the relation picker reads and writes for one row's property (`BaseDocumentModel`, `BaseNoteServices`).
struct BaseRelationEditing {
    /// Whether the property is a relation, so the sheet opens on the picker.
    let isRelation: @MainActor () async -> Bool
    /// The notes the property links to now, as the note writes them.
    let currentChoices: @MainActor () async -> [BaseRelationChoice]
    /// The notes that items typed in the property's field link to.
    var choicesForItems: @MainActor (_ writtenItems: [String]) async -> [BaseRelationChoice] = { writtenItems in
        writtenItems.map { item in BaseRelationChoice(writtenItem: item, path: nil) }
    }
    /// The notes the picker offers for the typed text.
    let candidates: @MainActor (_ query: String) async -> [BaseRelationCandidate]
    /// The link target naming a newly chosen note from the row's note, in the vault's link format, without brackets.
    let linkTarget: @MainActor (_ path: VaultPath) async -> String
    /// One link or a list.
    let shape: BaseRelationShape
}

/// The picker's state: the chosen notes, in order, and the notes offered for the query.
@MainActor @Observable
final class BaseRelationPickerState {
    private(set) var choices: [BaseRelationChoice] = []
    private(set) var candidates: [BaseRelationCandidate] = []
    private(set) var hasLoadedChoices = false
    /// The choices as loaded, so Save writes nothing when they did not change.
    private(set) var loadedChoices: [BaseRelationChoice] = []
    /// The query the shown candidates were found for; an answer for an older one is dropped.
    private var candidatesQuery: String?
    /// The field's text, and the chosen items, when the picker last gave way to the field or the field to the picker.
    private var sharedFieldText: String?
    private var sharedItems: [String]?

    var hasChanges: Bool { choices != loadedChoices }
    var writtenItems: [String] { choices.map(\.writtenItem) }

    func loadChoices(_ editing: BaseRelationEditing) async {
        guard !hasLoadedChoices else { return }
        let loaded = await editing.currentChoices()
        // Read for a choice meanwhile, or left before every link was looked up.
        guard !hasLoadedChoices, !Task.isCancelled else { return }
        choices = loaded
        loadedChoices = loaded
        hasLoadedChoices = true
    }

    /// The chosen notes as the text of the property's field; nil while they are the ones the field already shows.
    func fieldText() -> String? {
        guard hasLoadedChoices, writtenItems != sharedItems ?? loadedChoices.map(\.writtenItem) else { return nil }
        let text = writtenItems.joined(separator: "\n")
        sharedFieldText = text
        sharedItems = writtenItems
        return text
    }

    /// Takes over what was typed in the property's field, in a list one item per line. `loadedText` is what the field opened with.
    func takeFieldText(_ text: String, isList: Bool, loadedText: String, editing: BaseRelationEditing) async {
        await loadChoices(editing)
        guard text != sharedFieldText ?? loadedText else { return }
        let items = isList ? text.split(whereSeparator: \.isNewline).map { line in line.trimmingCharacters(in: .whitespaces) } : [text]
        choices = await editing.choicesForItems(items)
        sharedFieldText = text
        sharedItems = writtenItems
    }

    func findCandidates(_ query: String, editing: BaseRelationEditing) async {
        candidatesQuery = query
        let found = await editing.candidates(query)
        guard candidatesQuery == query else { return }
        candidates = found
    }

    func isChosen(_ candidate: BaseRelationCandidate) -> Bool {
        choices.contains { choice in choice.path == candidate.path }
    }

    /// Chooses the note, or removes it when it is chosen. A single relation keeps only the newest choice.
    func toggle(_ candidate: BaseRelationCandidate, editing: BaseRelationEditing) async {
        // The note's own links are read first: they would replace a choice made before.
        await loadChoices(editing)
        if isChosen(candidate) {
            choices.removeAll { choice in choice.path == candidate.path }
            return
        }
        let target = await editing.linkTarget(candidate.path)
        guard !isChosen(candidate) else { return } // By a second click while the link was made.
        let choice = BaseRelationChoice(writtenItem: BaseRelation.writtenItem(target: target, of: candidate.path), path: candidate.path)
        if editing.shape == .single { choices = [choice] } else { choices.append(choice) }
    }

    func remove(_ choice: BaseRelationChoice) {
        choices.removeAll { chosen in chosen.id == choice.id }
    }
}

/// The chosen notes with their remove buttons, a search field, and the offered notes with a checkmark on the chosen.
struct BaseRelationPicker: View {
    let editing: BaseRelationEditing
    @Bindable var state: BaseRelationPickerState
    @State private var query = ""
    @State private var repeatedClick = RepeatedClick()

    var body: some View {
        Section {
            if state.choices.isEmpty {
                Text(state.hasLoadedChoices ? "No linked notes" : "Reading the note…").foregroundStyle(.secondary)
            }
            ForEach(state.choices) { choice in
                HStack(spacing: 8) {
                    Label(choice.title, systemImage: choice.path == nil ? "questionmark.square.dashed" : "doc.text")
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Remove \(choice.title)", systemImage: "minus.circle.fill") {
                        if !repeatedClick.takesPress() { state.remove(choice) }
                    }
                        .help("Remove \(choice.title)")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.red)
                        .buttonStyle(.borderless)
                }
            }
        } header: {
            Text(editing.shape == .single ? "Linked Note" : "Linked Notes")
        }
        Section {
            TextField("Search Notes", text: $query)
                .literalTextEntry()
            ForEach(state.candidates) { candidate in
                // A double click chooses the note once: its second click would remove it again, or choose the note that
                // moved into its place as the chosen one was listed above.
                Button { if !repeatedClick.takesPress() { Task { await state.toggle(candidate, editing: editing) } } } label: {
                    candidateRow(candidate)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(state.isChosen(candidate) ? .isSelected : [])
            }
        } header: {
            Text("Notes")
        } footer: {
            Text("Notes this property already links to come first, then the other notes of their folders. Type to find any note.").explanatoryFooterText()
        }
        .task(id: query) { await state.findCandidates(query, editing: editing) }
        .task { await state.loadChoices(editing) }
    }

    private func candidateRow(_ candidate: BaseRelationCandidate) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.title).foregroundStyle(.primary).lineLimit(1)
                if !candidate.folder.isEmpty { Text(candidate.folder).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if state.isChosen(candidate) { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
    }
}
