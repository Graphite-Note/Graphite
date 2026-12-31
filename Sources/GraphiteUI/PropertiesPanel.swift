/**
 * File: PropertiesPanel.swift
 * ---------------------------
 * Layer: UI
 * Description: The properties of a note, shown above its text.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.24
 * Date: 31/12/2026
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
    /// Where Add Property asks for a new property's name; nil where nothing outside the panel asks.
    var entry: PropertyEntryRequest? = nil
    /// The cover's and the icon's Change and Remove, on their rows; nil leaves them as other properties.
    var pageLookActions: NoteAdditionActions? = nil
    /// Starts folded, as on the phone and the iPad in the editing views, where the note's text comes first.
    var startsFolded = false
    @State private var editing = PropertyListEditing()
    @State private var nameSuggestions = PropertySuggestionState()
    /// Nil until the heading is tapped: the panel is then as `startsFolded` says.
    @State private var chosenExpansion: Bool?
    /// Add Property made the frontmatter for the property being named: it goes again if no name is written.
    @State private var removesFrontmatterIfNameIsLeftEmpty = false
    @State private var newPropertyName = ""
    /// The kind the Mac's name field adds a name new to the note and the vault with (`PropertyNewNameKindMenu`).
    @State private var newPropertyKind = PropertyKind.text
    @State private var isAddingProperty = false
    /// The phone's Add Property sheet, and what was chosen in it, added once the sheet has gone.
    @State private var showsAddSheet = false
    @State private var chosenAddition: PropertyAddChoice?
    /// The phone and the iPad remember whether the folded panel was opened, for every note. The key keeps its first name,
    /// so a phone keeps its choice.
    @AppStorage(PropertiesPanel.expandedOnPhoneKey) private var isExpandedOnPhone = false
    @State private var panelWidth: CGFloat = 0
    /// The row swiped open in a panel without `entry` (the reading view); with one, its `rowsMode` says.
    @Environment(\.readingSwipedProperty) private var readingSwipedProperty
    /// Tells a swiped row that came back before it had faded to return to its place (`PropertyRowSwipeState`).
    @State private var removalCount = 0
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

    private var isExpanded: Bool { chosenExpansion ?? (startsFolded ? isExpandedOnPhone : true) }
    static let expandedOnPhoneKey = "GraphitePropertiesPanelExpandedOnPhone"

    /// Whether the editing views' panel starts folded on `device`. The iPad's open panel took about a quarter of the screen
    /// above every note's text, five rows for a lecture's course, week, date and tags (persona review, 2026-12-04); the Mac
    /// keeps it open, as Obsidian's desktop app does.
    static func startsFoldedWhileEditing(on device: SettingsDevice) -> Bool { device != .mac }

    private var isPhone: Bool { SettingsDevice.current == .phone }
    /// No heading over an empty list, on any device: the iPad said "Properties 0" above a note with only a cover and an icon.
    private var showsOnlyAddProperty: Bool { shownProperties.isEmpty }
    /// The phone's rows: calm until tapped (`PropertyRowsMode`); without a request, always open.
    private var rowsMode: PropertyRowsMode { entry?.rowsMode ?? .calm }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsOnlyAddProperty {
                // Nothing to list (a note whose only properties are its cover and icon, drawn above the title): just Add
                // Property, as under a new note's title, without a heading over nothing.
                if update != nil { addPropertyControl }
            } else {
                heading
            }
            if isExpanded, !showsOnlyAddProperty {
                propertyRows
                if update != nil { addPropertyControl }
            }
        }
        // A group from the start: once VoiceOver had read the folded panel, whose only element is the heading, SwiftUI kept
        // the heading for the whole panel as it unfolded, as large as all the rows and listed after them.
        .accessibilityElement(children: .contain)
        // A property added, removed, renamed or moved: its row fades and the others slide to their places.
        .animation(GraphiteMotion.animation(for: .control), value: shownProperties.map(\.key))
        .animation(GraphiteMotion.animation(for: .control), value: isAddingProperty)
        // An item added to or removed from a list or the tags: its chip grows or shrinks and the others move up.
        .animation(GraphiteMotion.animation(for: .control), value: shownProperties.map(\.value))
        .padding(.bottom, isPhone ? 8 : 18)
        // Every text size, the accessibility sizes included, on the phone too: stopped at Extra Extra Extra Large so
        // names stayed beside their values, the phone's panel cut them ("minut…", "servi…") where the system's largest
        // sizes are asked for (the review of 2026-12-03). At those sizes each name goes above its value
        // (`PropertyRow.stacksNameAboveValue`), and the phone's panel folds from its heading when the note should come first.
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
        .modifier(SwipedRowClosing(entry: entry))
        .onChange(of: properties) { editing.parsedPropertiesChanged(to: properties) }
        .onChange(of: entry?.nameRequest, initial: true) { _, nameRequest in
            guard nameRequest != nil, update != nil, let request = entry?.takeNameRequest() else { return }
            removesFrontmatterIfNameIsLeftEmpty = request.madeFrontmatter
            chosenExpansion = true
            beginAddingProperty()
        }
        .sheet(isPresented: $showsAddSheet, onDismiss: addChosenProperty) { addSheet.laidOutAsAPanel() }
        .task {
            await suggestions?.choices?.reload()
            await suggestions?.propertySets?.reload()
        }
    }

    private var propertyRows: some View {
        ForEach(shownProperties) { property in
            PropertyRow(property: property, declaredType: declaredType(forKey: property.key), isEditable: update != nil,
                        keyColumnWidth: keyColumnWidth, follow: follow, suggestions: suggestions,
                        controls: controls(for: property), swipe: swipe(of: property.key), usesPhoneEditing: isPhone) { newValue in
                commit(editing.replacing(property.key, with: newValue, parsedProperties: properties))
            } remove: {
                removalCount += 1
                commit(editing.removing(property.key, parsedProperties: properties))
            } moveHere: { movedKey in
                move(movedKey, toPositionOf: property.key)
            }
        }
    }

    /// The swipe that removes the property of `key`; nil while the panel only shows the note.
    private func swipe(of key: String) -> PropertyRowSwipeState? {
        update == nil ? nil : .ofRow(key, entry: entry, readingPage: readingSwipedProperty, removalCount: removalCount)
    }

    private var addSheet: some View {
        PropertyAddSheet(writtenNames: editing.properties(parsedProperties: properties).map(\.key), pageLooks: offeredPageLooks,
                         propertySets: suggestions?.propertySets?.sets() ?? [], suggestions: suggestions) { choice in
            chosenAddition = choice
        }
    }

    /// The icon and the cover Add Property offers, as kinds like the others, where the note draws them (`pageLookActions`)
    /// and has none yet.
    private var offeredPageLooks: [PageLookKind] {
        pageLookActions == nil ? [] : PageLookKind.offered(for: editing.properties(parsedProperties: properties))
    }

    /// The name field under the properties, or on the phone the Add Property sheet, whose list stays above the keyboard.
    private func beginAddingProperty() {
        if isPhone { showsAddSheet = true } else { isAddingProperty = true }
    }

    /// The sheet has gone: the property chosen in it is added, with the keyboard on its value; nothing chosen leaves the
    /// name unwritten.
    private func addChosenProperty() {
        guard let choice = chosenAddition else { return cancelAddingProperty() }
        chosenAddition = nil
        let addition: PropertyAddition
        switch choice {
        case .property(let chosen): addition = chosen
        case .set(let set): return addSet(set)
        case .icon, .cover:
            // The picker writes the icon or the cover, with a frontmatter of its own if the note needs one: an empty one
            // Add Property made goes first, so a picker closed without a choice leaves the note as it was.
            cancelAddingProperty()
            return choosePageLook(choice)
        }
        guard let kind = addition.kind else { return addPropertyOfTheVaultsType(named: addition.name) }
        Task {
            if !PropertyKind.hasBuiltInType(addition.name) { suggestions?.setVaultType?(addition.name, kind.vaultType) }
            if let style = kind.choiceStyle, let choices = suggestions?.choices {
                let usedValues = await suggestions?.values(addition.name, "", []).map(\.text) ?? []
                // Saved before the property is added, so its row is a chip from the start; a set the vault has is kept.
                if let set = PropertyChoiceSet.becoming(style, existing: choices.choices(addition.name), withValues: usedValues) {
                    await choices.save(addition.name, set)
                }
            }
            let value = PropertyValueKind.converted(.empty, to: kind.valueKind) ?? .empty
            addProperty(named: addition.name, value: value, startingText: kind == .link ? PropertyLinkTyping.startingText : "")
        }
    }

    /// Adds the properties of `set` the note does not have yet, as one edit of the note, and closes the name field.
    private func addSet(_ set: PropertySet) {
        newPropertyName = ""; isAddingProperty = false; newPropertyKind = .text
        nameSuggestions.clear()
        Task {
            let writtenNames = editing.properties(parsedProperties: properties).map(\.key)
            let added = await set.addedProperties(writtenNames: writtenNames, suggestions: suggestions)
            guard let updatedProperties = editing.adding(added, parsedProperties: properties) else { return cancelAddingProperty() }
            removesFrontmatterIfNameIsLeftEmpty = false
            commit(updatedProperties)
        }
    }

    /// Opens the icon picker, or the picker of the cover's picture.
    private func choosePageLook(_ choice: PropertyAddChoice) {
        guard let pageLookActions else { return }
        switch choice {
        case .icon: pageLookActions.addEmoji()
        case .cover(let source): pageLookActions.addCover(source)
        case .property, .set: break
        }
    }

    /// Moves a dragged property to where `targetKey` is, as one edit of the note: its YAML lines move whole
    /// (`NoteFrontmatterArrangement`, through `MarkdownSession.replaceProperties`).
    private func move(_ key: String, toPositionOf targetKey: String) {
        let current = editing.properties(parsedProperties: properties)
        guard let position = current.firstIndex(where: { property in property.key == targetKey }) else { return }
        commit(editing.moving(key, toPosition: position, parsedProperties: properties))
    }

    private func setExpanded(_ expands: Bool) {
        withAnimation(GraphiteMotion.animation(for: .control)) {
            if startsFolded { isExpandedOnPhone = expands; chosenExpansion = nil } else { chosenExpansion = expands }
        }
    }

    /// A row's menu (Rename, Type in Every Note, Move Up and Move Down, Clear Value, Remove) on every device, and on the
    /// phone its own date and list controls and the cover's and the icon's Change and Remove. Nil while the panel only
    /// shows the note.
    private func controls(for property: NoteProperty) -> PropertyRowControls? {
        guard update != nil else { return nil }
        // The rows shown (the cover's and the icon's are drawn above the title): a property moves to its shown neighbour's place.
        let neighbours = PropertyListEditing.shownNeighbours(of: property.key, in: shownProperties.map(\.key))
        let phoneEntry = isPhone ? entry : nil
        return PropertyRowControls(entry: phoneEntry, pageLookActions: isPhone ? pageLookActions : nil, choices: suggestions?.choices,
                                   setVaultType: suggestions?.setVaultType, vaultValues: suggestions?.values,
                                   moveUp: neighbours.above.map { above in { move(property.key, toPositionOf: above) } },
                                   moveDown: neighbours.below.map { below in { move(property.key, toPositionOf: below) } },
                                   presentation: phoneEntry == nil ? .editing : rowsMode.presentation(of: property.key),
                                   activate: { [phoneEntry] in phoneEntry?.activateRow(property.key) }) { newName in
            if rename?(property.key, newName) == true {
                // Renamed in this note only: the old name keeps its choices for the vault's other notes.
                if let choices = suggestions?.choices { Task { await choices.copy(property.key, newName) } }
                return
            }
            commit(editing.renaming(property.key, to: newName, parsedProperties: properties))
        }
    }

    /// The heading, which folds the properties as in Obsidian.
    private var heading: some View {
        PropertiesPanelHeading(isExpanded: isExpanded, propertyCount: shownProperties.count, startsFolded: startsFolded,
                               // The phone's heading and rows are 44 points each, so little room is needed between them.
                               roomBelowWhenExpanded: isPhone && startsFolded ? 0 : 10) {
            entry?.calmRows()
            setExpanded(!isExpanded)
        }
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
        NoteProperties.type(declaredFor: key, in: declaredTypes)
    }

    /// Adds a property named as the vault names it, with the field of the type the vault gives it (a date picker for a
    /// date, a list for a list), as Obsidian does when a suggested name is chosen.
    private func addSuggestedProperty(_ suggestion: PropertySuggestions.Suggestion) {
        addPropertyOfTheVaultsType(named: suggestion.text)
    }

    /// Adds a property with the type the vault gives its name, from `.obsidian/types.json` or its other notes.
    private func addPropertyOfTheVaultsType(named name: String) {
        newPropertyName = ""; isAddingProperty = false; newPropertyKind = .text
        nameSuggestions.clear()
        Task {
            let kind = await suggestions?.type(name).map(PropertyValueKind.init(type:)) ?? .text
            let value = PropertyValueKind.converted(.empty, to: kind) ?? .empty
            addProperty(named: name, value: value)
        }
    }

    /// Adds the property, and on the phone puts the keyboard on its value at once, its field starting with
    /// `startingText`.
    private func addProperty(named name: String, value: PropertyValue, startingText: String = "") {
        guard let updatedProperties = editing.adding(name, value: value, parsedProperties: properties) else { return }
        removesFrontmatterIfNameIsLeftEmpty = false
        if isPhone, let addedKey = updatedProperties.last?.key { entry?.requestValue(of: addedKey, startingWith: startingText) }
        commit(updatedProperties)
    }

    /// Return in the name field: the suggestion moved to, the icon or the cover named, or the name typed; nothing typed
    /// leaves the name unwritten.
    private func submitNewPropertyName() {
        if let highlighted = nameSuggestions.highlighted { return addSuggestedProperty(highlighted) }
        if let pageLook = PropertyAddRows.pageLookChoice(typed: newPropertyName, pageLooks: offeredPageLooks, on: SettingsDevice.current) {
            return choosePageLookFromNameField(pageLook)
        }
        if newPropertyName.trimmingCharacters(in: .whitespaces).isEmpty { return cancelAddingProperty() }
        // A typed name takes its type from the vault, as a chosen one does; a new name takes the kind chosen beside the field.
        if !isPhone, isNewPropertyName, newPropertyKind != .text { return addNewProperty(kind: newPropertyKind) }
        addPropertyOfTheVaultsType(named: newPropertyName)
    }

    /// Whether the typed name is one neither the note nor the vault has (the Mac offers its kinds beside the field). The
    /// icon's and the cover's names are not: their chips stand under the field.
    private var isNewPropertyName: Bool {
        PropertyAddRows.newName(typed: newPropertyName, vaultNames: nameSuggestions.suggestions.map(\.text), writtenNames: shownProperties.map(\.key)) != nil
            && !offeredPageLooks.contains { kind in kind.isNamed(newPropertyName) }
    }

    /// The icon or the cover chosen under the Mac's and the iPad's name field: the field closes, with the empty frontmatter
    /// Add Property made, and the picker writes the icon or the cover with a frontmatter of its own, as the phone's sheet does.
    private func choosePageLookFromNameField(_ choice: PropertyAddChoice) {
        nameSuggestions.clear()
        cancelAddingProperty()
        choosePageLook(choice)
    }

    /// Adds the typed name with `kind`, which the Add button beside the Mac's name field does.
    private func addNewProperty(kind: PropertyKind) {
        let name = newPropertyName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return cancelAddingProperty() }
        chosenAddition = .property(PropertyAddition(name: name, kind: kind))
        newPropertyName = ""; isAddingProperty = false; newPropertyKind = .text
        nameSuggestions.clear()
        addChosenProperty()
    }

    /// Leaves the name unwritten. The empty frontmatter Add Property made for it goes too, and only that one: a
    /// frontmatter written empty or with only comments stays as it is.
    private func cancelAddingProperty() {
        newPropertyName = ""; isAddingProperty = false; newPropertyKind = .text
        defer { removesFrontmatterIfNameIsLeftEmpty = false }
        if removesFrontmatterIfNameIsLeftEmpty, update != nil, editing.properties(parsedProperties: properties).isEmpty { commit([]) }
    }

    /// The name field of a property Add Property asked for ended with nothing written: its frontmatter goes. A moment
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
            newPropertyNameField
        } else {
            Button(action: beginAddingProperty) {
                Label("Add Property", systemImage: "plus")
                    .foregroundStyle(GraphiteChrome.explanatoryText)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }

    /// The name field of the Mac and the iPad, with the vault's names, the kinds of a new name, and the icon and the cover
    /// under it.
    private var newPropertyNameField: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "plus").foregroundStyle(GraphiteChrome.explanatoryText).frame(width: PropertyRow.iconWidth)
                TextField("Property name", text: $newPropertyName)
                    .focused($isNewPropertyNameFocused)
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                    .propertySuggestionKeys(nameSuggestions, query: newPropertyName, choose: addSuggestedProperty)
                    .onSubmit(submitNewPropertyName)
                if !isPhone, isNewPropertyName {
                    PropertyNewNameKindMenu(kind: $newPropertyKind)
                    Button("Add") { addNewProperty(kind: newPropertyKind) }
                }
                Button("Cancel", action: cancelAddingProperty).buttonStyle(.borderless)
            }
            PropertySuggestionList(state: nameSuggestions, query: newPropertyName, choose: addSuggestedProperty)
                .padding(.leading, PropertyRow.iconWidth + 12)
            PropertyAddSetChips(sets: (suggestions?.propertySets?.sets() ?? []).filter { set in set.isFound(by: newPropertyName) }, choose: addSet)
                .padding(.leading, PropertyRow.iconWidth + 12)
            // The phone's sheet lists them as kinds; the iPhone had a Cover the Mac lacked (persona review, 2026-12-14).
            PropertyAddPageLookChoices(kinds: offeredPageLooks.filter { kind in kind.isFound(by: newPropertyName) },
                                       choose: choosePageLookFromNameField)
                .padding(.leading, PropertyRow.iconWidth + 12)
        }
        .padding(.top, 8)
        .onAppear { isNewPropertyNameFocused = true }
        .onChange(of: isNewPropertyNameFocused) { _, isFocused in nameFieldFocusChanged(isFocused: isFocused) }
        .task(id: PropertyFieldQuery(text: newPropertyName, isFocused: isNewPropertyNameFocused)) {
            let writtenNames = shownProperties.map(\.key)
            let pageLooks = offeredPageLooks
            // The vault's `icon` and `banner` are the chips under the field, which write them as Graphite draws them.
            await nameSuggestions.update(query: newPropertyName, isFocused: isNewPropertyNameFocused && suggestions != nil) {
                let names = await suggestions?.names(newPropertyName, writtenNames) ?? []
                return PropertyAddRows.vaultNames(names, pageLooks: pageLooks)
            }
        }
    }
}

/// The heading over a note's properties: their count while they are folded, and on the phone and the iPad a chevron.
private struct PropertiesPanelHeading: View {
    let isExpanded: Bool
    let propertyCount: Int
    /// The panel starts folded, so the chevron says the heading opens it.
    let startsFolded: Bool
    let roomBelowWhenExpanded: CGFloat
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text("Properties").font(.title3.weight(.semibold)).foregroundStyle(.primary)
                if !isExpanded {
                    Text(propertyCount.formatted()).font(.callout).foregroundStyle(GraphiteChrome.explanatoryText)
                }
                if startsFolded {
                    // The heading folds the panel; the chevron says so.
                    FoldChevron(isOpen: isExpanded).font(.footnote.weight(.semibold)).foregroundStyle(GraphiteChrome.explanatoryText)
                }
            }
            .frame(minHeight: startsFolded ? GraphiteChrome.minimumTarget : nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isExpanded ? "Hides the properties" : "Shows the properties")
        .padding(.bottom, isExpanded ? roomBelowWhenExpanded : 0)
    }
}
