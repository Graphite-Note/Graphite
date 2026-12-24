/**
 * File: CreateDocumentSheet.swift
 * -------------------------------
 * Layer: UI
 * Description: The sheet that names a new note or folder before it is made.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// Naming a new note, base or canvas. Notebooks have `NewNotebookSheet`.
struct CreateDocumentSheet: View {
    let kind: CreationKind
    /// Where the new file goes, as the sheet describes it.
    let folderDescription: String
    let create: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(kind.untitledName, text: $name)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onSubmit(createIfNamed)
                } footer: {
                    Group {
                        if let problem = nameProblem, !name.isEmpty { Text(problem).foregroundStyle(.red) }
                        else { Text("In “\(folderDescription)”") }
                    }
                    .explanatoryFooterText()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(kind.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: createIfNamed).disabled(nameProblem != nil)
                }
            }
        }
        // The Mac's sheet takes its form's height rather than leaving half of it empty.
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 180)
        #else
        // No minimum width: Slide Over is 320 points wide, and a phone's sheet takes the screen's width.
        .frame(minHeight: 320)
        #endif
        .onAppear { isNameFocused = true }
    }

    /// An empty name is allowed: the file is then called "Untitled", as in Obsidian.
    private var chosenName: String { kind.chosenName(typed: name) }

    private var nameProblem: String? {
        FileNameRules.problem(with: chosenName, isNote: kind == .note)
    }

    private func createIfNamed() {
        guard nameProblem == nil else { return }
        create(chosenName)
        dismiss()
    }
}
