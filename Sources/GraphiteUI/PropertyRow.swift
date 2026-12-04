/**
 * File: PropertyRow.swift
 * -----------------------
 * Layer: UI
 * Description: One property of the Properties panel: its type icon, its name and the editor of its value.
 *
 * Authors: Bahey Shalash, felixchvl
 * Version: 0.4
 * Date: 04/12/2026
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
    /// The choices of a Select or Status are open; a property just added opens them at once.
    @State private var isPickingChoice = false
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
    private var stacksNameAboveValue: Bool { Self.stacksNameAboveValue(at: dynamicTypeSize) }

    /// Whether a row at `size` puts its name above its value, where the name wraps over as many lines as it needs.
    static func stacksNameAboveValue(at size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    var body: some View {
        let rowLayout = stacksNameAboveValue
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: rowAlignment, spacing: 10))
        HStack(alignment: .center, spacing: 0) {
            rowLayout {
                nameColumn.frame(width: stacksNameAboveValue ? nil : keyColumnWidth, alignment: .leading)
                valueEditor.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let phoneControls, phoneControls.presentation.showsReorderGrip { // After the value: tags wrap first.
                PropertyRowReorderGrip(key: property.key, controls: phoneControls)
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        // On the phone a tap anywhere on a calm row opens it, alongside whatever the tap does there.
        // Elsewhere only the tap is off: `.none` would also switch off the gestures of the row's own controls.
        .simultaneousGesture(TapGesture().onEnded { phoneControls?.activate() }, including: phoneControls == nil ? .subviews : .all)
        .contextMenu {
            // On the phone the name's menu is the row's menu, and the grip drags the row (`PropertyRowReorderGrip`).
            if isEditable, phoneControls == nil {
                // Nested YAML has no type to change to without losing it. This note's value only; "Type in Every Note"
                // (the phone's name menu, the sidebar's Properties) is the vault's type.
                if let currentKind = PropertyValueKind(property.value) {
                    Menu("Convert Value") {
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
            guard !isFocused else { phoneControls?.activate(); return }
            commitDraftText(); isEditingLinkText = false
            removeIfLeftEmptyAfterAdding(isEmpty: PropertyLinkTyping.writtenText(ofDraft: draftText).trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .onChange(of: isListItemFocused) { _, isFocused in
            guard !isFocused else { phoneControls?.activate(); return }
            let hadTypedItem = !draftListItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            commitDraftListItem()
            if keepsListItemField {
                keepsListItemField = false; isListItemFocused = true
            } else {
                isAddingListItem = false
                if case .list(let items) = property.value { removeIfLeftEmptyAfterAdding(isEmpty: items.isEmpty && !hadTypedItem) }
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
                .foregroundStyle(GraphiteChrome.explanatoryText)
                .frame(width: scaledIconWidth)
            // A step smaller than the values, as in Obsidian's Minimal theme.
            if isRenaming {
                TextField("Name", text: $draftName).font(.subheadline).focused($isNameFocused).literalTextEntry().onSubmit(finishRenaming)
                    .onAppear { isNameFocused = true }
            } else {
                // Above its value the name wraps; beside it, it shrinks a little before it is shortened.
                Text(property.key).font(.subheadline).foregroundStyle(GraphiteChrome.explanatoryText).lineLimit(stacksNameAboveValue ? nil : 1)
                    .minimumScaleFactor(stacksNameAboveValue ? 1 : 0.8)
                    .fixedSize(horizontal: false, vertical: stacksNameAboveValue)
            }
        }
        if let phoneControls, !isRenaming {
            PropertyNameMenu(property: property, currentKind: PropertyKind(value: property.value, declaredType: declaredType, choiceStyle: choiceSet?.style),
                             controls: phoneControls, label: label, commit: commit, remove: remove) {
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
        phoneControls?.activate()
        if choiceSet != nil { isPickingChoice = true; return }
        switch property.value {
        case .list: isAddingListItem = true; isListItemFocused = true
        case .text, .empty, .number:
            if !entry.valueStartingText.isEmpty { draftText = entry.valueStartingText }
            isTextFocused = true
        case .checkbox, .date, .dateTime, .unsupported: break // A switch or a calendar takes no keyboard.
        }
    }

    @ViewBuilder private var valueEditor: some View {
        if let pageLookActions = phoneControls?.pageLookActions, let pageLookValue = PropertyPageLookValue(property: property, actions: pageLookActions,
                                                                                                          remove: remove) {
            pageLookValue
        } else if let choiceSet {
            PropertyChoiceValue(value: property.value.displayText, choiceSet: choiceSet, isEditable: isEditable, isPicking: $isPickingChoice,
                                commit: commit) { updatedSet in
                Task { await suggestions?.choices?.save(property.key, updatedSet) }
            }
        } else if !isEditable, let shownText = PropertyRow.readOnlyText(of: property.value) {
            // Only shown, as in the phone's reading view: text rather than a field that cannot be typed in.
            Text(shownText.isEmpty ? "Empty" : shownText)
                .foregroundStyle(shownText.isEmpty ? AnyShapeStyle(GraphiteChrome.explanatoryText) : AnyShapeStyle(.primary))
        } else if phoneControls != nil, let phoneEditor = Self.phoneValueEditor(for: property, declaredType: declaredType, commit: commit) {
            phoneEditor
        } else {
            sharedValueEditor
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

    /// A list's items, which wrap like text, the field for a new item after the last one, and its suggestions.
    @ViewBuilder private func listEditor(_ items: [String]) -> some View {
        // Items wrap like text, and the field for a new item follows the last one.
        WrappingRowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            // On the phone the × of each item shows once the row is opened (`PropertyRowsMode`).
            PropertyItems(items: items, style: declaredType == .tags ? .tags : .plain, isEditable: isEditable && showsEditingControls,
                          follow: follow, hasLargeRemoveTargets: phoneControls != nil) { remainingItems in
                commit(.list(remainingItems))
            }
            if isEditable, phoneControls != nil, !isAddingListItem {
                // On the phone a + adds an item, and the field shows only while one is typed.
                if showsEditingControls {
                    Button { isAddingListItem = true; isListItemFocused = true } label: {
                        Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                            .frame(width: 44, height: 30).contentShape(Rectangle().inset(by: -7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(declaredType == .tags ? "Add Tag" : "Add Item")
                }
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
            // A link started (`[[`) and left without a note writes nothing.
            let writtenText = PropertyLinkTyping.writtenText(ofDraft: draftText)
            let newValue: PropertyValue = writtenText.isEmpty ? .empty : .text(writtenText)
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
}
