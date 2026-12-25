/**
 * File: PropertySetBook.swift
 * ---------------------------
 * Layer: UI
 * Description: The open vault's property sets, what the Properties panel is handed to add one, and the rows and chips Add
 *              Property offers them with.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import SwiftUI
import Observation
import GraphiteCore

/// The property sets of the open vault, kept by the workspace. Read again where they are offered, so sets made on another
/// device show once the file has synced.
@MainActor @Observable
final class PropertySetBook {
    private var list = PropertySetList()
    /// The vault the list was read from: another vault's sets never show.
    private var readStore: ObjectIdentifier?

    func sets(in store: VaultStore?) -> [PropertySet] {
        guard let store, readStore == ObjectIdentifier(store) else { return [] }
        return list.sets
    }

    /// Reads the file again; a file Graphite cannot read offers no sets, and is never written over.
    func reload(from store: VaultStore?) async {
        guard let store else { return }
        show((try? await store.propertySets()) ?? PropertySetList(), of: store) // Unreadable: no sets, file left alone.
    }

    /// - Parameter opened: The set as the editor opened it, so that what another device changed in it since stays.
    func save(_ set: PropertySet, replacing replacedName: String?, openedAs opened: PropertySet? = nil, in store: VaultStore) async throws {
        show(try await store.updatePropertySets { list in try list.save(set, replacing: replacedName, openedAs: opened) }, of: store)
    }

    func remove(named name: String, in store: VaultStore) async throws {
        show(try await store.updatePropertySets { list in list.remove(named: name) }, of: store)
    }

    /// Makes a change to the sets kept in `store` and answers why it was not kept, in words for the person; nil when it was.
    static func problem(changing store: VaultStore?, _ change: @MainActor (VaultStore) async throws -> Void) async -> String? {
        let notSavedMessage = "The property sets could not be saved."
        guard let store else { return notSavedMessage }
        do {
            try await change(store)
            return nil
        } catch PropertySetListError.nameTaken {
            return "Another set in this vault has this name. Choose another one."
        } catch is PropertySetListError {
            return "\(PropertySetList.configurationPath) is not a list of property sets Graphite can read, so it was left as it is."
        } catch { return notSavedMessage }
    }

    private func show(_ readList: PropertySetList, of store: VaultStore) {
        if readList != list { list = readList }
        if readStore != ObjectIdentifier(store) { readStore = ObjectIdentifier(store) }
    }
}

/// What the Properties panel uses of the vault's sets.
@MainActor
struct PropertySetAccess {
    let sets: () -> [PropertySet]
    let reload: () async -> Void
}

extension WorkspaceModel {
    var propertySetAccess: PropertySetAccess {
        PropertySetAccess(sets: { [weak self] in self.map { workspace in workspace.propertySetBook.sets(in: workspace.store) } ?? [] },
                          reload: { [weak self] in await self?.propertySetBook.reload(from: self?.store) })
    }
}

extension PropertySet {
    /// Whether Add Property lists the set for `typed`: always while nothing is typed, else when a word of its name starts
    /// with it.
    func isFound(by typed: String) -> Bool {
        let query = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
            || name.split(separator: " ").contains { word in word.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil }
    }

    var propertyNamesText: String { properties.map(\.name).formatted(.list(type: .and, width: .narrow)) }

    /// The properties a note with `writtenNames` gets, with their starting values in the type the vault gives each name. A
    /// name the vault has no type for gets the set's (`setVaultType`), so its row has the right field.
    @MainActor func addedProperties(writtenNames: [String], suggestions: PropertySuggestionLookup?) async -> [NoteProperty] {
        var added: [NoteProperty] = []
        for property in missingProperties(writtenNames: writtenNames) {
            var type = await suggestions?.type(property.name)
            if type == nil {
                type = NoteProperties.defaultType(forKey: property.name.lowercased()) ?? property.type
                if property.type != .text, !PropertyKind.hasBuiltInType(property.name) { suggestions?.setVaultType?(property.name, property.type) }
            }
            added.append(NoteProperty(key: property.name, value: Self.value(ofStartingValue: property.startingValue, type: type ?? property.type)))
        }
        return added
    }

    /// A starting value in its type; one the type cannot hold is written as the text it is. An empty one stays empty, where
    /// Add Property would start a date at today: a set's date, such as `due`, is for the person to fill in.
    @MainActor static func value(ofStartingValue text: String, type: PropertyType) -> PropertyValue {
        let kind = PropertyValueKind(type: type)
        switch kind {
        case .checkbox where text.isEmpty: return .checkbox(false)
        case .list:
            let items = text.split(separator: ",").map { item in item.trimmingCharacters(in: .whitespaces) }.filter { item in !item.isEmpty }
            return .list(items)
        case .text, .number, .checkbox, .date, .dateTime:
            return text.isEmpty ? .empty : PropertyValueKind.converted(.text(text), to: kind) ?? .text(text)
        }
    }
}

/// A set in the phone's Add Property sheet, with the names of its properties under its own.
struct PropertyAddSetRow: View {
    let set: PropertySet
    let choose: (PropertyAddChoice) -> Void

    var body: some View {
        Button { choose(.set(set)) } label: {
            HStack(spacing: 12) {
                Image(systemName: PropertySetSymbol.name).foregroundStyle(.tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(set.name).foregroundStyle(.primary)
                    Text(set.propertyNamesText).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: GraphiteChrome.minimumTarget)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }
}

/// The sets under the Mac's and the iPad's Add Property field, in a row that scrolls when they are many.
struct PropertyAddSetChips: View {
    let sets: [PropertySet]
    let choose: (PropertySet) -> Void

    var body: some View {
        if !sets.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(sets) { set in
                        Button { choose(set) } label: { PropertyKindChipLabel(title: set.name, systemImage: PropertySetSymbol.name) }
                            .buttonStyle(.plain)
                            .help("Adds \(set.propertyNamesText)")
                            .accessibilityLabel("Add the Set \(set.name)")
                    }
                }
            }
            .padding(.top, 6)
        }
    }
}

enum PropertySetSymbol {
    static let name = "square.stack.3d.up"
}
