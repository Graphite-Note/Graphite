/**
 * File: PropertyRow.swift
 * -----------------------
 * Layer: UI
 * Description: One property of the Properties panel: its type icon, its name and the editor of its value.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.1
 * Date: 01/12/2026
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
    /// The phone's own controls (`PropertyRowPhoneControls`); nil on the iPad and the Mac, and while only shown.
    var phoneControls: PropertyRowPhoneControls? = nil
    let commit: (PropertyValue) -> Void
    let remove: () -> Void
    @State private var valueSuggestions = PropertySuggestionState()
    @State private var draftText = ""
    @State private var draftListItem = ""
    @State private var isEditingLinkText = false
    /// On the phone, the field for a list's next item shows after + is tapped, and stays for the item after it.
    @State private var isAddingListItem = false
    /// Set by Return in the list's field, so the field takes the keyboard again for the next item.
    @State private var keepsListItemField = false
    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var isTextFocused: Bool
    @FocusState private var isListItemFocused: Bool
    @FocusState private var isNameFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The type symbol's column, which grows with the symbol at larger text sizes.
    @ScaledMetric(relativeTo: .subheadline) private var scaledIconWidth = PropertyRow.iconWidth

    /// Controls without a text baseline (a date picker, a checkbox) are centered on the name.
    private var rowAlignment: VerticalAlignment {
        switch property.value {
        case .date, .dateTime, .checkbox: .center
        default: .firstTextBaseline
        }
    }

    /// At the accessibility text sizes a name goes above its value, so neither is cut short.
    private var stacksNameAboveValue: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let rowLayout = stacksNameAboveValue
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: rowAlignment, spacing: 10))
        rowLayout {
            nameColumn.frame(width: stacksNameAboveValue ? nil : keyColumnWidth, alignment: .leading)
            valueEditor.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .contextMenu {
            if isEditable {
                // Nested YAML has no type to change to without losing it.
                if let currentKind = PropertyValueKind(property.value) {
                    Menu("Change Type") {
                        ForEach(PropertyValueKind.allCases.filter { kind in kind != currentKind }, id: \.self) { kind in
                            let convertedValue = PropertyValueKind.converted(property.value, to: kind)
                            Button(kind.title) { if let convertedValue { commit(convertedValue) } }
                                .disabled(convertedValue == nil)
                        }
                    }
                }
                if case .text(let text) = property.value, PropertyItems.linkTarget(in: text) != nil {
                    Button("Edit Link", systemImage: "pencil") { isEditingLinkText = true; isTextFocused = true }
                }
                Button("Remove Property", systemImage: "trash", role: .destructive) { remove() }
            }
        }
        .onAppear { draftText = property.value.displayText }
        .onChange(of: property.value) { _, newValue in draftText = newValue.displayText }
        // Leaving a field keeps what was typed, as in Obsidian.
        .onChange(of: isTextFocused) { _, isFocused in
            if !isFocused { commitDraftText(); isEditingLinkText = false }
        }
        .onChange(of: isListItemFocused) { _, isFocused in
            guard !isFocused else { return }
            commitDraftListItem()
            if keepsListItemField {
                keepsListItemField = false
                isListItemFocused = true
            } else {
                isAddingListItem = false
            }
        }
        .onChange(of: isNameFocused) { _, isFocused in if !isFocused { finishRenaming() } }
        .onChange(of: phoneControls?.entry?.valueKey, initial: true) { takeKeyboardIfAsked() }
    }

    /// The type icon and the name. On the phone a tap on them opens the property's menu, and Rename turns the name
    /// into a field.
    @ViewBuilder private var nameColumn: some View {
        let label = HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: typeImage)
                .foregroundStyle(.secondary)
                .frame(width: scaledIconWidth)
            // A step smaller than the values, as in Obsidian's Minimal theme.
            if isRenaming {
                TextField("Name", text: $draftName).font(.subheadline).focused($isNameFocused).literalTextEntry().onSubmit(finishRenaming)
                    .onAppear { isNameFocused = true }
            } else {
                Text(property.key).font(.subheadline).foregroundStyle(.secondary).lineLimit(stacksNameAboveValue ? nil : 1)
            }
        }
        if phoneControls != nil, !isRenaming {
            PropertyNameMenu(property: property, label: label, commit: commit, remove: remove) {
                draftName = property.key
                isRenaming = true
            }
            .accessibilityHint("Shows Rename, Change Type and Remove")
        } else {
            label
        }
    }

    private func finishRenaming() {
        guard isRenaming else { return }
        isRenaming = false
        phoneControls?.rename(draftName)
    }

    /// Takes the keyboard when the panel asks for this property's value, as just after its name was chosen.
    private func takeKeyboardIfAsked() {
        guard let entry = phoneControls?.entry, entry.takeValueRequest(for: property.key) else { return }
        switch property.value {
        case .list: isAddingListItem = true; isListItemFocused = true
        case .text, .empty, .number: isTextFocused = true
        case .checkbox, .date, .dateTime, .unsupported: break // A switch or a calendar takes no keyboard.
        }
    }

    @ViewBuilder private var valueEditor: some View {
        if let pageLookActions = phoneControls?.pageLookActions, let pageLookValue = PropertyPageLookValue(property: property, actions: pageLookActions,
                                                                                                          remove: remove) {
            pageLookValue
        } else if !isEditable, let shownText = PropertyRow.readOnlyText(of: property.value) {
            // Only shown, as in the phone's reading view: text rather than a field that cannot be typed in.
            Text(shownText.isEmpty ? "Empty" : shownText).foregroundStyle(shownText.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
        } else if phoneControls != nil, let phoneEditor = phoneValueEditor {
            phoneEditor
        } else {
            sharedValueEditor
        }
    }

    /// The phone's controls for a date and a checkbox: a chip that opens a calendar, which can also clear the date,
    /// and a switch. A date property without a date gets the chip too, when the vault types it as a date.
    private var phoneValueEditor: AnyView? {
        switch property.value {
        // A date the calendar cannot show, such as `2026-02-30`, stays text to fix.
        case .date(let dateText) where dateText.isEmpty || PropertyDateText.parse(dateText) != nil:
            AnyView(PropertyDateChip(dateText: dateText, includesTime: false, commit: commit))
        case .dateTime(let dateText) where dateText.isEmpty || PropertyDateText.parse(dateText) != nil:
            AnyView(PropertyDateChip(dateText: dateText, includesTime: true, commit: commit))
        case .empty where declaredType == .date: AnyView(PropertyDateChip(dateText: nil, includesTime: false, commit: commit))
        case .empty where declaredType == .datetime: AnyView(PropertyDateChip(dateText: nil, includesTime: true, commit: commit))
        case .checkbox(let isChecked):
            AnyView(Toggle(property.key, isOn: Binding(get: { isChecked }, set: { isOn in commit(.checkbox(isOn)) })).labelsHidden())
        case .empty, .text, .list, .number, .date, .dateTime, .unsupported: nil
        }
    }

    @ViewBuilder private var sharedValueEditor: some View {
        switch property.value {
        case .checkbox(let isChecked):
            Button { commit(.checkbox(!isChecked)) } label: {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .disabled(!isEditable)
            .accessibilityLabel(property.key)
            .accessibilityValue(isChecked ? "Checked" : "Unchecked")
        case .list(let items):
            listEditor(items)
        case .date(let dateText):
            dateEditor(dateText, includesTime: false)
        case .dateTime(let dateText):
            dateEditor(dateText, includesTime: true)
        case .unsupported(let yaml):
            Text(yaml).font(.callout.monospaced()).foregroundStyle(.secondary)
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
            // A link reads as a link, as in Obsidian; its menu edits the text.
            PropertyLink(item: text, follow: follow)
        case .text, .empty:
            textField
        }
    }

    /// The text a value shows while the panel only shows the note; nil for values drawn the same either way (links,
    /// lists, dates, checkboxes, nested YAML).
    static func readOnlyText(of value: PropertyValue) -> String? {
        switch value {
        case .text(let text): PropertyItems.linkTarget(in: text) == nil ? text : nil
        case .empty, .number: value.displayText
        case .list, .checkbox, .date, .dateTime, .unsupported: nil
        }
    }

    /// A list's items, which wrap like text, the field for a new item after the last one, and its suggestions.
    @ViewBuilder private func listEditor(_ items: [String]) -> some View {
        // Items wrap like text, and the field for a new item follows the last one.
        WrappingRowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            PropertyItems(items: items, style: declaredType == .tags ? .tags : .plain, isEditable: isEditable, follow: follow,
                          hasLargeRemoveTargets: phoneControls != nil) { remainingItems in
                commit(.list(remainingItems))
            }
            if isEditable, phoneControls != nil, !isAddingListItem {
                // On the phone a + adds an item, and the field shows only while one is typed.
                Button { isAddingListItem = true; isListItemFocused = true } label: {
                    Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                        .frame(width: 44, height: 30).contentShape(Rectangle().inset(by: -7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(declaredType == .tags ? "Add Tag" : "Add Item")
            } else if isEditable {
                TextField(items.isEmpty ? "Empty" : "", text: $draftListItem)
                    .focused($isListItemFocused)
                    .frame(minWidth: 60, maxWidth: 160)
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                    #endif
                    .propertySuggestionKeys(valueSuggestions, query: draftListItem, choose: addSuggestedListItem)
                    .onSubmit {
                        if let highlighted = valueSuggestions.highlighted { addSuggestedListItem(highlighted) } else { commitDraftListItem() }
                        // Return keeps the keyboard for the next item on the phone; leaving the field ends the list.
                        if phoneControls != nil, isAddingListItem { keepsListItemField = true }
                    }
            }
        }
        .suggestingValues(state: valueSuggestions, query: draftListItem, choose: addSuggestedListItem)
        .task(id: PropertyFieldQuery(text: draftListItem, isFocused: isListItemFocused)) {
            await valueSuggestions.update(query: draftListItem, isFocused: isListItemFocused && suggestions != nil) {
                if let link = PropertyLinkTyping.openLink(in: draftListItem) { return await suggestions?.notes(link.query) ?? [] }
                return await suggestions?.values(property.key, draftListItem, items) ?? []
            }
        }
    }

    private var textField: some View {
        TextField("Empty", text: $draftText)
            .focused($isTextFocused)
            .disabled(!isEditable)
            .literalTextEntry()
            .propertySuggestionKeys(valueSuggestions, query: draftText, choose: chooseSuggestedText)
            .onSubmit {
                if let highlighted = valueSuggestions.highlighted { chooseSuggestedText(highlighted) } else { commitDraftText() }
            }
            .suggestingValues(state: valueSuggestions, query: draftText, choose: chooseSuggestedText)
            .task(id: PropertyFieldQuery(text: draftText, isFocused: isTextFocused)) {
                // Nothing is suggested for the value as it stands, only once it is being changed.
                let isChanging = isTextFocused && draftText != property.value.displayText
                await valueSuggestions.update(query: draftText, isFocused: isChanging && suggestions != nil) {
                    if let link = PropertyLinkTyping.openLink(in: draftText) { return await suggestions?.notes(link.query) ?? [] }
                    return await suggestions?.values(property.key, draftText, [property.value.displayText]) ?? []
                }
            }
    }

    private func chooseSuggestedText(_ suggestion: PropertySuggestions.Suggestion) {
        valueSuggestions.clear()
        let chosen = PropertyLinkTyping.openLink(in: draftText).map { link in PropertyLinkTyping.completed(prefix: link.prefix, target: suggestion.text) }
            ?? suggestion.text
        draftText = chosen
        if .text(chosen) != property.value { commit(.text(chosen)) }
    }

    /// A suggested item is added to the list, and the field is left empty for the next one.
    private func addSuggestedListItem(_ suggestion: PropertySuggestions.Suggestion) {
        guard case .list(let items) = property.value else { return }
        valueSuggestions.clear()
        let chosen = PropertyLinkTyping.openLink(in: draftListItem).map { link in PropertyLinkTyping.completed(prefix: link.prefix, target: suggestion.text) }
            ?? suggestion.text
        draftListItem = ""
        commit(.list(items + [chosen]))
    }

    private func commitDraftText() {
        let trimmedText = draftText.trimmingCharacters(in: .whitespaces)
        switch property.value {
        case .number:
            // An empty field clears the value. Text that is not a finite number is not
            // saved, so the field shows the stored number again rather than unsaved text.
            if trimmedText.isEmpty { commit(.empty); return }
            guard let number = PropertyNumberText.number(from: trimmedText) else { draftText = property.value.displayText; return }
            if .number(number) != property.value { commit(.number(number)) } else { draftText = property.value.displayText }
        case .text, .empty:
            let newValue: PropertyValue = draftText.isEmpty ? .empty : .text(draftText)
            if newValue != property.value { commit(newValue) }
        case .date, .dateTime:
            // Only a date the picker cannot show, such as `2026-02-30`, is edited as text.
            guard trimmedText != property.value.displayText else { return }
            if trimmedText.isEmpty { commit(.empty) }
            else if let parsedDate = PropertyDateText.parse(trimmedText) { commit(parsedDate.hasTime ? .dateTime(trimmedText) : .date(trimmedText)) }
            else { commit(.text(trimmedText)) }
        default:
            break
        }
    }

    /// Leaving the field keeps a typed item, as leaving a text field does.
    private func commitDraftListItem() {
        guard case .list(let items) = property.value else { return }
        let item = draftListItem.trimmingCharacters(in: .whitespacesAndNewlines)
        draftListItem = ""
        if !item.isEmpty { commit(.list(items + [item])) }
    }

    @ViewBuilder private func dateEditor(_ dateText: String, includesTime: Bool) -> some View {
        if let parsedDate = PropertyDateText.parse(dateText) {
            DatePicker(property.key, selection: Binding(get: { parsedDate.date }, set: { pickedDate in
                // The value keeps its written form (a space or `T`, seconds) and the part
                // of the time the picker does not show.
                let committedDate = PropertyDateText.combining(pickedDate: pickedDate, original: parsedDate.date, pickerShowsTime: includesTime)
                let committedText = PropertyDateText.text(for: committedDate, pattern: parsedDate.pattern)
                commit(includesTime ? .dateTime(committedText) : .date(committedText))
            }), displayedComponents: includesTime ? [.date, .hourAndMinute] : [.date])
            .labelsHidden().disabled(!isEditable)
        } else {
            textField
        }
    }

    /// Obsidian's icons for each property type.
    private var typeImage: String {
        switch property.value {
        case .list where declaredType == .tags: "tag"
        case .list where declaredType == .aliases: "arrow.turn.up.right"
        case .text, .empty: "text.alignleft"
        case .list: "list.bullet"
        case .number: "number"
        case .checkbox: "checkmark.square"
        case .date: "calendar"
        case .dateTime: "clock"
        case .unsupported: "curlybraces"
        }
    }
}
