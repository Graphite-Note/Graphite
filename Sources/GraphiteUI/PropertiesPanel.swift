/**
 * File: PropertiesPanel.swift
 * ---------------------------
 * Layer: UI
 * Description: The properties of a note, shown above its text.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.10
 * Date: 28/11/2026
 */

import SwiftUI
import GraphiteCore

/// A note's frontmatter shown as typed, editable properties, laid out like Obsidian's
/// Properties view. Edits are committed on submit or when a field loses focus, so the
/// note is rewritten once per change.
struct PropertiesPanel: View {
    let properties: [NoteProperty]
    /// Nil makes the panel read-only.
    let update: (([NoteProperty]) -> Void)?
    /// Follows a `[[link]]` written in a property value.
    var follow: ((String, Bool) -> Void)?
    /// Types from `.obsidian/types.json`. They decide which lists read as tags or aliases,
    /// as in Obsidian; without them, names such as `tags` keep their built-in types.
    var declaredTypes: [String: PropertyType] = [:]
    /// The vault's names, values and tags suggested while they are typed; nil suggests nothing.
    var suggestions: PropertySuggestionLookup? = nil
    /// Properties not shown (lowercased keys), kept in the note and in every edit: in the reading view, the cover's and
    /// the icon's, which the page's header draws.
    var hiddenKeys: Set<String> = []
    /// Renames a property where it is written; false when it could not, and the panel renames it in its list instead.
    var rename: ((String, String) -> Bool)? = nil
    /// Where Add Details asks for a new property's name; nil where nothing outside the panel asks.
    var entry: PropertyEntryRequest? = nil
    /// The cover's and the icon's Change and Remove, on their rows; nil leaves them as other properties.
    var pageLookActions: NoteAdditionActions? = nil
    /// Starts folded, as on the phone in the editing views, where the note's text comes first.
    var startsFolded = false
    @State private var editing = PropertyListEditing()
    @State private var nameSuggestions = PropertySuggestionState()
    /// Nil until the heading is tapped: the panel is then as `startsFolded` says.
    @State private var chosenExpansion: Bool?
    /// Add Details made the frontmatter for the property being named: it goes again if no name is written.
    @State private var removesFrontmatterIfNameIsLeftEmpty = false
    @State private var newPropertyName = ""
    @State private var isAddingProperty = false
    @State private var panelWidth: CGFloat = 0
    @FocusState private var isNewPropertyNameFocused: Bool

    /// The names take up to 210 points, and less in a narrow pane (a split, or beside the
    /// right sidebar), so the values keep at least half the width; on a phone's width a
    /// little less again, which lets two tags share a line.
    private var keyColumnWidth: CGFloat {
        guard panelWidth > 0 else { return PropertyRow.maximumKeyColumnWidth }
        let share: CGFloat = panelWidth < Self.narrowPanelWidth ? 0.32 : 0.38
        return min(PropertyRow.maximumKeyColumnWidth, max(PropertyRow.iconWidth + 70, panelWidth * share))
    }
    private static let narrowPanelWidth: CGFloat = 420

    private var isExpanded: Bool { chosenExpansion ?? !startsFolded }
    private var isPhone: Bool { SettingsDevice.current == .phone }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            if isExpanded {
                ForEach(shownProperties) { property in
                    PropertyRow(property: property, declaredType: declaredType(forKey: property.key), isEditable: update != nil,
                                keyColumnWidth: keyColumnWidth, follow: follow, suggestions: suggestions,
                                phoneControls: phoneControls(for: property)) { newValue in
                        commit(editing.replacing(property.key, with: newValue, parsedProperties: properties))
                    } remove: {
                        commit(editing.removing(property.key, parsedProperties: properties))
                    }
                }
                if update != nil { addPropertyControl }
            }
        }
        .padding(.bottom, 18)
        // Values read as text and dates as a short date, as in Obsidian: the iPad's
        // defaults. The Mac's put a bordered box around every value and steppers beside
        // dates, which its compact style keeps; its field style has none.
        .textFieldStyle(.plain)
        #if os(macOS)
        .datePickerStyle(.field)
        #else
        .datePickerStyle(.compact)
        #endif
        .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.width } action: { width in panelWidth = width }
        .onChange(of: properties) { editing.parsedPropertiesChanged() }
        .onChange(of: entry?.nameRequest, initial: true) { _, nameRequest in
            guard nameRequest != nil, update != nil, let request = entry?.takeNameRequest() else { return }
            removesFrontmatterIfNameIsLeftEmpty = request.madeFrontmatter
            chosenExpansion = true
            isAddingProperty = true
        }
    }

    /// The phone's controls of a row: the menu on its name, its own date and list controls, and the cover's and the
    /// icon's Change and Remove. Nil on the iPad and the Mac, and while the panel only shows the note.
    private func phoneControls(for property: NoteProperty) -> PropertyRowPhoneControls? {
        guard isPhone, update != nil else { return nil }
        return PropertyRowPhoneControls(entry: entry, pageLookActions: pageLookActions) { newName in
            if rename?(property.key, newName) == true { return }
            commit(editing.renaming(property.key, to: newName, parsedProperties: properties))
        }
    }

    /// The heading, which folds the properties as in Obsidian.
    private var heading: some View {
        Button { withAnimation(GraphiteMotion.animation(for: .control)) { chosenExpansion = !isExpanded } } label: {
            HStack(spacing: 8) {
                Text("Properties").font(.title3.weight(.semibold)).foregroundStyle(.primary)
                if !isExpanded {
                    Text(shownProperties.count.formatted()).font(.callout).foregroundStyle(.secondary)
                }
                if isPhone {
                    // The heading folds the panel; the chevron says so.
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
            }
            .frame(minHeight: isPhone ? 44 : nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isExpanded ? "Hides the properties" : "Shows the properties")
        .padding(.bottom, isExpanded ? 10 : 0)
    }

    /// The note's properties, or the list this panel last committed while the note has not
    /// been parsed again yet.
    private var shownProperties: [NoteProperty] {
        let listed = editing.properties(parsedProperties: properties)
        return hiddenKeys.isEmpty ? listed : listed.filter { property in !hiddenKeys.contains(property.key.lowercased()) }
    }

    private func commit(_ updatedProperties: [NoteProperty]?) {
        guard let updatedProperties else { return }
        update?(updatedProperties)
    }

    /// Obsidian matches property names without regard to case.
    private func declaredType(forKey key: String) -> PropertyType? {
        declaredTypes[key]
            ?? declaredTypes.first { entry in entry.key.caseInsensitiveCompare(key) == .orderedSame }?.value
            ?? NoteProperties.defaultType(forKey: key)
    }

    /// Adds a property named as the vault names it, with the field of the type the vault gives it (a date picker for a
    /// date, a list for a list), as Obsidian does when a suggested name is chosen.
    private func addSuggestedProperty(_ suggestion: PropertySuggestions.Suggestion) {
        addPropertyOfTheVaultsType(named: suggestion.text)
    }

    /// Adds a property with the type the vault gives its name, from `.obsidian/types.json` or its other notes.
    private func addPropertyOfTheVaultsType(named name: String) {
        newPropertyName = ""; isAddingProperty = false
        nameSuggestions.clear()
        Task {
            let kind = await suggestions?.type(name).map(PropertyValueKind.init(type:)) ?? .text
            let value = PropertyValueKind.converted(.empty, to: kind) ?? .empty
            addProperty(named: name, value: value)
        }
    }

    /// Adds the property, and on the phone puts the keyboard on its value at once.
    private func addProperty(named name: String, value: PropertyValue) {
        guard let updatedProperties = editing.adding(name, value: value, parsedProperties: properties) else { return }
        removesFrontmatterIfNameIsLeftEmpty = false
        if isPhone, let addedKey = updatedProperties.last?.key { entry?.requestValue(of: addedKey) }
        commit(updatedProperties)
    }

    /// Return in the name field: the suggestion moved to, or the name typed; nothing typed leaves the name unwritten.
    private func submitNewPropertyName() {
        if let highlighted = nameSuggestions.highlighted { return addSuggestedProperty(highlighted) }
        if newPropertyName.trimmingCharacters(in: .whitespaces).isEmpty { return cancelAddingProperty() }
        // On the phone a typed name takes its type from the vault too, as a chosen one does.
        if isPhone { return addPropertyOfTheVaultsType(named: newPropertyName) }
        addProperty(named: newPropertyName, value: .empty)
        newPropertyName = ""; isAddingProperty = false
    }

    /// Leaves the name unwritten. The empty frontmatter Add Details made for it goes too, and only that one: a
    /// frontmatter written empty or with only comments stays as it is.
    private func cancelAddingProperty() {
        newPropertyName = ""; isAddingProperty = false
        defer { removesFrontmatterIfNameIsLeftEmpty = false }
        if removesFrontmatterIfNameIsLeftEmpty, update != nil, editing.properties(parsedProperties: properties).isEmpty { commit([]) }
    }

    /// The name field of a property Add Details asked for ended with nothing written: its frontmatter goes. A moment
    /// later, so a suggestion tapped as the field lets the keyboard go is still taken.
    private func nameFieldFocusChanged(isFocused: Bool) {
        guard !isFocused, removesFrontmatterIfNameIsLeftEmpty else { return }
        DispatchQueue.main.async {
            guard isAddingProperty, !isNewPropertyNameFocused, newPropertyName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            cancelAddingProperty()
        }
    }

    @ViewBuilder private var addPropertyControl: some View {
        if isAddingProperty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "plus").foregroundStyle(.secondary).frame(width: PropertyRow.iconWidth)
                    TextField("Property name", text: $newPropertyName)
                        .focused($isNewPropertyNameFocused)
                        .autocorrectionDisabled()
                        #if canImport(UIKit)
                        .textInputAutocapitalization(.never)
                        #endif
                        .propertySuggestionKeys(nameSuggestions, query: newPropertyName, choose: addSuggestedProperty)
                        .onSubmit(submitNewPropertyName)
                    Button("Cancel", action: cancelAddingProperty).buttonStyle(.borderless)
                }
                PropertySuggestionList(state: nameSuggestions, query: newPropertyName, choose: addSuggestedProperty)
                    .padding(.leading, PropertyRow.iconWidth + 12)
            }
            .padding(.top, 8)
            .onAppear { isNewPropertyNameFocused = true }
            .onChange(of: isNewPropertyNameFocused) { _, isFocused in nameFieldFocusChanged(isFocused: isFocused) }
            .task(id: PropertyFieldQuery(text: newPropertyName, isFocused: isNewPropertyNameFocused)) {
                let writtenNames = shownProperties.map(\.key)
                await nameSuggestions.update(query: newPropertyName, isFocused: isNewPropertyNameFocused && suggestions != nil) {
                    await suggestions?.names(newPropertyName, writtenNames) ?? []
                }
            }
        } else {
            Button { isAddingProperty = true } label: {
                Label("Add Property", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }
}

/// What a name or value field's suggestions are found for.
struct PropertyFieldQuery: Equatable {
    let text: String
    let isFocused: Bool
}

extension View {
    /// The suggestions under a value's field, as a list that takes the panel's width below the value.
    func suggestingValues(state: PropertySuggestionState, query: String,
                                      choose: @escaping (PropertySuggestions.Suggestion) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            self
            PropertySuggestionList(state: state, query: query, choose: choose)
        }
    }
}

/// The property list the panel's edits build on. Each edit commits the whole list, and
/// the reading view parses the note again only after a short delay. Until the parsed list
/// arrives, the panel keeps the list it last committed, so a second quick edit builds on
/// the first instead of reverting it.
struct PropertyListEditing: Equatable {
    private(set) var committedProperties: [NoteProperty]?

    func properties(parsedProperties: [NoteProperty]) -> [NoteProperty] {
        committedProperties ?? parsedProperties
    }

    /// The note was parsed again, so its properties include every committed edit, or an
    /// edit made in another app that must not be overwritten with an older list.
    mutating func parsedPropertiesChanged() {
        committedProperties = nil
    }

    mutating func replacing(_ key: String, with value: PropertyValue, parsedProperties: [NoteProperty]) -> [NoteProperty] {
        record(properties(parsedProperties: parsedProperties).map { existing in existing.key == key ? NoteProperty(key: key, value: value) : existing })
    }

    /// Nil when the name is empty, unchanged, or another property's. The renamed property goes last, as a new key is
    /// written; `MarkdownSession.renameProperty` keeps its place where it can.
    mutating func renaming(_ key: String, to newName: String, parsedProperties: [NoteProperty]) -> [NoteProperty]? {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentProperties = properties(parsedProperties: parsedProperties)
        guard !trimmedName.isEmpty, trimmedName != key,
              let renamed = currentProperties.first(where: { existing in existing.key == key }),
              !currentProperties.contains(where: { existing in existing.key != key && existing.key.caseInsensitiveCompare(trimmedName) == .orderedSame })
        else { return nil }
        return record(currentProperties.filter { existing in existing.key != key } + [NoteProperty(key: trimmedName, value: renamed.value)])
    }

    mutating func removing(_ key: String, parsedProperties: [NoteProperty]) -> [NoteProperty] {
        record(properties(parsedProperties: parsedProperties).filter { existing in existing.key != key })
    }

    /// Nil when the name is empty or already used, which changes nothing.
    mutating func adding(_ name: String, value: PropertyValue = .empty, parsedProperties: [NoteProperty]) -> [NoteProperty]? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentProperties = properties(parsedProperties: parsedProperties)
        // Obsidian takes `Tags` and `tags` for one property, so a name differing only in case is taken.
        guard !trimmedName.isEmpty,
              !currentProperties.contains(where: { existing in existing.key.caseInsensitiveCompare(trimmedName) == .orderedSame }) else { return nil }
        return record(currentProperties + [NoteProperty(key: trimmedName, value: value)])
    }

    private mutating func record(_ updatedProperties: [NoteProperty]) -> [NoteProperty] {
        committedProperties = updatedProperties
        return updatedProperties
    }
}

extension View {
    /// Text that is written into a note's Markdown or YAML, or names a file: what is typed
    /// is kept as typed. Autocorrection on the iPad also turns `--` and `---` into dashes
    /// and straight quotes into curly ones, which changed property values, YAML and names.
    func literalTextEntry() -> some View {
        #if canImport(UIKit)
        autocorrectionDisabled().textInputAutocapitalization(.never)
        #else
        autocorrectionDisabled()
        #endif
    }
}
