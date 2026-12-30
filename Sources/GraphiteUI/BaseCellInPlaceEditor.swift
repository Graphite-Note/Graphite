/**
 * File: BaseCellInPlaceEditor.swift
 * ---------------------------------
 * Layer: UI
 * Description: A value of a base edited where it is shown on the phone: a tap on a cell, a card's or a list's value
 *              opens a small editor beside it (text with the vault's values to choose from, a number, a calendar, a
 *              list), saved with a haptic when it closes, and undone with the base's Undo.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// What editing in place needs from the base: the save, the value as written, and the vault's values to choose from.
struct BaseInPlaceEditing {
    /// Saves the value and answers whether the note was saved.
    let save: @MainActor (BaseEditRequest, PropertyValue?) async -> Bool
    let writtenNode: @MainActor (BaseEditRequest) async -> BaseFrontmatterNode?
    let valueChoices: @MainActor (_ propertyName: String) async -> [BaseCountedChoice]
}

/// Makes a value editable with a tap, where the base edits in place; leaves it as it is otherwise, and for a checkbox,
/// which toggles on its own. A tap on the empty cell of a checkbox checks it, as no box shows there to toggle.
struct BaseInPlaceEditingModifier: ViewModifier {
    let request: BaseEditRequest?
    let actions: BaseViewActions
    @State private var isEditing = false

    func body(content: Content) -> some View {
        #if os(iOS)
        if let request, request.kind != .checkbox, let editing = actions.inPlaceEditing {
            content
                .contentShape(Rectangle())
                .onTapGesture { isEditing = true }
                .accessibilityAction(named: "Edit \(request.displayName)") { isEditing = true }
                .popover(isPresented: $isEditing) {
                    BaseCellInPlaceEditor(request: request, editing: editing)
                        .presentationCompactAdaptation(.popover)
                        .laidOutAsAPanel()
                }
        } else if let request, actions.inPlaceEditing != nil, request.currentValue == .null {
            content
                .contentShape(Rectangle())
                .onTapGesture { actions.toggleCheckbox(request, false) }
                .accessibilityAction(named: "Check \(request.displayName)") { actions.toggleCheckbox(request, false) }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if os(iOS)
struct BaseCellInPlaceEditor: View {
    let request: BaseEditRequest
    let editing: BaseInPlaceEditing
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BasePropertyDraft
    @State private var loadedDraft: BasePropertyDraft
    /// Whether the note's own text for the value was looked up. Nothing is typed or picked before: it would be saved in the
    /// form the base evaluated, a link without its `!` or a date in another form.
    @State private var isWrittenValueRead = false
    /// The items of a list the field began with; nil for any other value.
    @State private var loadedItems: BaseFrontmatterNode?
    @State private var listedValues: [BaseCountedChoice] = []
    @State private var isNumberInvalid = false
    @State private var isCommitted = false
    @FocusState private var isFieldFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(request: BaseEditRequest, editing: BaseInPlaceEditing) {
        self.request = request
        self.editing = editing
        let initialDraft = BasePropertyDraft(kind: request.kind, currentValue: request.currentValue)
        _draft = State(initialValue: initialDraft)
        _loadedDraft = State(initialValue: initialDraft)
    }

    var body: some View {
        // At the accessibility text sizes the editor scrolls: above the keyboard the popover cut the value choices off at
        // its bottom edge (checked at the largest text size, 2026-12-02). Decided by the text size alone, not by the room
        // left, so the keyboard coming up never rebuilds the field it is typing into.
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView { editorWithTitle }.scrollBounceBehavior(.basedOnSize)
            } else {
                editorWithTitle
            }
        }
        .frame(width: 320)
        .task { await loadWrittenValue() }
        .onDisappear(perform: commitOnClose)
    }

    private var editorWithTitle: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(request.displayName).font(.headline)
                Spacer()
                Button("Done", action: commit).fontWeight(.semibold).frame(minHeight: 44)
            }
            editor
        }
        .padding(16)
    }

    @ViewBuilder private var editor: some View {
        if let readOnlyReason = draft.readOnlyReason {
            Text(readOnlyReason).font(.callout).foregroundStyle(.secondary)
        } else {
            switch request.kind {
            case .date, .dateTime:
                DatePicker(request.displayName, selection: Binding(get: { draft.date }, set: { date in draft.date = date; draft.hasDate = true }),
                           displayedComponents: request.kind == .date ? [.date] : [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.calendar, .vaultDays)
                    .disabled(!isWrittenValueRead)
                Button("Clear Date", systemImage: "xmark.circle", role: .destructive) { draft.hasDate = false; commit() }
                    .frame(minHeight: 44)
            case .number:
                field("Number", keyboard: .numbersAndPunctuation)
                if isNumberInvalid { Text("Enter a number, or leave it empty.").font(.caption).foregroundStyle(.red) }
            case .text, .list, .checkbox:
                field(request.kind == .list ? "One value per line" : "Value", keyboard: .default)
                valueChoices
            }
        }
    }

    @ViewBuilder private func field(_ prompt: String, keyboard: UIKeyboardType) -> some View {
        // One line shows a line break as a space, and gives the text back without it once something is typed.
        let takesSeveralLines = request.kind == .list || PropertyFieldLines.holdsSeveral(loadedDraft.text)
        if isWrittenValueRead {
            TextField(prompt, text: $draft.text, axis: takesSeveralLines ? .vertical : .horizontal)
                .textFieldStyle(.roundedBorder)
                .keyboardType(keyboard)
                .literalTextEntry()
                .lineLimit(takesSeveralLines ? 1...6 : 1...1)
                .focused($isFieldFocused)
                .submitLabel(.done)
                .onSubmit(commit)
                .onAppear { isFieldFocused = true }
        } else {
            TextField(prompt, text: .constant(draft.text)).textFieldStyle(.roundedBorder).disabled(true)
        }
    }

    /// The vault's values for the property, most used first: one tap chooses one, as a choice list would.
    @ViewBuilder private var valueChoices: some View {
        // Every value while the field still shows the note's own; the matching ones once it is being changed.
        let typed = request.kind == .list || draft == loadedDraft ? "" : draft.text.trimmingCharacters(in: .whitespaces)
        let shown = listedValues.filter { listed in typed.isEmpty || listed.text.range(of: typed, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        if !shown.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shown.prefix(12)) { listed in
                        Button(listed.text) { choose(listed.text) }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private func choose(_ text: String) {
        if request.kind == .list {
            let lines = draft.text.split(whereSeparator: \.isNewline).map(String.init).filter { line in !line.trimmingCharacters(in: .whitespaces).isEmpty }
            draft.text = (lines + [text]).joined(separator: "\n")
        } else {
            draft.text = text
            commit()
        }
    }

    private func loadWrittenValue() async {
        // The value as the note writes it keeps a link's or a date's exact form when it is saved unchanged around it.
        if let writtenNode = await editing.writtenNode(request), draft == loadedDraft {
            let writtenDraft = BasePropertyDraft(kind: request.kind, currentValue: request.currentValue, writtenNode: writtenNode)
            draft = writtenDraft
            loadedDraft = writtenDraft
        }
        // The draft is that of the note, or the base's where the note's items could not be read one by one.
        if case .list(let items)?? = loadedDraft.editedValue(kind: request.kind) {
            loadedItems = .sequence(items.map { item in .scalar(text: item, isPlain: false) })
        }
        isWrittenValueRead = true
        // The vault's values take longer to count, and typing does not wait for them.
        if case .note(let name) = request.property, request.kind != .date, request.kind != .dateTime, request.kind != .number {
            listedValues = await editing.valueChoices(name)
        }
    }

    /// Done and Return: saves what changed, once, and closes the editor. An invalid number stays in the field with its
    /// message, to be corrected.
    private func commit() {
        guard !isCommitted else { return }
        guard draft.readOnlyReason == nil, draft.needsSaving(comparedTo: loadedDraft) else { isCommitted = true; dismiss(); return }
        guard let value = draft.editedValue(kind: request.kind) else { isNumberInvalid = true; return }
        isCommitted = true
        save(value)
        dismiss()
    }

    /// The editor closed by a tap elsewhere: a valid change is saved; an invalid number is never written, and the note
    /// keeps the value it had.
    private func commitOnClose() {
        guard !isCommitted else { return }
        isCommitted = true
        guard draft.readOnlyReason == nil, draft.needsSaving(comparedTo: loadedDraft), let value = draft.editedValue(kind: request.kind) else { return }
        save(value)
    }

    private func save(_ value: PropertyValue?) {
        var request = request
        request.editedFrom = loadedItems
        let editing = editing
        Task { [request] in _ = await editing.save(request, value) }
    }
}
#endif
