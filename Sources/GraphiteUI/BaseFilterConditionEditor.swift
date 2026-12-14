/**
 * File: BaseFilterConditionEditor.swift
 * -------------------------------------
 * Layer: UI
 * Description: One condition of the Filter sheet: its property, the condition in words, and its value chosen from the
 *              vault's own folders, tags and values, typed, or picked on a calendar.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */

import SwiftUI
import GraphiteCore

struct BaseFilterConditionEditor: View {
    /// The Filter sheet's lines, which this editor changes only through `line`.
    @Binding var group: BaseFilterGroup?
    let choices: [BasePropertyChoice]
    let vaultChoices: BaseVaultChoices
    /// The day the calendar shows before a date is chosen.
    let today: Date
    /// The properties chosen lately, for the property picker, and what notes a new choice.
    let recentProperties: [BasePropertyIdentifier]
    let noteChosen: (BasePropertyIdentifier) -> Void
    @State private var line: BaseFilterLineEditing
    @Environment(\.dismiss) private var dismiss
    @State private var typedValue = ""
    @State private var listedValues: [BaseCountedChoice] = []
    @State private var listedFolders: [BaseFolderChoice] = []
    @FocusState private var isValueFocused: Bool

    init(group: Binding<BaseFilterGroup?>, path: BaseFilterItemPath, choices: [BasePropertyChoice], vaultChoices: BaseVaultChoices, today: Date,
         recentProperties: [BasePropertyIdentifier], noteChosen: @escaping (BasePropertyIdentifier) -> Void) {
        _group = group
        self.choices = choices
        self.vaultChoices = vaultChoices
        self.today = today
        self.recentProperties = recentProperties
        self.noteChosen = noteChosen
        _line = State(initialValue: BaseFilterLineEditing(path: path, in: group.wrappedValue))
    }

    /// The condition being edited. Setting it writes the line only while it is still at its place among the lines, so
    /// nothing reaches another line after this one was removed (`BaseFilterLineEditing`).
    private var condition: BaseFilterCondition? {
        get {
            guard case .condition(let condition)? = line.line else { return nil }
            return condition
        }
        nonmutating set {
            guard let newValue, var edited = group else { return }
            var editing = line
            guard editing.replace(with: .condition(newValue), in: &edited) else { return }
            line = editing
            group = edited
        }
    }

    var body: some View {
        Form {
            if let condition {
                let choice = choices.first { choice in choice.property == condition.property }
                let kind = choice?.kind ?? .text
                Section("Property") {
                    NavigationLink {
                        BasePropertyPicker(title: "Filter By", choices: choices, recent: recentProperties, selected: condition.property) { property in
                            noteChosen(property)
                            let kind = choices.first { choice in choice.property == property }?.kind ?? .text
                            self.condition = .starting(on: property, kind: kind)
                            typedValue = ""
                        }
                    } label: {
                        Label(choice?.title ?? condition.property.defaultDisplayName, systemImage: choice?.systemImage ?? "text.alignleft")
                            .foregroundStyle(Color.primary)
                            .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
                    }
                }
                Section("Condition") {
                    ForEach(BaseFilterOperator.operators(for: kind, isNoteProperty: isNoteProperty(condition.property)), id: \.self) { filterOperator in
                        operatorRow(filterOperator, kind: kind, isChosen: filterOperator == condition.filterOperator)
                    }
                }
                if condition.filterOperator.needsValue { valueSection(kind: kind, condition: condition) }
                Section {
                    Button("Remove Condition", systemImage: "trash", role: .destructive, action: removeLine)
                }
            }
        }
        .modifier(BaseControlPage(title: "Condition"))
        .onAppear { typedValue = condition?.value.fieldText ?? "" }
        .onDisappear(perform: commitTypedValue)
        .task(id: condition?.property) { await loadValueChoices() }
    }

    private func removeLine() {
        if var edited = group {
            line.remove(from: &edited)
            group = edited
        }
        dismiss()
    }

    private func isNoteProperty(_ property: BasePropertyIdentifier) -> Bool {
        if case .note = property { return true }
        return false
    }

    private func operatorRow(_ filterOperator: BaseFilterOperator, kind: BaseFilterValueKind, isChosen: Bool) -> some View {
        Button {
            condition?.filterOperator = filterOperator
            if !filterOperator.needsValue { condition?.value = .none }
        } label: {
            HStack {
                Text(filterOperator.title(for: kind)).foregroundStyle(Color.primary)
                Spacer()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
            }
            .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private func valueSection(kind: BaseFilterValueKind, condition: BaseFilterCondition) -> some View {
        switch kind {
        case .date:
            Section("Date") {
                DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                    .datePickerStyle(.graphical)
            }
        case .folder:
            Section("Folder") {
                ForEach(listedFolders) { folder in
                    pickRow(title: folder.path, detail: "\(folder.noteCount)", systemImage: "folder", isChosen: condition.value == .text(folder.path)) {
                        self.condition?.value = .text(folder.path)
                    }
                }
            }
        case .text, .number, .list, .tag, .checkbox:
            Section(kind == .tag ? "Tag" : "Value") {
                TextField(kind == .tag ? "Tag" : "Value", text: $typedValue)
                    .focused($isValueFocused)
                    .literalTextEntry()
                    .numbersKeyboard(kind == .number)
                    .submitLabel(.done)
                    .onSubmit(commitTypedValue)
                    .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
            }
            if kind != .number && !listedValues.isEmpty {
                Section(kind == .tag ? "Tags in This Vault" : "Values in This Vault") {
                    ForEach(listedValues.filter(matchesTypedValue)) { listed in
                        pickRow(title: kind == .tag ? "#" + listed.text : listed.text, detail: "\(listed.noteCount)", systemImage: nil,
                                isChosen: condition.value == .text(listed.text)) {
                            typedValue = listed.text
                            self.condition?.value = .text(listed.text)
                            isValueFocused = false
                        }
                    }
                }
            }
        }
    }

    private func matchesTypedValue(_ listed: BaseCountedChoice) -> Bool {
        // Every value while the field shows the chosen one; the matching ones once something else is typed.
        let query = typedValue == condition?.value.fieldText ? "" : typedValue.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || listed.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private func pickRow(title: String, detail: String, systemImage: String?, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(.secondary) }
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                Text(detail).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
            }
            .frame(minHeight: BaseControlPanelChrome.rowMinimumHeight)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var dateBinding: Binding<Date> {
        Binding(get: {
            if case .date(let day)? = condition?.value, let date = BaseFilterDay.date(from: day) { return date }
            return today
        }, set: { date in condition?.value = .date(BaseFilterDay.text(for: date)) })
    }

    /// Takes the typed text as the value: a number for a number property, the text otherwise.
    private func commitTypedValue() {
        guard let condition, condition.filterOperator.needsValue else { return }
        let kind = choices.first { choice in choice.property == condition.property }?.kind ?? .text
        let trimmed = typedValue.trimmingCharacters(in: .whitespaces)
        // A new condition left without a value stays unfinished, and is not written, rather than comparing with "".
        if trimmed.isEmpty, condition.value == .none { return }
        let value: BaseFilterValue
        switch kind {
        case .number:
            guard let number = PropertyNumberText.number(from: trimmed) else { return }
            value = .number(number)
        case .tag:
            value = .text(trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed)
        case .date, .folder:
            return
        case .text, .list, .checkbox:
            value = .text(trimmed)
        }
        if value != condition.value { self.condition?.value = value }
    }

    private func loadValueChoices() async {
        guard let condition else { return }
        let kind = choices.first { choice in choice.property == condition.property }?.kind ?? .text
        switch (kind, condition.property) {
        case (.folder, _): listedFolders = await vaultChoices.folders()
        case (.tag, _): listedValues = await vaultChoices.tags()
        case (.text, .note(let name)), (.list, .note(let name)): listedValues = await vaultChoices.values(name)
        default: listedValues = []
        }
    }
}

/// A typed expression of the Filter sheet, checked as it is typed, with the properties whose names match the word
/// being typed offered below it.
struct BaseFilterExpressionEditor: View {
    /// The Filter sheet's lines, which this editor changes only through `line`.
    @Binding var group: BaseFilterGroup?
    let choices: [BasePropertyChoice]
    @State private var line: BaseFilterLineEditing
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var isTextFocused: Bool
    private static let syntaxFooter: LocalizedStringKey = "Uses Obsidian's formula syntax. Saved when you go back."

    init(group: Binding<BaseFilterGroup?>, path: BaseFilterItemPath, choices: [BasePropertyChoice]) {
        _group = group
        self.choices = choices
        _line = State(initialValue: BaseFilterLineEditing(path: path, in: group.wrappedValue))
    }

    /// The expression as written; nil once the line was removed.
    private var expression: String? {
        guard case .expression(let text)? = line.line else { return nil }
        return text
    }

    var body: some View {
        Form {
            Section {
                TextField("status == \"done\"", text: $text, axis: .vertical)
                    .focused($isTextFocused)
                    .font(.body.monospaced())
                    .literalTextEntry()
                    .lineLimit(2...6)
            } footer: {
                if let problem { Text(problem).foregroundStyle(.red) } else { Text(Self.syntaxFooter).explanatoryFooterText() }
            }
            let suggestions = suggestedProperties
            if !suggestions.isEmpty {
                Section("Properties") {
                    ForEach(suggestions) { choice in
                        Button { insert(choice) } label: { Label(choice.title, systemImage: choice.systemImage) }
                    }
                }
            }
            Section {
                Button("Remove Expression", systemImage: "trash", role: .destructive) {
                    if var edited = group {
                        line.remove(from: &edited)
                        group = edited
                    }
                    dismiss()
                }
            }
        }
        .modifier(BaseControlPage(title: "Expression"))
        .onAppear {
            text = expression ?? ""
            isTextFocused = text.isEmpty
        }
        .onDisappear(perform: saveText)
    }

    /// Writes the typed text in place of the line, while the line is still there and the text reads as an expression.
    private func saveText() {
        guard problem == nil, let expression, text != expression, var edited = group else { return }
        var editing = line
        guard editing.replace(with: .expression(text), in: &edited) else { return }
        line = editing
        group = edited
    }

    private var problem: String? {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        do { _ = try BaseExpression.parse(text) } catch {
            var problem: String?
            problem.report(error)
            return problem
        }
        return nil
    }

    /// The word at the end of the text, while it is part of a name.
    private var typedWord: String {
        String(text.reversed().prefix { character in character.isLetter || character.isNumber || character == "_" }.reversed())
    }

    private var suggestedProperties: [BasePropertyChoice] {
        let word = typedWord
        guard !word.isEmpty else { return [] }
        return Array(choices.filter { choice in
            choice.property.name.range(of: word, options: [.caseInsensitive, .anchored]) != nil
                || choice.title.range(of: word, options: [.caseInsensitive, .anchored]) != nil
        }.prefix(6))
    }

    private func insert(_ choice: BasePropertyChoice) {
        text = String(text.dropLast(typedWord.count)) + BaseFilterCondition.reference(to: choice.property)
    }
}

private extension View {
    /// The iPhone's and the iPad's keyboard of numbers and punctuation for a number; the Mac's keyboard has them all.
    @ViewBuilder func numbersKeyboard(_ isNumber: Bool) -> some View {
        #if os(iOS)
        keyboardType(isNumber ? .numbersAndPunctuation : .default)
        #else
        self
        #endif
    }
}
