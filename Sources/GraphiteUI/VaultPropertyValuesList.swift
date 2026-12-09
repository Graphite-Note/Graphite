/**
 * File: VaultPropertyValuesList.swift
 * -----------------------------------
 * Layer: UI
 * Description: The phone's Properties tab opens a property as the list of its values, each with how many notes give it,
 *              as the Tags tab lists tags; a value shows its notes in the search, and a row goes back to the properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore

/// A value one property takes in the vault, and how many notes give it.
struct PropertyValueTally: Identifiable, Equatable {
    let value: String
    let fileCount: Int
    var id: String { value.lowercased() }

    /// The value as a reader sees it: a link `[[Note]]` or `[[Note|Alias]]` as the reading view labels it, without its
    /// brackets; any other value as written.
    var shownValue: String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 4, trimmed.hasPrefix("[["), trimmed.hasSuffix("]]") else { return value }
        let inside = trimmed.dropFirst(2).dropLast(2)
        guard !inside.contains("[["), !inside.contains("]]") else { return value }
        let parts = inside.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return ReadingViewBuilder.displayText(target: parts[0], alias: parts.count > 1 ? parts[1] : nil)
    }
}

/// What the phone's Properties tab shows: every property, or the values of the one opened (iPhone review, 2026-12-02: a
/// tap ran a search for `[icon]`, which showed search syntax and none of the values, and lit no tab).
enum PropertiesTabContent: Equatable {
    case properties
    case values(of: PropertySummary)

    init(openedProperty: PropertySummary?, isPhone: Bool) {
        if isPhone, let openedProperty { self = .values(of: openedProperty) } else { self = .properties }
    }
}

/// The values of `property`, most used first: a row back to the properties, then a row per value with its note count.
struct VaultPropertyValuesList: View {
    let overview: VaultOverviewModel
    let property: PropertySummary
    /// Changes when the vault's notes change, so the values are read again.
    let valuesVersion: String
    let loadValues: @MainActor (String) async -> [PropertyValueTally]
    /// Shows the notes whose property holds a value, in the search (`WorkspaceModel.searchForPropertyValue`).
    let showNotes: @MainActor (String, String) -> Void
    @State private var values: [PropertyValueTally]?

    var body: some View {
        Section {
            if let values {
                ForEach(values) { value in valueRow(value) }
                if values.isEmpty { Text("No note gives “\(property.key)” a value yet.").foregroundStyle(.secondary) }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            // Back to the properties where a navigation bar has its back button, and the property's name across from it.
            HStack(spacing: 8) {
                Button {
                    withAnimation(GraphiteMotion.animation(for: .control)) { overview.openedProperty = nil }
                } label: {
                    Label("Properties", systemImage: "chevron.backward").font(.body).frame(minHeight: GraphiteChrome.minimumTarget).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Back to Properties")
                Spacer(minLength: 8)
                Label(property.key, systemImage: property.type.systemImage).font(.headline).foregroundStyle(.primary).lineLimit(1)
            }
            .textCase(nil)
        }
        .task(id: property.key + "|" + valuesVersion) {
            values = await loadValues(property.key)
        }
    }

    private func valueRow(_ value: PropertyValueTally) -> some View {
        Button {
            showNotes(property.key, value.value)
        } label: {
            HStack {
                Text(value.shownValue).lineLimit(2)
                Spacer(minLength: 8)
                Text(value.fileCount, format: .number).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .selectionDisabled()
        .accessibilityLabel(value.shownValue)
        .accessibilityValue(value.fileCount == 1 ? "1 note" : "\(value.fileCount) notes")
        .accessibilityHint("Shows the notes with this value")
    }
}
