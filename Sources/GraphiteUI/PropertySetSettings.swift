/**
 * File: PropertySetSettings.swift
 * -------------------------------
 * Layer: UI
 * Description: Settings › Properties View: the vault's property sets, made, changed and deleted there.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import SwiftUI
import GraphiteCore

/// The page of the Properties core plugin.
struct PropertiesSettingsPage: View {
    let book: PropertySetBook
    /// The open vault's files; nil while none is open.
    let store: VaultStore?
    let vaultIdentifier: UUID?
    let accentColor: Color
    @State private var editedSet: EditedPropertySet?
    @State private var errorMessage: String?

    private var sets: [PropertySet] { book.sets(in: store) }

    var body: some View {
        Form {
            if store == nil { SettingsNeedAVault(what: "property sets") }
            Section {
                ForEach(sets) { set in row(for: set) }
                Button("New Set…", systemImage: "plus") {
                    editedSet = EditedPropertySet(set: PropertySet(name: "", properties: [PropertySetProperty(name: "")]), replacedName: nil)
                }
            } header: {
                Text("Property Sets")
            } footer: {
                Text("A set is a list of properties you use together, such as status and due for a project. Add Property in a note adds all of a "
                     + "set in one step; the properties the note has already keep their values. Sets are kept in the vault, in "
                     + "\(PropertySetList.configurationPath).")
                    .formFooterAlignment()
            }
        }
        .disabled(store == nil)
        .navigationTitle(CorePlugin.properties.title)
        .task(id: vaultIdentifier) { await book.reload(from: store) }
        .messageAlert($errorMessage)
        .sheet(item: $editedSet) { edited in
            PropertySetEditor(edited: edited, takenNames: sets.map(\.name).filter { name in name != edited.replacedName }) { set in
                await PropertySetBook.problem(changing: store) { store in
                    try await book.save(set, replacing: edited.replacedName, openedAs: edited.set, in: store)
                }
            }
            .tint(accentColor)
        }
    }

    private func row(for set: PropertySet) -> some View {
        HStack {
            Button { editedSet = EditedPropertySet(set: set, replacedName: set.name) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(set.name)
                    Text(set.propertyNamesText).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Changes the set")
            #if os(macOS)
            deleteButton(for: set).labelStyle(.iconOnly).buttonStyle(.borderless).help("Delete")
            #endif
        }
        .contextMenu { deleteButton(for: set) }
        .swipeActions { deleteButton(for: set) }
    }

    private func deleteButton(for set: PropertySet) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) {
            Task { errorMessage = await PropertySetBook.problem(changing: store) { store in try await book.remove(named: set.name, in: store) } }
        }
    }
}

/// The set an editor opens on, and the name it had in the file; nil for a new one.
struct EditedPropertySet: Identifiable {
    let id = UUID()
    let set: PropertySet
    let replacedName: String?
}

/// A set's name and its properties, each with its type and the value a note starts with.
struct PropertySetEditor: View {
    let takenNames: [String]
    /// Answers why the set was not saved; nil once it is, which closes the editor.
    let save: @MainActor (PropertySet) async -> String?
    private let isNew: Bool
    @State private var draft: PropertySet
    @State private var isSaving = false
    @State private var savingProblem: String?
    @Environment(\.dismiss) private var dismiss

    init(edited: EditedPropertySet, takenNames: [String], save: @escaping @MainActor (PropertySet) async -> String?) {
        self.takenNames = takenNames
        self.save = save
        isNew = edited.replacedName == nil
        _draft = State(initialValue: edited.set)
    }

    /// Why the set cannot be saved under its name; nil when it can, or while it has none.
    private var nameProblem: String? {
        let isTaken = takenNames.contains { name in name.caseInsensitiveCompare(draft.tidied.name) == .orderedSame }
        return isTaken ? "Another set has this name." : nil
    }

    private var canSave: Bool { !draft.tidied.name.isEmpty && !draft.tidied.properties.isEmpty && nameProblem == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name, prompt: Text("Name, such as Project"))
                } footer: {
                    if let nameProblem { Text(nameProblem).foregroundStyle(.red).formFooterAlignment() }
                }
                Section {
                    ForEach($draft.properties) { $property in
                        // Read now: once the row is gone, its binding reaches the next row, or past the last one.
                        let removedIdentifier = property.id
                        PropertySetPropertyRow(property: $property) { draft.properties.removeAll { listed in listed.id == removedIdentifier } }
                    }
                    Button("Add Property", systemImage: "plus") { draft.properties.append(PropertySetProperty(name: "")) }
                } header: {
                    Text("Properties")
                } footer: {
                    Text("The starting value is optional; separate the items of a list with commas. A name the vault already uses keeps its type.")
                        .formFooterAlignment()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New Property Set" : "Property Set")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveDraft() }.disabled(!canSave || isSaving)
                }
            }
        }
        .messageAlert($savingProblem)
        .sheetMinimumSize(width: 460, height: 420)
    }

    /// The editor stays open with what was typed while the set is not in the vault.
    private func saveDraft() {
        isSaving = true
        Task {
            savingProblem = await save(draft.tidied)
            isSaving = false
            if savingProblem == nil { dismiss() }
        }
    }
}

/// A property of the set: its name and type in one line, its starting value under them.
private struct PropertySetPropertyRow: View {
    @Binding var property: PropertySetProperty
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Name", text: $property.name, prompt: Text("Name, such as status"))
                    .labelsHidden()
                    .literalTextEntry()
                Picker("Type", selection: $property.type) {
                    ForEach(PropertyType.allCases) { type in Text(type.title).tag(type) }
                }
                .labelsHidden()
                .fixedSize()
                Button("Remove", systemImage: "minus.circle", role: .destructive, action: remove)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .frame(minWidth: GraphiteChrome.minimumTarget, minHeight: GraphiteChrome.minimumTarget)
                    .contentShape(Rectangle())
                    .help("Remove")
            }
            TextField("Starting Value", text: $property.startingValue, prompt: Text("Starting value"))
                .labelsHidden()
                .literalTextEntry()
        }
    }
}
