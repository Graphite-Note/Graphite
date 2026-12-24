/**
 * File: PropertyChoiceValue.swift
 * -------------------------------
 * Layer: UI
 * Description: A Select or Status value in the Properties panel: a coloured chip that opens the property's choices, where
 *              one is picked, a new one is added, and a choice's colour is changed (any colour through the rainbow
 *              swatch) or the choice removed. The note keeps
 *              the value as plain text.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// A value as a chip in its choice's colour; a value that is not one of the choices is grey.
struct PropertyChoiceChip: View {
    let text: String
    let color: PropertyChoiceColor

    var body: some View {
        Text(text)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.shownColor.opacity(0.24), in: Capsule())
            .overlay(Capsule().strokeBorder(color.shownColor.opacity(0.45), lineWidth: 1))
    }
}

/// The value's chip, which opens the choices in a popover.
struct PropertyChoiceValue: View {
    let value: String
    let choiceSet: PropertyChoiceSet
    let isEditable: Bool
    @Binding var isPicking: Bool
    /// Writes the chosen text into the note; `.empty` clears it.
    let commit: (PropertyValue) -> Void
    /// Changes the property's choices in the vault's choices file, as they are there by then.
    let changeChoices: (_ change: @escaping @Sendable (PropertyChoiceSet) -> PropertyChoiceSet) -> Void

    var body: some View {
        Button { isPicking = true } label: {
            Group {
                if value.isEmpty {
                    Text(choiceSet.style == .status ? "Set Status" : "Choose").foregroundStyle(.secondary)
                } else {
                    PropertyChoiceChip(text: value, color: choiceSet.choice(for: value)?.color ?? .gray)
                }
            }
            .frame(minHeight: GraphiteChrome.minimumTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEditable)
        .accessibilityLabel(value.isEmpty ? "No value" : value)
        .accessibilityHint("Shows the choices")
        .popover(isPresented: $isPicking) {
            PropertyChoicePicker(value: value, choiceSet: choiceSet, changeChoices: changeChoices) { chosen in
                commit(chosen.map(PropertyValue.text) ?? .empty)
                isPicking = false
            }
            .presentationCompactAdaptation(.popover)
            .laidOutAsAPanel()
        }
    }
}

/// The choices of one property: a tap picks one, the field below adds one, and the circle beside a choice shows its
/// colours and Remove.
struct PropertyChoicePicker: View {
    let value: String
    let choiceSet: PropertyChoiceSet
    let changeChoices: (_ change: @escaping @Sendable (PropertyChoiceSet) -> PropertyChoiceSet) -> Void
    /// Nil clears the value.
    let choose: (String?) -> Void
    @State private var newChoice = ""
    @State private var editedChoice: String?
    @FocusState private var isNewChoiceFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(choiceSet.choices, id: \.value) { choice in row(for: choice) }
                }
            }
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Image(systemName: "plus").foregroundStyle(.secondary)
                TextField("New Choice", text: $newChoice).literalTextEntry().focused($isNewChoiceFocused).submitLabel(.done).onSubmit(addNewChoice)
            }
            .frame(minHeight: GraphiteChrome.minimumTarget)
            if !value.isEmpty {
                Button("Clear", role: .destructive) { choose(nil) }.frame(minHeight: GraphiteChrome.minimumTarget)
            }
        }
        .padding(12)
        .frame(width: 340)
    }

    @ViewBuilder private func row(for choice: PropertyChoice) -> some View {
        let isChosen = choice.value.caseInsensitiveCompare(value) == .orderedSame
        HStack(spacing: 8) {
            Button { choose(choice.value) } label: {
                HStack {
                    PropertyChoiceChip(text: choice.value, color: choice.color)
                    Spacer(minLength: 4)
                    if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .frame(minHeight: GraphiteChrome.minimumTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            Button { editedChoice = editedChoice == choice.value ? nil : choice.value } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
                    .frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(choice.value)")
        }
        if editedChoice == choice.value { colorRow(for: choice) }
    }

    /// The colours to give the choice, and Remove, which leaves the value in notes that have it as plain text.
    private func colorRow(for choice: PropertyChoice) -> some View {
        HStack(spacing: 2) {
            ForEach(Self.shownColors(chosen: choice.color), id: \.name) { color in
                Button { recolor(choice, to: color) } label: {
                    Circle().fill(color.shownColor).frame(width: 22, height: 22)
                        .overlay { if color == choice.color { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.white) } }
                        .frame(width: 26, height: GraphiteChrome.minimumTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.title)
                .accessibilityAddTraits(color == choice.color ? .isSelected : [])
            }
            OtherColorSwatch(title: "Other Color…", startingHex: Self.customHex(of: choice.color), diameter: 22) { hex in
                recolor(choice, to: PropertyChoiceColor(name: hex))
            }
            .frame(width: 26, height: GraphiteChrome.minimumTarget)
            Spacer(minLength: 0)
            Button(role: .destructive) { remove(choice) } label: {
                Image(systemName: "trash").frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
            }
                .buttonStyle(.plain).foregroundStyle(.red).accessibilityLabel("Remove \(choice.value)")
        }
    }

    private func addNewChoice() {
        let trimmed = newChoice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        newChoice = ""
        if choiceSet.choice(for: trimmed) == nil { changeChoices { choices in choices.adding(trimmed) } }
        choose(choiceSet.choice(for: trimmed)?.value ?? trimmed)
    }

    /// Notion's nine colours, then the choice's own colour when it was picked and is none of them.
    static func shownColors(chosen: PropertyChoiceColor) -> [PropertyChoiceColor] {
        guard case .custom = chosen else { return PropertyChoiceColor.offered }
        return PropertyChoiceColor.offered + [chosen]
    }

    /// The colour the picker starts on: the choice's own when it was picked.
    private static func customHex(of color: PropertyChoiceColor) -> String? {
        guard case .custom(let hex) = color else { return nil }
        return hex
    }

    private func recolor(_ choice: PropertyChoice, to color: PropertyChoiceColor) {
        changeChoices { choices in choices.recoloring(choice.value, to: color) }
    }

    private func remove(_ choice: PropertyChoice) {
        editedChoice = nil
        changeChoices { choices in choices.removing(choice.value) }
    }
}
