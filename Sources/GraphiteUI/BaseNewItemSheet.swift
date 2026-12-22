/**
 * File: BaseNewItemSheet.swift
 * ----------------------------
 * Layer: UI
 * Description: Names the note New in a base view makes, and edits where New makes notes and which template it starts
 *              from.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */

import SwiftUI
import GraphiteCore

/// Where New was asked for: the base's toolbar, or a Kanban column.
struct BaseNewItemRequest: Identifiable {
    let id = UUID()
    /// The column's value, which the note takes; nil from the toolbar.
    let groupKey: BaseCellValue?
    /// The column's title, shown in the sheet.
    let groupTitle: String?
}

/// Where New's form shows: a sheet (the phone, a Kanban column), or a popover under the base's New button (the iPad and
/// the Mac), which has no navigation bar for its buttons on the Mac.
enum BaseNewItemPresentation {
    case sheet, popover
}

/// Names the note New makes, prefilled with "Untitled", and makes it on Create. Stays open with the reason when the
/// note cannot be made.
struct BaseNewItemSheet: View {
    let request: BaseNewItemRequest
    let viewName: String
    /// The folder and properties the note will get, in words; nil shows the sentence instead.
    let preview: (@MainActor () async -> [String])?
    var presentation = BaseNewItemPresentation.sheet
    /// Makes the note and returns nil, or returns why it was not made.
    let create: (_ name: String, _ groupKey: BaseCellValue?) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var previewLines: [String] = []
    @State private var name = BaseNewItemNote.untitledName
    @State private var isCreating = false
    @State private var failureMessage: String?
    @FocusState private var isNameFocused: Bool

    var body: some View {
        Group {
            switch presentation {
            case .sheet: sheetForm
            case .popover: popoverForm
            }
        }
        .interactiveDismissDisabled(isCreating)
        .onAppear {
            // With the note's folder and values shown, the name starts empty, ready to type; left empty, the note is
            // still called Untitled.
            if preview != nil { name = "" }
            isNameFocused = true
        }
        .task { previewLines = await preview?() ?? [] }
    }

    /// The popover's form: the name, where the note goes and the values it gets, and the buttons under them.
    private var popoverForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Note").font(.headline)
            TextField("Name", text: $name, prompt: Text(BaseNewItemNote.untitledName))
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
                .onSubmit(createNote)
            if previewLines.isEmpty {
                if preview == nil { Text(footerText).font(.callout).foregroundStyle(.secondary) }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(previewLines, id: \.self) { line in Text(line).font(.callout).foregroundStyle(.secondary) }
                }
            }
            if let failureMessage { Label(failureMessage, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create", action: createNote).keyboardShortcut(.defaultAction).disabled(isCreating)
            }
        }
        .padding()
        .frame(width: 300)
        .presentationCompactAdaptation(.popover)
    }

    private var sheetForm: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text(BaseNewItemNote.untitledName))
                        .focused($isNameFocused)
                        .onSubmit(createNote)
                } footer: {
                    Group {
                        if preview == nil { Text(footerText) }
                    }
                    .explanatoryFooterText()
                }
                if !previewLines.isEmpty {
                    Section("The Note Gets") {
                        ForEach(previewLines, id: \.self) { line in Text(line).font(.callout) }
                    }
                }
                if let failureMessage {
                    Section { Label(failureMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Note")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Create", action: createNote).disabled(isCreating) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 340, minHeight: 200)
        #endif
    }

    private var footerText: String {
        let place = request.groupTitle.map { title in "the column “\(title)” of “\(viewName)”" } ?? "“\(viewName)”"
        return "The note gets the properties \(place) shows, and opens in a new tab."
    }

    private func createNote() {
        guard !isCreating else { return }
        isCreating = true
        failureMessage = nil
        Task {
            if let message = await create(name, request.groupKey) {
                failureMessage = message
                isCreating = false
            } else {
                dismiss()
            }
        }
    }
}

/// Edits `newItemFolder` and `newItemTemplate`, the keys of a `.base` file Obsidian's New reads.
struct BaseNewItemSettingsSheet: View {
    let folder: String
    let template: String
    /// The vault's folders and notes to choose from on the phone; nil leaves the fields to be typed.
    let choices: BaseNewItemSettingsChoices?
    /// Saves the two values and returns nil, or returns why the base was not saved.
    let save: (_ folder: String, _ template: String) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var editedFolder = ""
    @State private var editedTemplate = ""
    /// The two values the sheet opened with: one left as it was keeps what the base has by the time it is saved.
    @State private var openedFolder = ""
    @State private var openedTemplate = ""
    @State private var isSaving = false
    @State private var failureMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                folderSection
                Section {
                    TextField("Template", text: $editedTemplate, prompt: Text("None"))
                        .literalTextEntry()
                    if let choices { BaseNewItemTemplateChoiceLink(choices: choices, template: $editedTemplate) }
                } header: {
                    Text("New Item Template File")
                } footer: {
                    Text("A note whose properties and text each new note starts from, as a path such as Templates/Assignment.md.").explanatoryFooterText()
                }
                if let failureMessage {
                    Section { Label(failureMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(choices == nil ? "New Note Settings" : "Where New Notes Go")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: saveSettings).disabled(isSaving) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
        .interactiveDismissDisabled(isSaving)
        .onAppear {
            editedFolder = folder
            editedTemplate = template
            openedFolder = folder
            openedTemplate = template
        }
    }

    private var folderSection: some View {
        Section {
            TextField("Folder", text: $editedFolder, prompt: Text("From the view's filters"))
                .literalTextEntry()
            if let choices { BaseNewItemFolderChoiceLink(choices: choices, folder: $editedFolder) }
        } header: {
            Text("New Item Folder")
        } footer: {
            Group {
                Text("Where New makes its notes, as a path from the vault's folder. "
                     + "Empty uses the folder the view's filters name, then the vault's location for new notes.")
            }
            .explanatoryFooterText()
        }
    }

    private func saveSettings() {
        let newFolder = editedFolder == openedFolder ? folder : editedFolder
        let newTemplate = editedTemplate == openedTemplate ? template : editedTemplate
        guard newFolder != folder || newTemplate != template else { dismiss(); return }
        isSaving = true
        failureMessage = nil
        Task {
            if let message = await save(newFolder, newTemplate) {
                failureMessage = message
                isSaving = false
            } else {
                dismiss()
            }
        }
    }
}
