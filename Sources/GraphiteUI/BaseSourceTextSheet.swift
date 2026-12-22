/**
 * File: BaseSourceTextSheet.swift
 * -------------------------------
 * Layer: UI
 * Description: A .base file's YAML as text on the phone, for what the pickers do not show. Saved on Done once it reads
 *              as a base, so a typing mistake never breaks the file; the base's Undo puts the previous text back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI

struct BaseSourceTextSheet: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    @Environment(\.dismiss) private var dismiss
    @State private var editing = BaseSourceTextEditing()
    @State private var problem: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                }
                TextEditor(text: $editing.text)
                    .font(.callout.monospaced())
                    .literalTextEditorEntry()
                    .padding(.horizontal, 12)
            }
            .navigationTitle("Base as Text")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: save).fontWeight(.semibold).disabled(isSaving) }
            }
        }
        .interactiveDismissDisabled(editing.hasChanges)
        .onAppear { editing = BaseSourceTextEditing(openedText: model.parsedSourceText) }
        .onChange(of: model.parsedSourceText) { _, currentText in editing.follow(currentText) }
    }

    private func save() {
        guard editing.hasChanges else { return dismiss() }
        isSaving = true
        Task {
            await controls.finishPendingEdits()
            switch editing.finish(currentText: model.parsedSourceText) {
            case .nothingToSave: problem = nil
            case .changedElsewhere: problem = BaseSourceTextEditing.changedElsewhereMessage
            case .save(let newText): problem = await model.replaceSourceText(newText)
            }
            isSaving = false
            if problem == nil { dismiss() }
        }
    }
}

/// The base's whole text while it is edited, with the text it was opened with: a base that changed meanwhile, on another
/// device or by an edit still being saved, is replaced only after the person was told.
struct BaseSourceTextEditing: Equatable {
    enum Step: Equatable {
        case nothingToSave, changedElsewhere
        case save(String)
    }

    static let changedElsewhereMessage = "This base changed while you were editing its text. Done again replaces it with your text; Cancel keeps the change."

    var text: String
    private var openedText: String?

    init(openedText: String? = nil) {
        text = openedText ?? ""
        self.openedText = openedText
    }

    var hasChanges: Bool { text != openedText ?? "" }

    /// Shows the base as it is now while nothing is typed yet: a filter or a column changed just before the sheet opened is
    /// still being saved then, and is no change to ask about.
    mutating func follow(_ currentText: String?) {
        guard let currentText, !hasChanges else { return }
        self = BaseSourceTextEditing(openedText: currentText)
    }

    /// What Done does. After `changedElsewhere` the next one saves, unless the base changed once more.
    mutating func finish(currentText: String?) -> Step {
        guard hasChanges, text != currentText else { return .nothingToSave }
        guard currentText == openedText else {
            openedText = currentText
            return .changedElsewhere
        }
        return .save(text)
    }
}
