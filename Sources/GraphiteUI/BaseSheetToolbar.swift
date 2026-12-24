/**
 * File: BaseSheetToolbar.swift
 * ----------------------------
 * Layer: UI
 * Description: Undo and Done, the two buttons of every piece of the base bar (a sheet on the phone, a popover on the
 *              iPad and the Mac): changes are saved as they are made, so there is nothing to cancel, and Undo puts back
 *              the newest one. The Mac's popover shows no navigation bar, so there they stand in a header of its own.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI

struct BaseSheetToolbar: ToolbarContent {
    let model: BaseDocumentModel
    let controls: BaseControls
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

/// The frame of one piece of the base bar: on the iPhone and the iPad a navigation bar with Undo and Done, on the Mac,
/// whose popovers show no navigation bar, a header with the title and Undo (a click outside closes the popover).
struct BaseControlPanelChrome: ViewModifier {
    /// A finger's row on the iPhone and the iPad; the Mac's pointer needs less, as its own lists have.
    #if os(macOS)
    static let rowMinimumHeight: CGFloat = 28
    #else
    static let rowMinimumHeight: CGFloat = 44
    #endif

    let title: String
    let model: BaseDocumentModel
    let controls: BaseControls
    var afterUndo: @MainActor () -> Void = {}
    let done: () -> Void

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .formStyle(.grouped) // The Mac's own, two columns, is wider than the popover and was cut off at both its sides.
            .navigationTitle(title)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Button("Undo", systemImage: "arrow.uturn.backward") { undo() }
                        .disabled(!model.editHistory.canUndo)
                        .help("Undo the newest change to this base")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.bar)
            }
        #else
        content
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar { BaseSheetToolbar(model: model, controls: controls, afterUndo: afterUndo, done: done) }
        #endif
    }

    private func undo() {
        controls.perform { [model] in await model.undoNewestEdit() }
        Task {
            await controls.finishPendingEdits()
            afterUndo()
        }
    }
}

/// The explanation under the rows of a list in a piece of the base bar: the section's footer on the iPhone and the iPad, a
/// row on the Mac, whose lists cut a footer to one line.
struct BaseListExplanation: View {
    enum Place { case row, footer }

    let text: String
    let place: Place

    var body: some View {
        if (SettingsDevice.current == .mac) == (place == .row) {
            Text(text)
                .explanatoryFooterText()
                #if os(macOS)
                .font(.callout)
                .foregroundStyle(GraphiteChrome.explanatoryText)
                .listRowSeparator(.hidden)
                #endif
        }
    }
}

/// A page a piece of the base bar goes on to (a property picker, a condition): on the Mac, whose popovers show no
/// navigation bar, a header with Back and the page's title; elsewhere the navigation bar's.
struct BaseControlPage: ViewModifier {
    let title: String
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .formStyle(.grouped) // The Mac's own, two columns, is wider than the popover and was cut off at both its sides.
            .navigationTitle(title)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Button("Back", systemImage: "chevron.backward") { dismiss() }
                    Text(title).font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.bar)
            }
        #else
        content
            .navigationTitle(title)
            .inlineNavigationTitle()
        #endif
    }
}

extension View {
    /// The phone's and the iPad's small title of a sheet's page; the Mac has no such bar.
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
