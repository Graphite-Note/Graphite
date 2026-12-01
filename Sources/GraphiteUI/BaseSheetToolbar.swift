/**
 * File: BaseSheetToolbar.swift
 * ----------------------------
 * Layer: UI
 * Description: Undo and Done, the two buttons of every small sheet of the phone's base bar: changes are saved as they
 *              are made, so there is nothing to cancel, and Undo puts back the newest one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import SwiftUI

struct BaseSheetToolbar: ToolbarContent {
    let model: BaseDocumentModel
    let controls: BasePhoneControls
    /// Reads the sheet's state again from the base once the undo is saved.
    var afterUndo: @MainActor () -> Void = {}
    let done: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Undo", systemImage: "arrow.uturn.backward") {
                controls.perform { [model] in await model.undoNewestEdit() }
                Task {
                    await controls.finishPendingEdits()
                    afterUndo()
                }
            }
            .disabled(!model.editHistory.canUndo)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Done", action: done)
                .fontWeight(.semibold)
        }
    }
}

/// The base's newest error, shown inside a sheet so a refused change is not hidden behind it.
struct BaseSheetErrorSection: View {
    let model: BaseDocumentModel

    var body: some View {
        if let message = model.actionErrorMessage {
            Section {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
    }
}
#endif
