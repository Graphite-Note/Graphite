/**
 * File: PropertyRow.swift
 * -----------------------
 * Layer: UI
 * Description: One property of the Properties panel: its type icon, its name and the editor of its value, with Pick
 *              on Map after a place's value. A property with one value takes another (`PropertyAnotherValue`).
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.15
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

struct PropertyRow: View {
    static let iconWidth: CGFloat = 24
    static let maximumKeyColumnWidth: CGFloat = 210

    let property: NoteProperty
    let declaredType: PropertyType?
    let isEditable: Bool
    let keyColumnWidth: CGFloat
    let follow: ((String, Bool) -> Void)?
    let suggestions: PropertySuggestionLookup?
    /// The property's menu and, on the phone, its own controls (`PropertyRowControls`); nil while only shown.
    var controls: PropertyRowControls? = nil
    /// The phone's rows: calm until tapped, a date chip, a switch, a + after a list and a sheet to add a property.
    var usesPhoneEditing = false
    let commit: (PropertyValue) -> Void
    let remove: () -> Void
    @State private var valueSuggestions = PropertySuggestionState()
    @State private var draftText = ""
    @State private var draftListItem = ""
    @State private var isEditingLinkText = false
    /// The value a link had when Change Link was chosen, written back if the field is left without a new link.
    @State private var linkTextBeforeChanging: String?
    /// The type the vault's notes give the property, read when its field opens; `.obsidian/types.json` comes first.
    @State private var typeInTheVault: PropertyType?
    /// On the phone, the field for a list's next item shows after + is tapped, and stays for the item after it. Beside a
    /// property's only value it shows on every device, and the value becomes a list once something is added.
    @State private var isAddingListItem = false
    @State private var isRenaming = false
    /// The choices of a Select or Status are open; a property just added opens them at once.
    @State private var isPickingChoice = false
    /// The place Pick on Map is open for; a place property just added opens it at once.
    @State private var placePick: PropertyPlacePick?
    /// Whether the vault places notes by this property; nil until its settings are read.
    @State private var isPlacePropertyOfTheVault: Bool?
    @State private var draftName = ""
    @FocusState private var isTextFocused: Bool
    @FocusState private var isListItemFocused: Bool
    /// The keyboard in the phone's own field for a list's next item, which takes it as it appears.
    @State private var phoneListItemFocus = PropertyListItemFocus()
    /// The items as just written, until the row is given them: a Return pressed before that adds to these.
    @State private var itemsJustWritten: [String]?
    @FocusState private var isNameFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.noteBlockViews) private var noteBlockViews
    /// The type symbol's column, which grows with the symbol at larger text sizes.
    @ScaledMetric(relativeTo: .subheadline) private var scaledIconWidth = PropertyRow.iconWidth

    /// Controls without a text baseline (a date picker, a checkbox) are centered on the name.
    private var rowAlignment: VerticalAlignment {
        switch property.value {
        case .date, .dateTime, .checkbox: .center
        default: isEmptyCheckbox ? .center : .firstTextBaseline
        }
    }

    /// A checkbox a template left empty (`done:`) is an unchecked one, as in Obsidian.
    private var isEmptyCheckbox: Bool { property.value == .empty && declaredType == .checkbox }

    /// The controls the phone's own editors use; nil on the iPad and the Mac.
    var phoneControls: PropertyRowControls? { usesPhoneEditing ? controls : nil }

    /// At the accessibility text sizes a name goes above its value, so neither is cut short.
    private var stacksNameAboveValue: Bool { Self.stacksNameAboveValue(at: dynamicTypeSize) }

    /// The room around a row that is tapped on the phone: 44 points, the name's own touch target, with none added.
    /// Under its name (the accessibility sizes) a value keeps the full gap, which tells it from the next row's name.
    static func verticalPadding(isPhoneControlRow: Bool, stacksNameAboveValue: Bool) -> CGFloat {
        guard isPhoneControlRow else { return 7 }
        return stacksNameAboveValue ? 7 : 0
    }

    /// The room a value that can wrap over several lines (a list's tags, a long text) keeps above and below it on the
    /// phone, so two rows of such values do not touch. A value of one line stays within the row's 44 points.
    private var wrappingValuePadding: CGFloat { isPhoneControlRow && !stacksNameAboveValue ? 4 : 0 }

    /// A row of the phone's that can be changed; one only shown (the reading view) keeps the room around its text.
    private var isPhoneControlRow: Bool { usesPhoneEditing && controls != nil }

    /// Whether a row at `size` puts its name above its value, where the name wraps over as many lines as it needs.
    static func stacksNameAboveValue(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    var body: some View {
        let rowLayout = stacksNameAboveValue
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: rowAlignment, spacing: 10))
        // Given again with each change of the row, so it writes over the note's properties as they are now.
        let _ = noteBlockViews?.setOpenFieldCommit(isTextFocused || isAddingFieldFocused || isRenaming ? commitOpenField : nil,
                                                     ofProperty: property.key)
        rowLayout {
            nameColumn.frame(width: stacksNameAboveValue ? nil : keyColumnWidth, alignment: .leading)
            valueColumn
        }
        .padding(.vertical, Self.verticalPadding(isPhoneControlRow: isPhoneControlRow, stacksNameAboveValue: stacksNameAboveValue))
        .contentShape(Rectangle())
        // On the phone a tap anywhere on a calm row opens it, alongside whatever the tap does there.
        // Elsewhere only the tap is off: `.none` would also switch off the gestures of the row's own controls.
        .simultaneousGesture(TapGesture().onEnded { phoneControls?.activate() }, including: phoneControls == nil ? .subviews : .all)
        #if os(macOS)
        // The Mac's right click is the property's menu; on the iPhone and the iPad the name's tap opens it and a long
        // press on the name lifts the property to move it.
        .contextMenu {
            if let nameMenuItems {
                linkMenuButtons
                nameMenuItems
            }
        }
        #endif
        .onAppear { draftText = property.value.displayText }
        .onChange(of: property.value) { _, newValue in draftText = newValue.displayText; itemsJustWritten = nil }
        // Leaving a field keeps what was typed, as in Obsidian.
        .onChange(of: isTextFocused) { _, isFocused in
            guard !isFocused else { phoneControls?.activate(); return }
            commitDraftText(); isEditingLinkText = false
            removeIfLeftEmptyAfterAdding(isEmpty: PropertyLinkTyping.writtenText(ofDraft: draftText).trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .onChange(of: listItemFocus) { _, focus in
            guard !focus.hasKeyboard else { phoneControls?.activate(); return }
            let hadTypedItem = !PropertyLinkTyping.writtenListItem(ofDraft: draftListItem).isEmpty
            commitDraftListItem()
            isAddingListItem = false; itemsJustWritten = nil
            if case .list(let items) = property.value { removeIfLeftEmptyAfterAdding(isEmpty: items.isEmpty && !hadTypedItem) }
        }
        // A row that goes with its note, or with the view of it, is not told that its field was left.
        .onDisappear {
            commitOpenField()
            noteBlockViews?.setOpenFieldCommit(nil, ofProperty: property.key)
        }
        .onChange(of: isNameFocused) { _, isFocused in if !isFocused { finishRenaming() } }
        .onChange(of: phoneControls?.entry?.valueKey, initial: true) { takeKeyboardIfAsked() }
    }

    /// The type icon, whose tap opens the property's menu, and the name: a tap renames it, and held and moved (dragged
    /// on the Mac) it moves the property. No menu opens from the name: a menu shown under a held finger takes the
    /// finger's slide and release as a choice, so a hold that moved changed the property's type (a list, then a Select,
    /// on the iPhone, 2026-12-14).
    private var nameColumn: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            typeIcon
            if isRenaming {
                // A step smaller than the values, as in Obsidian's Minimal theme.
                TextField("Name", text: $draftName).font(.subheadline).focused($isNameFocused).literalTextEntry().onSubmit(finishRenaming)
                    .frame(minHeight: nameMinimumHeight) // The name's own height, so the row keeps its place while it is renamed.
                    .onAppear { isNameFocused = true }
            } else {
                nameHandle
            }
        }
    }

    @ViewBuilder private var typeIcon: some View {
        let image = Image(systemName: typeImage)
            .foregroundStyle(GraphiteChrome.explanatoryText)
            .frame(width: scaledIconWidth)
        if let nameMenuItems {
            Menu { nameMenuItems } label: {
                // The icon keeps its column; its touch area reaches 44 points.
                image.contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(property.key) menu")
            .accessibilityHint("Shows Rename, Change Type, Move and Remove")
        } else {
            image
        }
    }

    @ViewBuilder private var nameHandle: some View {
        // Above its value the name wraps; beside it, it shrinks a little before it is shortened.
        let name = Text(property.key).font(.subheadline).foregroundStyle(GraphiteChrome.explanatoryText)
            .lineLimit(stacksNameAboveValue ? nil : 1)
            .minimumScaleFactor(stacksNameAboveValue ? 1 : 0.8)
            .fixedSize(horizontal: false, vertical: stacksNameAboveValue)
        if controls != nil {
            name
                .frame(maxWidth: .infinity, minHeight: nameMinimumHeight, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: beginRenaming)
                .modifier(PropertyRowDragSource(key: property.key, isEnabled: true))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Renames the property")
                .accessibilityAction { beginRenaming() } // A tap gesture is no accessibility action.
                .accessibilityAction(named: "Move Up") { controls?.moveUp?() }
                .accessibilityAction(named: "Move Down") { controls?.moveDown?() }
        } else {
            name
        }
    }

    /// The phone's rows give the name a finger's 44 points, as its menu had; the iPad's and the Mac's keep their height.
    private var nameMinimumHeight: CGFloat? { usesPhoneEditing ? 44 : nil }

    private func beginRenaming() {
        draftName = property.key
        isRenaming = true
    }

    /// The property's menu; nil while the panel only shows the note.
    private var nameMenuItems: PropertyNameMenuItems? {
        guard let controls else { return nil }
        return PropertyNameMenuItems(property: property, currentKind: PropertyKind(value: property.value, declaredType: declaredType,
                                                                                    choiceStyle: choiceSet?.style),
                                     controls: controls, commit: commit, remove: remove, beginRenaming: beginRenaming, anotherValue: anotherValue)
    }

    private func finishRenaming() {
        guard isRenaming else { return }
        isRenaming = false
        controls?.rename(draftName)
    }

    /// Takes the keyboard when the panel asks for this property's value, as just after its name was chosen.
    private func takeKeyboardIfAsked() {
        guard let entry = phoneControls?.entry, entry.takeValueRequest(for: property.key) else { return }
        phoneControls?.activate()
        if choiceSet != nil { isPickingChoice = true; return }
        // A place property opens Pick on Map instead of the keyboard, as a Select opens its choices.
        guard property.value.displayText.isEmpty, let placePropertyNames = suggestions?.placePropertyNames else { return takeKeyboard(for: entry) }
        let key = property.key
        Task { @MainActor in
            let isPlace = await placePropertyNames().contains { name in name.caseInsensitiveCompare(key) == .orderedSame }
            if isPlace { placePick = .place(at: 0) } else { takeKeyboard(for: entry) }
        }
    }

    private func takeKeyboard(for entry: PropertyEntryRequest) {
        switch property.value {
        case .list: showListItemField()
        case .text, .empty, .number:
            if !entry.valueStartingText.isEmpty { draftText = entry.valueStartingText }
            isTextFocused = true
        case .checkbox, .date, .dateTime, .unsupported: break // A switch or a calendar takes no keyboard.
        }
    }

    /// The value's editor, with the phone's + for another value and Pick on Map after a place's value.
    private var valueColumn: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            valueEditor.frame(maxWidth: .infinity, alignment: .leading)
            if phoneControls != nil, showsEditingControls, !isAddingListItem, let anotherValue {
                PropertyAddValueButton(title: anotherValue.title, add: anotherValue.begin)
            }
            if isEditable, isPlaceProperty || placePick != nil || NotePlaceEditing.canBePickedOnMap(property.value) {
                PropertyPlacePickButton(property: property, declaredType: declaredType, suggestions: suggestions,
                                        canAddPlaces: showsPlaces, pick: Binding { placePick } set: { pick in openPlacePick(pick) },
                                        commit: commitPerhapsAsList)
            }
        }
        .task(id: property.key) {
            guard isEditable || NotePlaceEditing.isPlace(property.value), let placePropertyNames = suggestions?.placePropertyNames else { return }
            isPlacePropertyOfTheVault = PropertyAnotherValue.isPlace(property.key, among: await placePropertyNames())
        }
    }

    /// Opens Pick on Map, or closes it with nil. The value's field gives the keyboard up first: the map gives it back to
    /// the field as it closes, and a field that became chips meanwhile left the phone's bottom bar where the keyboard was.
    private func openPlacePick(_ pick: PropertyPlacePick?) {
        guard pick != nil, isTextFocused else { placePick = pick; return }
        isTextFocused = false
        Task { placePick = pick }
    }

    /// Whether the property is one the vault places notes by.
    private var isPlaceProperty: Bool {
        isPlacePropertyOfTheVault ?? PropertyAnotherValue.isPlace(property.key, among: PlacedNote.defaultPropertyNames)
    }

    /// Whether the value is places and nothing else, which are added on the map and shown whole, not number by number.
    private var showsPlaces: Bool {
        isPlaceProperty ? NotePlaceEditing.holdsOnlyPlaces(property.value) : NotePlaceEditing.isWrittenAsPlaces(property.value)
    }

    /// Adds another value beside the property's only one, the text being typed included; nil where it can have none.
    private var anotherValue: PropertyAnotherValue.Action? {
        let presentValue: PropertyValue = isTextFocused ? (draftText.isEmpty ? .empty : .text(draftText)) : property.value
        guard isEditable, choiceSet == nil, PropertyAnotherValue.canBeAdded(to: presentValue, ofPropertyNamed: property.key, declaredType: declaredType)
        else { return nil }
        if showsPlaces { return PropertyAnotherValue.Action(title: PropertyAnotherValue.placeTitle) { openPlacePick(.another) } }
        let items = [presentValue.displayText]
        return PropertyAnotherValue.Action(title: PropertyAnotherValue.title(for: items)) {
            if isTextFocused { commitDraftText() }
            beginAddingListItem(to: items)
        }
    }

    /// Shows the field for a list's next item with the keyboard on it; beside links it starts as a link, so the notes to
    /// link to are listed at once.
    private func beginAddingListItem(to items: [String]) {
        draftListItem = PropertyAnotherValue.startingText(for: items)
        showListItemField()
    }

    /// Shows the field for a list's next item with the keyboard on it.
    private func showListItemField() {
        isAddingListItem = true
        if phoneControls == nil { isListItemFocused = true }
    }

    private var isAddingFieldFocused: Bool { listItemFocus.hasKeyboard }

    /// The keyboard in the field for a list's next item, the phone's or the one the iPad and the Mac show.
    private var listItemFocus: PropertyListItemFocus {
        phoneControls == nil ? PropertyListItemFocus(hasKeyboard: isListItemFocused) : phoneListItemFocus
    }

    /// The items the list's field adds to: a list's, or a property's only value while another is added beside it.
    private var listedItems: [String]? {
        if case .list(let items) = property.value { return items }
        return isAddingListItem ? [property.value.displayText] : nil
    }

    /// Writes a value that may have become a list. A property the vault types as text is a list in every note then, as
    /// Obsidian, which has one type for a name, would otherwise report a list there as a mismatch.
    private func commitPerhapsAsList(_ value: PropertyValue) {
        if case .list = value, declaredType == .text, PropertyValueKind(property.value) != .list { controls?.setVaultType?(property.key, .multitext) }
        commit(value)
    }

    @ViewBuilder private var valueEditor: some View {
        if let pageLookActions = phoneControls?.pageLookActions, let pageLookValue = PropertyPageLookValue(property: property, actions: pageLookActions,
                                                                                                          remove: remove) {
            pageLookValue
        } else if let choiceSet {
            PropertyChoiceValue(value: property.value.displayText, choiceSet: choiceSet, isEditable: isEditable, isPicking: $isPickingChoice,
                                commit: commit) { change in
                Task { await suggestions?.choices?.change(property.key, change) }
            }
        } else if !isEditable, !isEmptyCheckbox, let shownText = PropertyRow.readOnlyText(of: property.value) {
            // Only shown, as in the phone's reading view: text rather than a field that cannot be typed in.
            Text(shownText.isEmpty ? "Empty" : shownText)
                .foregroundStyle(shownText.isEmpty ? AnyShapeStyle(GraphiteChrome.explanatoryText) : AnyShapeStyle(.primary))
                .padding(.vertical, wrappingValuePadding)
        } else if isEditable, let emptyDateEditor = Self.emptyDateEditor(for: property, declaredType: declaredType, commit: commit) {
            emptyDateEditor
        } else if phoneControls != nil, let phoneEditor = Self.phoneValueEditor(for: property, declaredType: declaredType, commit: commit) {
            phoneEditor
        } else {
            sharedValueEditor
        }
    }

    @ViewBuilder private var sharedValueEditor: some View {
        if showsPlaces, case .list = property.value {
            PropertyPlacesList(property: property, declaredType: declaredType, showsEditingControls: isEditable && showsEditingControls,
                               hasLargeRemoveTargets: phoneControls != nil, pick: isEditable ? openPlacePick : nil, commit: commit)
                .padding(.vertical, wrappingValuePadding)
        } else if let listedItems {
            // One view for a list and for a value that becomes one, so its field keeps the keyboard as it does.
            listEditor(listedItems).padding(.vertical, wrappingValuePadding)
        } else {
            singleValueEditor
        }
    }

    @ViewBuilder private var singleValueEditor: some View {
        switch property.value {
        case .checkbox(let isChecked):
            checkbox(isChecked: isChecked)
        case .empty where isEmptyCheckbox:
            checkbox(isChecked: false)
        case .list: EmptyView() // Drawn by the list's own editor.
        case .date(let dateText):
            dateEditor(dateText, includesTime: false)
        case .dateTime(let dateText):
            dateEditor(dateText, includesTime: true)
        case .unsupported(let yaml):
            Text(yaml).font(.callout.monospaced()).foregroundStyle(.secondary).padding(.vertical, wrappingValuePadding)
        case .number:
            TextField("Empty", text: $draftText)
                .focused($isTextFocused)
                .disabled(!isEditable)
                .literalTextEntry()
                #if canImport(UIKit)
                // The phone's keyboard of digits and punctuation has a minus key and Return; the number pad has neither.
                .keyboardType(phoneControls == nil ? .decimalPad : .numbersAndPunctuation)
                #endif
                .onSubmit(commitDraftText)
        case .text(let text) where !isEditingLinkText && PropertyItems.linkTarget(in: text) != nil:
            // A link reads as a link, as in Obsidian. On the Mac a click follows it and the row's menu changes it; on the
            // iPhone and the iPad a tap opens its own menu, as the row's long press does not reach it on the phone.
            PropertyLink(item: text, follow: follow, findPicture: suggestions?.pictureLocation, editing: linkEditing)
                .padding(.vertical, wrappingValuePadding)
        case .text(let text) where !isEditingLinkText && PropertyTextLinks.containsLink(text):
            // Addresses, Markdown links and links inside other text open too (asked for 2026-12-14).
            PropertyLinkedText(text: text, follow: follow, editText: linkEditing?.editText).padding(.vertical, wrappingValuePadding)
        case .text, .empty:
            textField.padding(.vertical, wrappingValuePadding)
        }
    }

    private func checkbox(isChecked: Bool) -> some View {
        Button { commit(.checkbox(!isChecked)) } label: {
            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                .font(.title3)
                .foregroundStyle(isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(.plain)
        .disabled(!isEditable)
        .accessibilityLabel(property.key)
        .accessibilityValue(isChecked ? "Checked" : "Unchecked")
    }

    /// A list's items, which wrap like text, the field for a new item after the last one, and its suggestions.
    @ViewBuilder private func listEditor(_ items: [String]) -> some View {
        // Items wrap like text, and the field for a new item follows the last one.
        WrappingRowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            // On the phone the × of each item shows once the row is opened (`PropertyRowsMode`).
            PropertyItems(items: items, style: declaredType == .tags ? .tags : .plain,
                          isEditable: isEditable && showsEditingControls && PropertyValueKind(property.value) == .list,
                          follow: follow, hasLargeRemoveTargets: phoneControls != nil) { remainingItems in
                commit(.list(remainingItems))
            }
            if isEditable, phoneControls != nil, !isAddingListItem {
                // On the phone a + adds an item, and the field shows only while one is typed.
                if showsEditingControls {
                    PropertyAddValueButton(title: declaredType == .tags ? "Add Tag" : "Add Item") { beginAddingListItem(to: items) }
                }
            } else if isEditable {
                listItemField(placeholder: items.isEmpty ? "Empty" : "")
            }
        }
        .suggestingValues(state: valueSuggestions, query: draftListItem, choose: addSuggestedListItem)
        .task(id: PropertyFieldQuery(text: draftListItem, isFocused: isAddingFieldFocused)) {
            await valueSuggestions.update(query: draftListItem, isFocused: isAddingFieldFocused && suggestions != nil) {
                if let link = PropertyLinkTyping.openLink(in: draftListItem) { return await suggestions?.notes(link.query) ?? [] }
                return await suggestions?.values(property.key, draftListItem, items) ?? []
            }
        }
    }

    @ViewBuilder private func listItemField(placeholder: String) -> some View {
        #if canImport(UIKit)
        if phoneControls != nil {
            PropertyListItemField(text: $draftListItem, hasKeyboard: $phoneListItemFocus.hasKeyboard, placeholder: placeholder,
                                  suggestions: valueSuggestions, submit: submitListItem, choose: addSuggestedListItem)
        } else {
            sharedListItemField(placeholder: placeholder).textInputAutocapitalization(.never)
        }
        #else
        sharedListItemField(placeholder: placeholder)
        #endif
    }

    private func sharedListItemField(placeholder: String) -> some View {
        TextField(placeholder, text: $draftListItem)
            .focused($isListItemFocused)
            .frame(minWidth: 60, maxWidth: 160)
            .autocorrectionDisabled()
            .propertySuggestionKeys(valueSuggestions, query: draftListItem, choose: addSuggestedListItem)
            .onSubmit(submitListItem)
    }

    private var textField: some View {
        // On the iPhone and the iPad a field of one line gives back a text of several without its line breaks.
        TextField("Empty", text: $draftText, axis: PropertyFieldLines.holdsSeveral(property.value.displayText) ? .vertical : .horizontal)
            .focused($isTextFocused)
            .disabled(!isEditable)
            .literalTextEntry()
            .propertySuggestionKeys(valueSuggestions, query: draftText, choose: chooseSuggestedText)
            .onSubmit {
                if let highlighted = valueSuggestions.highlighted { chooseSuggestedText(highlighted) } else { commitDraftText() }
            }
            .suggestingValues(state: valueSuggestions, query: draftText, choose: chooseSuggestedText)
            .task(id: isTextFocused) { if isTextFocused, declaredType == nil { typeInTheVault = await suggestions?.type(property.key) } }
            .task(id: PropertyFieldQuery(text: draftText, isFocused: isTextFocused)) {
                // Nothing is suggested for the value as it stands, only once it is being changed.
                let isChanging = isTextFocused && draftText != property.value.displayText
                await valueSuggestions.update(query: draftText, isFocused: isChanging && suggestions != nil) {
                    if let link = PropertyLinkTyping.openLink(in: draftText) { return await suggestions?.notes(link.query) ?? [] }
                    return await suggestions?.values(property.key, draftText, [property.value.displayText]) ?? []
                }
            }
    }

    /// The row menu's Change Link and Edit Link, for a link value (the iPad's long press, the Mac's right click).
    @ViewBuilder private var linkMenuButtons: some View {
        if case .text(let text) = property.value, PropertyItems.linkTarget(in: text) != nil {
            Button("Change Link", systemImage: "link", action: beginChangingLink)
            Button("Edit Link", systemImage: "pencil") { isEditingLinkText = true; isTextFocused = true }
        } else if case .text(let text) = property.value, PropertyTextLinks.containsLink(text) {
            Button("Edit Text", systemImage: "pencil") { isEditingLinkText = true; isTextFocused = true }
        }
    }

    /// The link's menu where a tap opens it; nil on the Mac and for a value that cannot be edited.
    private var linkEditing: PropertyLinkEditing? {
        #if canImport(UIKit)
        guard isEditable else { return nil }
        return PropertyLinkEditing(change: beginChangingLink, editText: { isEditingLinkText = true; isTextFocused = true },
                                   addAnother: anotherValue?.begin)
        #else
        return nil
        #endif
    }

    /// Opens the field on `[[` and the link's target, so the notes and pictures to link to are listed at once with the
    /// present one among them. Left without choosing, the link stays as it was.
    private func beginChangingLink() {
        guard case .text(let text) = property.value, let target = PropertyItems.linkTarget(in: text) else { return }
        linkTextBeforeChanging = text
        draftText = PropertyLinkTyping.startingText + target
        isEditingLinkText = true
        isTextFocused = true
    }

    private func chooseSuggestedText(_ suggestion: PropertySuggestions.Suggestion) {
        valueSuggestions.clear()
        linkTextBeforeChanging = nil
        let chosen = PropertyLinkTyping.openLink(in: draftText).map { link in PropertyLinkTyping.completed(prefix: link.prefix, with: suggestion) }
            ?? suggestion.text
        draftText = chosen
        let chosenValue = PropertyDraftCommit.value(ofTypedText: chosen, propertyType: declaredType ?? typeInTheVault)
        if chosenValue != property.value { commit(chosenValue) }
    }

    /// A suggested item is added to the list, and the field is left empty for the next one.
    private func addSuggestedListItem(_ suggestion: PropertySuggestions.Suggestion) {
        guard let items = listedItems else { return }
        valueSuggestions.clear()
        let chosen = PropertyLinkTyping.openLink(in: draftListItem).map { link in PropertyLinkTyping.completed(prefix: link.prefix, with: suggestion) }
            ?? suggestion.text
        draftListItem = ""
        addListItem(chosen, to: items)
    }

    /// Writes what is typed in the field that has the keyboard, a value's or the name's, if one has.
    private func commitOpenField() {
        if isTextFocused { commitDraftText() }
        if isAddingFieldFocused { commitDraftListItem() }
        finishRenaming()
    }

    private func commitDraftText() {
        let outcome = PropertyDraftCommit.outcome(of: draftText, for: property.value, linkBeforeChanging: linkTextBeforeChanging,
                                                  propertyType: declaredType ?? typeInTheVault)
        linkTextBeforeChanging = nil
        if let shownText = outcome.shownText { draftText = shownText }
        if let newValue = outcome.newValue { commit(newValue) }
    }

    private func submitListItem() {
        if let highlighted = valueSuggestions.highlighted { addSuggestedListItem(highlighted) } else { commitDraftListItem() }
    }

    /// Leaving the field keeps a typed item, as leaving a text field does.
    private func commitDraftListItem() {
        guard let items = listedItems else { return }
        let item = PropertyLinkTyping.writtenListItem(ofDraft: draftListItem)
        draftListItem = ""
        if !item.isEmpty { addListItem(item, to: items) }
    }

    private func addListItem(_ item: String, to items: [String]) {
        guard let updatedItems = PropertyDraftCommit.items(itemsJustWritten ?? items, adding: item, isTagList: declaredType == .tags) else { return }
        itemsJustWritten = updatedItems
        commitPerhapsAsList(.list(updatedItems))
    }

    @ViewBuilder private func dateEditor(_ dateText: String, includesTime: Bool) -> some View {
        #if os(macOS)
        // A chip as on the iPhone ("17 Dec 2026"), opening a calendar with Clear, instead of AppKit's numeric date field.
        if let parsedDate = PropertyDateText.parse(dateText) {
            if isEditable {
                PropertyDateChip(dateText: dateText, includesTime: includesTime, commit: commit)
            } else {
                Text(PropertyDateChipText.shown(parsedDate.date, includesTime: parsedDate.hasTime))
            }
        } else {
            textField
        }
        #else
        uikitDateEditor(dateText, includesTime: includesTime)
        #endif
    }

    @ViewBuilder private func uikitDateEditor(_ dateText: String, includesTime: Bool) -> some View {
        if let parsedDate = PropertyDateText.parse(dateText) {
            DatePicker(property.key, selection: Binding(get: { parsedDate.date }, set: { pickedDate in
                commit(PropertyDraftCommit.value(picking: pickedDate, over: parsedDate, includesTime: includesTime))
            }), displayedComponents: includesTime ? [.date, .hourAndMinute] : [.date])
            .labelsHidden().disabled(!isEditable)
            .environment(\.calendar, .vaultDays)
        } else {
            textField
        }
    }
}
