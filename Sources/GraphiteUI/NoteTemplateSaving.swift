/**
 * File: NoteTemplateSaving.swift
 * ------------------------------
 * Layer: UI
 * Description: Save as Template… in a note's File menu: the note in front, named and put in a group, kept as a note
 *              template in the Templates folder; and the window's New Note from Template.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// Starts saving the note in front as a note template. Like `TemplatePickerAction`, any two values are equal, so views that
/// read it do not update needlessly.
struct SaveNoteAsTemplateAction: Equatable {
    let start: () -> Void
    static func == (leftAction: SaveNoteAsTemplateAction, rightAction: SaveNoteAsTemplateAction) -> Bool { true }
}

extension EnvironmentValues {
    /// Nil where Templates is off or no window can save templates.
    @Entry var saveNoteAsTemplate: SaveNoteAsTemplateAction? = nil
}

/// A note on its way to the Templates folder, while its name and group are chosen: its text as it was when asked.
struct NoteTemplateSaveRequest: Identifiable {
    let id = UUID()
    let text: String
    let suggestedName: String
}

extension WorkspaceModel {
    /// Asks for the name and the group of the note in front as a template, with what is still being typed in a table's cell
    /// or a property's field.
    func startSavingNoteAsTemplate() {
        guard let session = markdownSession else { return }
        session.takeInEverythingTyped()
        noteTemplateSaveRequest = NoteTemplateSaveRequest(text: session.text, suggestedName: session.path.stem)
    }
}

/// File › Save as Template… in a note's More menu; nothing where Templates is off.
struct NoteSaveAsTemplateButton: View {
    @Environment(\.saveNoteAsTemplate) private var saveNoteAsTemplate

    var body: some View {
        if let saveNoteAsTemplate {
            Button("Save as Template…", menuSymbol: "doc.badge.plus", action: saveNoteAsTemplate.start)
        }
    }
}

/// Names the note template and chooses its group, then keeps it in the Templates folder.
struct NoteTemplateSaveSheet: View {
    let request: NoteTemplateSaveRequest
    let model: TemplateLibraryModel
    /// Called with where the template went, once it is kept.
    let saved: (VaultPath) -> Void
    @State private var name: String
    @State private var group = ""
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(request: NoteTemplateSaveRequest, model: TemplateLibraryModel, saved: @escaping (VaultPath) -> Void) {
        self.request = request
        self.model = model
        self.saved = saved
        _name = State(initialValue: request.suggestedName)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameProblem: String? { FileNameRules.problem(with: trimmedName, isNote: true) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .accessibilityLabel("Template name")
                    TemplateGroupPicker(kind: .note, model: model, group: $group)
                } footer: {
                    Text(nameProblem ?? "Saved as a note in the vault's Templates folder, where Insert Template and New Note from Template "
                         + "find it. A group is a folder there.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Save as Template")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(nameProblem != nil || isSaving) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 260)
        #endif
        .modifier(TemplateLibraryAlerts(model: model, problem: .constant(nil)))
    }

    private func save() {
        isSaving = true
        Task {
            if let savedPath = await model.save(Data(request.text.utf8), as: .note, group: group, named: trimmedName) {
                saved(savedPath)
                dismiss()
            }
            isSaving = false
        }
    }
}

/// The window's sheet that saves the note in front as a template, and the template list New Note from Template opens
/// when a New menu asks for it (`WorkspaceModel.requestNewNoteFromTemplate`).
struct NoteTemplatePresentation: ViewModifier {
    let model: TemplateLibraryModel
    @Binding var saveRequest: NoteTemplateSaveRequest?
    let accentColor: Color
    /// `WorkspaceModel.newNoteFromTemplateRequestCount`, read here so that a request updates only this modifier.
    let newNoteFromTemplateRequestCount: () -> Int
    /// Called once a template is kept: the first one of a vault names its Templates folder in Obsidian's settings.
    let templateSaved: () -> Void
    let showNewNoteTemplatePicker: () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $saveRequest) { request in
                NoteTemplateSaveSheet(request: request, model: model) { _ in templateSaved() }
                    .tint(accentColor)
            }
            .onChange(of: newNoteFromTemplateRequestCount()) { showNewNoteTemplatePicker() }
    }
}
