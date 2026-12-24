/**
 * File: BaseSortAndGroupSheets.swift
 * ----------------------------------
 * Layer: UI
 * Description: The phone's Sort and Group sheets: sorts in the order they apply, dragged to reorder, with their
 *              direction in words, and the property a view groups by. Each change is saved at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import GraphiteCore

struct BaseSortSheet: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [BasePropertyChoice] = []
    /// The sorts as shown, changed at once and saved behind, so a drag does not wait for the file.
    @State private var sortKeys: [BaseSortKey] = []

    var body: some View {
        NavigationStack {
            List {
                BaseSheetErrorSection(model: model)
                Section {
                    ForEach(Array(sortKeys.enumerated()), id: \.element.property) { position, sortKey in
                        sortRow(sortKey, at: position)
                    }
                    .onMove { positions, destination in changeSort { keys in keys.move(fromOffsets: positions, toOffset: destination) } }
                    .onDelete { positions in changeSort { keys in keys.remove(atOffsets: positions) } }
                    NavigationLink {
                        BasePropertyPicker(title: "Sort By", choices: choices, recent: controls.recentProperties,
                                           excluded: Set(sortKeys.map(\.property))) { property in
                            controls.noteChosen(property)
                            changeSort { keys in keys.append(BaseSortKey(property: property, direction: .ascending)) }
                        }
                    } label: {
                        Label("Add Sort", systemImage: "plus.circle.fill")
                    }
                    BaseListExplanation(text: sortExplanation, place: .row)
                } footer: {
                    BaseListExplanation(text: sortExplanation, place: .footer)
                }
                headerSortSection
            }
            .modifier(BaseControlPanelChrome(title: "Sort", model: model, controls: controls, done: { dismiss() }))
        }
        .task { choices = await vaultChoices.properties() }
        .onAppear { sortKeys = model.selectedView?.sort ?? [] }
        .onChange(of: model.selectedView?.sort) { _, savedKeys in sortKeys = savedKeys ?? [] }
    }

    private var sortExplanation: String {
        let isMac = SettingsDevice.current == .mac
        guard sortKeys.count > 1 else { return (isMac ? "Clicking" : "Tapping") + " a column's title also sorts the table for a while." }
        return "Notes are sorted by the first, then by the next where the first is the same. " + (isMac ? "Drag to reorder." : "Touch and hold to reorder.")
    }

    /// Shown while a column's title sorts the table instead of the view's own sort.
    @ViewBuilder private var headerSortSection: some View {
        if model.sortOverride != nil {
            Section {
                Button("Keep the Column's Sort", systemImage: "pin") { controls.perform { [model] in await model.saveSortToView(); return true } }
                Button("Return to This Sort", systemImage: "arrow.uturn.backward") { Task { await model.resetSort() } }
            } footer: {
                Text("The table is sorted by a column's title right now.").explanatoryFooterText()
            }
        }
    }

    private func sortRow(_ sortKey: BaseSortKey, at position: Int) -> some View {
        let choice = choices.choice(of: sortKey.property)
        let kind = choice?.kind ?? .text
        return HStack(spacing: 12) {
            Label(choice?.title ?? sortKey.property.defaultDisplayName, systemImage: choice?.systemImage ?? "text.alignleft")
            Spacer(minLength: 8)
            Picker("Order", selection: Binding(get: { sortKey.direction }, set: { direction in
                changeSort { keys in if keys.indices.contains(position) { keys[position].direction = direction } }
            })) {
                Text(BaseSortWords.title(.ascending, kind: kind)).tag(BaseSortDirection.ascending)
                Text(BaseSortWords.title(.descending, kind: kind)).tag(BaseSortDirection.descending)
            }
            .labelsHidden()
            .fixedSize()
        }
        .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
        // The Mac has no swipe: the sort's menu removes it.
        .contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { changeSort { keys in keys.remove(at: position) } } }
    }

    private func changeSort(_ change: (inout [BaseSortKey]) -> Void) {
        change(&sortKeys)
        let newKeys = sortKeys
        controls.perform { [model] in await model.changeSort { _ in newKeys } }
    }
}

struct BaseGroupSheet: View {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [BasePropertyChoice] = []

    var body: some View {
        let groupBy = model.selectedView?.groupBy
        NavigationStack {
            Form {
                BaseSheetErrorSection(model: model)
                Section {
                    NavigationLink {
                        BasePropertyPicker(title: "Group By", choices: choices, recent: controls.recentProperties, selected: groupBy?.property) { property in
                            controls.noteChosen(property)
                            setGrouping(BaseSortKey(property: property, direction: groupBy?.direction ?? .ascending))
                        }
                    } label: {
                        LabeledContent("Group By", value: groupBy.map { key in title(of: key.property) } ?? "Nothing")
                    }
                    if groupBy != nil {
                        Button("Stop Grouping", systemImage: "xmark.circle", role: .destructive) { setGrouping(nil) }
                    }
                } footer: {
                    Text("Notes with the same value are shown together, under that value. A board's columns are its groups.").explanatoryFooterText()
                }
                if let groupBy {
                    Section("Order of the Groups") {
                        let kind = choices.choice(of: groupBy.property)?.kind ?? .text
                        Picker("Order", selection: Binding(get: { groupBy.direction }, set: { direction in
                            setGrouping(BaseSortKey(property: groupBy.property, direction: direction))
                        })) {
                            Text(BaseSortWords.title(.ascending, kind: kind)).tag(BaseSortDirection.ascending)
                            Text(BaseSortWords.title(.descending, kind: kind)).tag(BaseSortDirection.descending)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .modifier(BaseControlPanelChrome(title: "Group", model: model, controls: controls, done: { dismiss() }))
        }
        .task { choices = await vaultChoices.properties() }
    }

    private func title(of property: BasePropertyIdentifier) -> String {
        choices.choice(of: property)?.title ?? property.defaultDisplayName
    }

    private func setGrouping(_ groupBy: BaseSortKey?) {
        controls.perform { [model] in await model.setGrouping(groupBy) }
    }
}
