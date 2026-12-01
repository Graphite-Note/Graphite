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

#if os(iOS)
import SwiftUI

struct BaseSourceTextSheet: View {
    let model: BaseDocumentModel
    let controls: BasePhoneControls
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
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
                TextEditor(text: $text)
                    .font(.callout.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
            }
            .navigationTitle("Base as Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: save).fontWeight(.semibold).disabled(isSaving) }
            }
        }
        .interactiveDismissDisabled(text != model.parsedSourceText && !text.isEmpty)
        .onAppear { text = model.parsedSourceText ?? "" }
    }

    private func save() {
        guard text != model.parsedSourceText else { return dismiss() }
        isSaving = true
        let newText = text
        Task {
            await controls.finishPendingEdits()
            problem = await model.replaceSourceText(newText)
            isSaving = false
            if problem == nil { dismiss() }
        }
    }
}
#endif
