/**
 * File: BasePropertyPicker.swift
 * ------------------------------
 * Layer: UI
 * Description: The list a base's sheets push to choose a property: a search field, the properties chosen lately, then
 *              the notes', the file's and the formulas', each with its name and its type's icon.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if os(iOS)
import SwiftUI
import GraphiteCore

struct BasePropertyPicker: View {
    let title: String
    let choices: [BasePropertyChoice]
    let recent: [BasePropertyIdentifier]
    var excluded: Set<BasePropertyIdentifier> = []
    /// The property shown with a check mark, when one is chosen already.
    var selected: BasePropertyIdentifier?
    /// False when choosing moves on to another screen itself, as adding a filter condition does.
    var dismissesOnChoice = true
    let choose: (BasePropertyIdentifier) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let listed = BasePropertyCatalog.listed(choices, searchText: searchText, recent: recent, excluding: excluded)
        List {
            // A field of the list rather than the system's search bar, which a sheet keeps after going back.
            Section {
                TextField("Find a property", text: $searchText)
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
            }
            if listed.recent.isEmpty && listed.sections.isEmpty {
                Text("No property is called “\(searchText)”.").foregroundStyle(.secondary)
            }
            if !listed.recent.isEmpty {
                Section("Recent") { ForEach(listed.recent) { choice in row(choice) } }
            }
            ForEach(listed.sections, id: \.0) { section, sectionChoices in
                Section(section.title) { ForEach(sectionChoices) { choice in row(choice) } }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ choice: BasePropertyChoice) -> some View {
        Button {
            isSearchFocused = false
            choose(choice.property)
            if dismissesOnChoice { dismiss() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: choice.systemImage)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                Text(choice.title).foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Text(choice.typeTitle).font(.footnote).foregroundStyle(.secondary)
                if choice.property == selected {
                    Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(choice.title), \(choice.typeTitle)")
        .accessibilityAddTraits(choice.property == selected ? .isSelected : [])
    }
}
#endif
