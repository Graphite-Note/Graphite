/**
 * File: BaseColumnsSheet.swift
 * ----------------------------
 * Layer: UI
 * Description: The phone's Columns sheet: what a view shows, dragged into order, hidden with a swipe, renamed with a
 *              tap, with a table's summary under each column and a limit typed as a number. Saved at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

struct BaseColumnsSheet: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [BasePropertyChoice] = []
    /// The columns as shown, changed at once and saved behind, so a drag does not wait for the file.
    @State private var columns: [BasePropertyIdentifier] = []
    @State private var renamedColumn: BasePropertyIdentifier?
    @State private var typedName = ""
    @State private var limitEntry = BaseLimitEntry()
    /// The view the limit is typed for: a click that closes the popover may show another view before the limit is saved.
    @State private var shownView: BaseViewTarget?
    @FocusState private var isLimitFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isTable: Bool { model.selectedView?.type == .table }

    var body: some View {
        NavigationStack {
            List {
                BaseSheetErrorSection(model: model)
                columnsSection
                limitSection
            }
            .modifier(BaseControlPanelChrome(title: isTable ? "Columns" : "Properties", model: model, controls: controls, done: { dismiss() }))
            .alert("Column Name", isPresented: Binding(get: { renamedColumn != nil }, set: { isShown in if !isShown { renamedColumn = nil } })) {
                TextField("Name", text: $typedName)
                Button("Rename") { renameColumn() }
                Button("Cancel", role: .cancel) { renamedColumn = nil }
            } message: {
                Text("Leave it empty to use the property's own name.")
            }
        }
        .task { choices = await vaultChoices.properties() }
        .onAppear(perform: readView)
        .onChange(of: model.selectedView?.visibleProperties) { _, savedColumns in columns = savedColumns ?? [] }
        // Undo or another device changed the limit: the field shows it, and never saves the earlier one again.
        .onChange(of: model.selectedView?.limit) { _, savedLimit in
            if shownView == model.selectedView.map({ view in BaseViewTarget(view) }) { limitEntry.follow(savedLimit) }
        }
        .onChange(of: model.selectedView.map { view in BaseViewTarget(view) }) {
            saveLimit()
            readView()
        }
        .onChange(of: isLimitFocused) { _, isFocused in if !isFocused { saveLimit() } }
        // Done closes a sheet without taking the field's focus first.
        .onDisappear(perform: saveLimit)
    }

    private var columnsSection: some View {
        Section {
            ForEach(columns, id: \.self) { property in columnRow(property) }
                .onMove { positions, destination in changeColumns { order in order.move(fromOffsets: positions, toOffset: destination) } }
                .onDelete { positions in changeColumns { order in if order.count > positions.count { order.remove(atOffsets: positions) } } }
                .deleteDisabled(columns.count < 2)
            NavigationLink {
                BasePropertyPicker(title: "Show", choices: choices, recent: controls.recentProperties, excluded: Set(columns)) { property in
                    controls.noteChosen(property)
                    changeColumns { order in order.append(property) }
                }
            } label: {
                Label("Add Column", systemImage: "plus.circle.fill")
            }
            BaseListExplanation(text: Self.columnsExplanation, place: .row)
        } header: {
            Text(isTable ? "Columns" : "Shown on Each Note")
        } footer: {
            BaseListExplanation(text: Self.columnsExplanation, place: .footer)
        }
    }

    private static var columnsExplanation: String {
        SettingsDevice.current == .mac ? "Drag into order, right-click to hide, click a name to rename it in every view."
            : "Touch and hold to drag into order, swipe to hide, tap a name to rename it in every view."
    }

    private func readView() {
        shownView = model.selectedView.map { view in BaseViewTarget(view) }
        columns = model.selectedView?.visibleProperties ?? []
        limitEntry = BaseLimitEntry(model.selectedView?.limit)
    }

    private func columnRow(_ property: BasePropertyIdentifier) -> some View {
        let choice = choices.choice(of: property)
        let title = model.definition?.displayName(for: property) ?? property.defaultDisplayName
        // At the accessibility text sizes the summary goes under the name: beside it, it broke "status" and "Summary" in two.
        let rowLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return rowLayout {
            Button {
                typedName = model.definition?.displayNames[property] ?? ""
                renamedColumn = property
            } label: {
                Label(title, systemImage: choice?.systemImage ?? "text.alignleft").foregroundStyle(Color.primary)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if isTable { summaryMenu(property, kind: choice?.kind ?? .text) }
        }
        .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
        // The Mac has no swipe: the column's menu hides it.
        .contextMenu {
            Button("Hide", systemImage: "eye.slash") { changeColumns { order in if order.count > 1 { order.removeAll { shown in shown == property } } } }
        }
    }

    /// The summary under the column, as Obsidian computes it.
    private func summaryMenu(_ property: BasePropertyIdentifier, kind: BaseFilterValueKind) -> some View {
        let current = model.selectedView?.summaries[property]
        return Menu {
            Picker("Summary", selection: Binding(get: { current }, set: { summaryName in
                controls.perform { [model] in await model.setSummary(summaryName, of: property) }
            })) {
                Text("No Summary").tag(String?.none)
                ForEach(BaseSortWords.summaryNames(for: kind), id: \.self) { name in Text(BaseSortWords.summaryTitle(name)).tag(String?.some(name)) }
            }
        } label: {
            Text(current.map(BaseSortWords.summaryTitle) ?? "Summary").font(.footnote)
        }
        .accessibilityLabel("Summary of \(property.defaultDisplayName)")
    }

    private var limitSection: some View {
        Section {
            HStack {
                Text("Show at Most")
                TextField("Every Note", text: $limitEntry.text)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
                    .multilineTextAlignment(.trailing)
                    .focused($isLimitFocused)
                    .onSubmit(saveLimit)
            }
            .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
        } footer: {
            Text("A number of notes, or empty to show every note.").explanatoryFooterText()
        }
    }

    private func saveLimit() {
        guard case .save(let limit) = limitEntry.finish() else { return }
        let savedView = shownView
        controls.perform { [model] in
            let isSaved = await model.setLimit(limit, of: savedView)
            // Refused: the field shows the limit the base still has, and typing it again saves it.
            if !isSaved, shownView == savedView { limitEntry.follow(model.targetedView(savedView)?.limit) }
            return isSaved
        }
    }

    private func renameColumn() {
        guard let property = renamedColumn else { return }
        let name = typedName
        renamedColumn = nil
        controls.perform { [model] in await model.setColumnName(name, of: property) }
    }

    private func changeColumns(_ change: (inout [BasePropertyIdentifier]) -> Void) {
        change(&columns)
        let newColumns = columns
        controls.perform { [model] in await model.changeColumns { _ in newColumns } }
    }
}

/// The limit typed in the Columns sheet: text that still shows the limit as saved is never saved again, so leaving the
/// field or closing the sheet after Undo does not bring the undone limit back.
struct BaseLimitEntry: Equatable {
    enum Outcome: Equatable {
        case save(Int?)
        case nothingToSave
    }

    var text: String
    private var savedText: String

    init(_ savedLimit: Int? = nil) {
        text = savedLimit.map(String.init) ?? ""
        savedText = text
    }

    /// Takes over the limit the base has now; what is being typed stays when that is the limit saved last.
    mutating func follow(_ savedLimit: Int?) {
        let entry = BaseLimitEntry(savedLimit)
        if entry.savedText != savedText { self = entry }
    }

    /// Ends the typing: the limit to save, within what a view allows, or nil for every note. Text that is no number goes
    /// back to the saved limit.
    mutating func finish() -> Outcome {
        guard text != savedText else { return .nothingToSave }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            self = BaseLimitEntry()
            return .save(nil)
        }
        guard let number = Int(PropertyNumberText.withPlainDigits(trimmed)) else {
            text = savedText
            return .nothingToSave
        }
        let limit = min(max(number, BaseViewDraft.limitRange.lowerBound), BaseViewDraft.limitRange.upperBound)
        self = BaseLimitEntry(limit)
        return .save(limit)
    }
}
