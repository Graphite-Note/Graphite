/**
 * File: PropertyAddSheet.swift
 * ----------------------------
 * Layer: UI
 * Description: The phone's Add Property: a sheet whose name field sits at its top, so the vault's names listed under it
 *              stay above the keyboard. What was typed wins: Return adds exactly the name typed, a row says Add "name"
 *              for a new one with its kinds beside it, and a name of the vault is taken only when tapped. The icon and
 *              the cover are kinds and names like the others (`PageLookKind`).
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// What the sheet hands back: the name, and the kind chosen for a new name; nil takes the type the vault gives it.
struct PropertyAddition: Equatable {
    let name: String
    let kind: PropertyKind?
}

/// The rows the sheet lists for what is typed.
enum PropertyAddRows {
    /// The typed name when it is new to the note and the vault: the row Add "name" is shown for it. A name the vault
    /// uses is listed as itself instead, and a name the note has already is no addition.
    static func newName(typed: String, vaultNames: [String], writtenNames: [String]) -> String? {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let isKnown = (vaultNames + writtenNames).contains { name in name.caseInsensitiveCompare(trimmed) == .orderedSame }
        return isKnown ? nil : trimmed
    }

    /// What Return chooses: the icon or the cover when the name typed is theirs and the note can still be given it, else
    /// exactly the name typed; nil for nothing typed or a name the note has already.
    static func submittedChoice(typed: String, writtenNames: [String], pageLooks: [PageLookKind]) -> PropertyAddChoice? {
        if let pageLook = pageLookChoice(typed: typed, pageLooks: pageLooks, on: .phone) { return pageLook }
        return submitted(typed: typed, writtenNames: writtenNames).map(PropertyAddChoice.property)
    }

    /// The names of the vault listed for what is typed: those of the icon and the cover the sheet offers are listed as
    /// the icon and the cover instead.
    static func vaultNames(_ names: [PropertySuggestions.Suggestion], pageLooks: [PageLookKind]) -> [PropertySuggestions.Suggestion] {
        names.filter { suggestion in !pageLooks.contains { kind in kind.propertyKey.caseInsensitiveCompare(suggestion.text) == .orderedSame } }
    }

    /// What Return adds: exactly the name typed, with the vault's type when the vault uses it; nil for nothing typed or a
    /// name the note has already.
    static func submitted(typed: String, writtenNames: [String]) -> PropertyAddition? {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !writtenNames.contains(where: { name in name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return nil }
        return PropertyAddition(name: trimmed, kind: nil)
    }
}

/// The vault's names found for a typed name, kept with the name they were found for: the sheet's rows follow the two
/// together. With the rows of the letters typed and the names of the letters before, Add "sta" came and went between two
/// keys, and the list under it moved each time.
struct PropertyAddListing: Equatable {
    private(set) var typedName = ""
    private(set) var vaultNames: [PropertySuggestions.Suggestion] = []

    mutating func show(_ names: [PropertySuggestions.Suggestion], for typedName: String) {
        self.typedName = typedName
        vaultNames = names
    }
}

struct PropertyAddSheet: View {
    /// The names the note has, which are not offered again.
    let writtenNames: [String]
    /// The icon and the cover, while the note has none and they can be chosen here.
    var pageLooks: [PageLookKind] = []
    /// The vault's property sets, listed first: one adds several properties at once.
    var propertySets: [PropertySet] = []
    let suggestions: PropertySuggestionLookup?
    let choose: (PropertyAddChoice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typedName = ""
    @State private var listing = PropertyAddListing()
    @FocusState private var isNameFocused: Bool

    var body: some View {
        NavigationStack {
            List { rows }
            .animation(GraphiteMotion.animation(for: .control), value: listing)
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .safeAreaInset(edge: .top, spacing: 0) { nameField }
            .navigationTitle("Add Property")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: typedName) {
            let lookedUpName = typedName
            let names = await suggestions?.names(lookedUpName.trimmingCharacters(in: .whitespaces), writtenNames) ?? []
            guard !Task.isCancelled else { return } // Another letter was typed meanwhile: its names follow.
            listing.show(names, for: lookedUpName)
        }
        .onAppear { isNameFocused = true }
    }

    /// What was found for the name last looked up, a section for each kind.
    @ViewBuilder private var rows: some View {
        let typedName = listing.typedName, vaultNames = listing.vaultNames
        let foundPageLooks = pageLooks.filter { kind in kind.isFound(by: typedName) }
        let isPageLookName = pageLooks.contains { kind in kind.isNamed(typedName) }
        if !isPageLookName,
           let newName = PropertyAddRows.newName(typed: typedName, vaultNames: vaultNames.map(\.text), writtenNames: writtenNames) {
            Section { newNameRows(newName) }
        } else if isWrittenAlready {
            Section { Text("“\(typedName.trimmingCharacters(in: .whitespaces))” is in this note already.").foregroundStyle(.secondary) }
        }
        let foundSets = propertySets.filter { set in set.isFound(by: typedName) }
        if !foundSets.isEmpty {
            Section("Property Sets") { ForEach(foundSets) { set in PropertyAddSetRow(set: set, choose: pick) } }
        }
        if !foundPageLooks.isEmpty {
            Section { ForEach(foundPageLooks) { kind in PropertyAddPageLookRow(kind: kind, choose: pick) } }
        }
        let listedVaultNames = PropertyAddRows.vaultNames(vaultNames, pageLooks: pageLooks)
        if !listedVaultNames.isEmpty {
            Section("Used in This Vault") {
                ForEach(listedVaultNames) { suggestion in vaultNameRow(suggestion) }
            }
        }
    }

    private var isWrittenAlready: Bool {
        let trimmed = listing.typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && writtenNames.contains { name in name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    private var nameField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Name, such as status or due", text: $typedName)
                .focused($isNameFocused)
                .literalTextEntry()
                .submitLabel(.done)
                .onSubmit {
                    guard let choice = PropertyAddRows.submittedChoice(typed: typedName, writtenNames: writtenNames, pageLooks: pageLooks) else { return }
                    pick(choice)
                }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: GraphiteChrome.minimumTarget)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
    }

    /// Add "name", which Return also does, then the kinds it can be given, each with its icon.
    @ViewBuilder private func newNameRows(_ newName: String) -> some View {
        Button { pick(.property(PropertyAddition(name: newName, kind: nil))) } label: {
            Label { Text("Add “\(newName)”").fontWeight(.semibold) } icon: { Image(systemName: "plus.circle.fill") }
        }
        .frame(minHeight: GraphiteChrome.minimumTarget)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PropertyKind.allCases) { kind in
                    Button { pick(.property(PropertyAddition(name: newName, kind: kind))) } label: {
                        PropertyKindChipLabel(title: kind.title, systemImage: kind.systemImage)
                    }
                    .buttonStyle(.pressedFeedback)
                    .accessibilityLabel("Add “\(newName)” as \(kind.title)")
                }
                // The icon and the cover have names of their own, which Graphite and the cover plugins read.
                ForEach(pageLooks) { kind in PropertyAddPageLookChip(kind: kind, choose: pick) }
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
    }

    private func vaultNameRow(_ suggestion: PropertySuggestions.Suggestion) -> some View {
        Button { pick(.property(PropertyAddition(name: suggestion.text, kind: nil))) } label: {
            HStack {
                Label(suggestion.text, systemImage: suggestion.systemImage).foregroundStyle(.primary)
                Spacer()
                Text(suggestion.countText).font(.caption).foregroundStyle(.secondary)
            }
            .frame(minHeight: GraphiteChrome.minimumTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressedRowFeedback)
    }

    private func pick(_ choice: PropertyAddChoice) {
        choose(choice)
        dismiss()
    }
}
