/**
 * File: PropertyRowPhoneControls.swift
 * ------------------------------------
 * Layer: UI
 * Description: The phone's controls of a property row: one menu on its name (Rename, Change Type, Move, Edit Order,
 *              Remove), a date chip that opens a calendar and can clear the date, and Change and Remove on the icon and
 *              the cover; whether the row is calm, open for editing or showing its grip.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 11/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a row of the panel needs on the phone, beyond what every row has.
struct PropertyRowPhoneControls {
    /// Where the panel asks a row to take the keyboard for its value.
    let entry: PropertyEntryRequest?
    /// The cover's and the icon's Change; nil leaves those rows as other properties.
    let pageLookActions: NoteAdditionActions?
    /// The vault's Select and Status choices.
    var choices: PropertyChoiceAccess? = nil
    /// Gives the property's name a type in every note (`.obsidian/types.json`).
    var setVaultType: (@MainActor (String, PropertyType) -> Void)? = nil
    /// The values the vault's notes give a property, which a new Select starts with.
    var vaultValues: (@MainActor (String, String, [String]) async -> [PropertySuggestions.Suggestion])? = nil
    /// Move Up and Move Down in the property's menu; nil at the first or last place.
    var moveUp: (() -> Void)? = nil
    var moveDown: (() -> Void)? = nil
    /// Calm as in Reading, open for editing, or showing its reorder grip (`PropertyRowsMode`).
    var presentation = PropertyRowPresentation.editing
    /// Opens this row for editing; the panel's other rows go calm.
    var activate: () -> Void = {}
    /// Shows every row's reorder grip (Edit Order); nil when there is nothing to reorder.
    var beginRearranging: (() -> Void)? = nil
    /// Renames the row's property.
    let rename: (String) -> Void

    /// Gives the property `kind` in every note of the vault, as Obsidian's type menu does: `.obsidian/types.json` takes
    /// its type (Obsidian's own, text for a Select or Status), the choices file its choices, and this note's value is
    /// converted when it can be.
    @MainActor func change(_ property: NoteProperty, to kind: PropertyKind, commit: @escaping (PropertyValue) -> Void) {
        if !PropertyKind.hasBuiltInType(property.key) { setVaultType?(property.key, kind.vaultType) }
        if let choices {
            if let style = kind.choiceStyle {
                Task {
                    let used = await vaultValues?(property.key, "", []).map(\.text) ?? []
                    let current = property.value.displayText
                    // A set the vault has keeps its choices and colours; nil when it is already this style.
                    if let set = PropertyChoiceSet.becoming(style, existing: choices.choices(property.key),
                                                            withValues: (current.isEmpty ? [] : [current]) + used) {
                        await choices.save(property.key, set)
                    }
                }
            } else if choices.choices(property.key) != nil {
                Task { await choices.save(property.key, nil) }
            }
        }
        if let convertedValue = PropertyValueKind.converted(property.value, to: kind.valueKind), convertedValue != property.value { commit(convertedValue) }
    }
}

/// The property's type icon and name, which open its menu with one tap: Rename, its kind in every note with the kinds'
/// icons in the same menu, Move Up and Move Down, and Remove, which acts at once (Undo takes it back).
struct PropertyNameMenu<NameLabel: View>: View {
    let property: NoteProperty
    let currentKind: PropertyKind?
    let controls: PropertyRowPhoneControls
    let label: NameLabel
    let commit: (PropertyValue) -> Void
    let remove: () -> Void
    let beginRenaming: () -> Void

    var body: some View {
        Menu {
            Button("Rename", systemImage: "pencil", action: beginRenaming)
            // Nested YAML has no type to change to without losing it.
            if let currentKind {
                Section("Type in Every Note") {
                    Picker("Type in Every Note", selection: Binding(get: { currentKind }, set: { chosenKind in
                        // The kind it has already: nothing is written, the vault's choices included.
                        guard chosenKind != currentKind else { return }
                        controls.change(property, to: chosenKind, commit: commit)
                    })) {
                        ForEach(kinds(from: currentKind)) { kind in Label(kind.title, systemImage: kind.systemImage).tag(kind) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            if controls.moveUp != nil || controls.moveDown != nil {
                ControlGroup {
                    Button("Move Up", systemImage: "arrow.up") { controls.moveUp?() }.disabled(controls.moveUp == nil)
                    Button("Move Down", systemImage: "arrow.down") { controls.moveDown?() }.disabled(controls.moveDown == nil)
                }
                // Every row's grip, to drag several into place, until Done in the panel's heading.
                if let beginRearranging = controls.beginRearranging {
                    Button("Edit Order", systemImage: "arrow.up.arrow.down", action: beginRearranging)
                }
            }
            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
        } label: {
            label.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The kinds the value can take without losing it, the current one included; Select and Status only where the
    /// vault's choices are kept.
    private func kinds(from currentKind: PropertyKind) -> [PropertyKind] {
        PropertyKind.changeable.filter { kind in
            if kind == currentKind { return true }
            if kind.choiceStyle != nil, controls.choices == nil { return false }
            return PropertyValueKind.converted(property.value, to: kind.valueKind) != nil
        }
    }
}

/// A date as a chip ("14 Mar 2027"), which opens a calendar where the date is changed in place or cleared.
struct PropertyDateChip: View {
    /// The stored date; nil or empty for a date property without one.
    let dateText: String?
    let includesTime: Bool
    let commit: (PropertyValue) -> Void
    @State private var isPicking = false

    private var parsedDate: PropertyDateText.ParsedDate? { dateText.flatMap(PropertyDateText.parse) }

    var body: some View {
        Button { isPicking = true } label: {
            Text(parsedDate.map { parsed in PropertyDateChipText.shown(parsed.date, includesTime: parsed.hasTime) } ?? "Add Date")
                .foregroundStyle(parsedDate == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.secondary.opacity(0.16), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPicking) {
            calendar.presentationCompactAdaptation(.popover)
        }
    }

    private var calendar: some View {
        VStack(spacing: 8) {
            DatePicker("Date", selection: Binding(get: { parsedDate?.date ?? .now }, set: { pickedDate in
                commit(PropertyDateChipText.storedValue(for: pickedDate, includesTime: includesTime, replacing: dateText))
            }), displayedComponents: includesTime ? [.date, .hourAndMinute] : [.date])
            .datePickerStyle(.graphical)
            .labelsHidden()
            HStack {
                Button("Clear", role: .destructive) { commit(.empty); isPicking = false }
                    .disabled(parsedDate == nil)
                Spacer()
                Button("Done") { isPicking = false }.fontWeight(.semibold)
            }
            .frame(minHeight: 44)
        }
        .padding(16)
        .frame(width: 330)
    }
}

/// How a date chip shows a date and what a picked date is stored as, in Obsidian's own formats.
enum PropertyDateChipText {
    /// The date as the device's language writes it short, "14 Mar 2027" in British English, with the time when the
    /// value has one.
    static func shown(_ date: Date, includesTime: Bool, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: includesTime ? .shortened : .omitted, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// The value a picked date is stored as: `2027-03-14` for a date, `2027-03-14T09:30` for a date and time. A date
    /// replacing one keeps its written form (a space or `T`, seconds) and the time the picker does not show.
    @MainActor static func storedValue(for pickedDate: Date, includesTime: Bool, replacing originalText: String?) -> PropertyValue {
        if let original = originalText.flatMap(PropertyDateText.parse) {
            let combinedDate = PropertyDateText.combining(pickedDate: pickedDate, original: original.date, pickerShowsTime: includesTime)
            let text = PropertyDateText.text(for: combinedDate, pattern: original.pattern)
            return includesTime ? .dateTime(text) : .date(text)
        }
        let pattern = includesTime ? PropertyDateText.dateTimePattern : PropertyDateText.datePattern
        let text = PropertyDateText.text(for: pickedDate, pattern: pattern)
        return includesTime ? .dateTime(text) : .date(text)
    }
}

/// The icon's and the cover's rows on the phone: the icon itself, or the cover's picture name, opening Change and
/// Remove with one tap.
struct PropertyPageLookValue: View {
    private enum Shown {
        case icon(NoteIcon)
        /// The cover's name, and its vault path for its thumbnail (nil for a picture of the web).
        case cover(name: String, vaultPath: VaultPath?)
    }

    private let shown: Shown
    private let actions: NoteAdditionActions
    private let remove: () -> Void
    @Environment(\.vaultRoot) private var vaultRoot

    /// Nil for any other property, and for an icon or cover Graphite cannot read, which stays a text row to fix.
    init?(property: NoteProperty, actions: NoteAdditionActions, remove: @escaping () -> Void) {
        let key = property.key.lowercased()
        if key == NoteIcon.propertyKey, let icon = NoteIconEditing.icon(in: [property]) {
            shown = .icon(icon)
        } else if key == NoteBanner.propertyKey, let banner = NoteBanner(properties: [property]) {
            switch banner.source {
            case .vaultFile(let linkTarget):
                shown = .cover(name: (linkTarget as NSString).lastPathComponent, vaultPath: try? VaultPath(linkTarget)) // Not a path: the symbol.
            case .webAddress(let address): shown = .cover(name: address.host() ?? address.absoluteString, vaultPath: nil)
            }
        } else {
            return nil
        }
        self.actions = actions
        self.remove = remove
    }

    var body: some View {
        Menu {
            switch shown {
            case .icon:
                Button("Change Emoji", systemImage: "face.smiling", action: actions.addEmoji)
                Button("Remove", systemImage: "trash", role: .destructive, action: remove)
            case .cover:
                Section("Change Cover") {
                    ForEach(NoteCoverSource.allCases) { source in
                        Button(source.title, systemImage: source.systemImage) { actions.addCover(source) }
                    }
                }
                Button("Remove", systemImage: "trash", role: .destructive, action: actions.removeCover)
            }
        } label: {
            label.frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var label: some View {
        switch shown {
        case .icon(let icon):
            NoteIconImage(icon: icon, pointSize: 26).frame(width: 30, height: 30).accessibilityLabel("Emoji")
        case .cover(let name, let vaultPath):
            // The cover itself, small, rather than a photo symbol (2026-12-11).
            Label {
                Text(name).lineLimit(1).truncationMode(.middle)
            } icon: {
                VaultPictureThumbnail(location: vaultPath?.pictureLocation(in: vaultRoot), size: CGSize(width: 48, height: 30))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Cover, \(name)")
        }
    }
}

extension PropertyRow {
    /// Obsidian's icons for each property type, and Graphite's for a Select or Status.
    var typeImage: String {
        if let style = choiceSet?.style, let kind = PropertyKind(value: property.value, declaredType: declaredType, choiceStyle: style) {
            return kind.systemImage
        }
        return switch property.value {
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

    /// The × buttons and the +: always on the iPad and the Mac, on the phone once the row is opened.
    var showsEditingControls: Bool { phoneControls?.presentation.showsEditingControls ?? true }

    /// A property just added and left without a value goes again when its field loses the keyboard, as Notion drops an
    /// empty new property; one written before, even empty, stays.
    func removeIfLeftEmptyAfterAdding(isEmpty: Bool) {
        guard let entry = phoneControls?.entry, entry.takeNewlyAdded(property.key), isEmpty else { return }
        remove()
    }

    /// The property's Select or Status choices, kept by the vault; nil while it is text.
    var choiceSet: PropertyChoiceSet? {
        switch property.value {
        case .text, .empty: suggestions?.choices?.choices(property.key)
        case .list, .number, .checkbox, .date, .dateTime, .unsupported: nil
        }
    }

    /// The phone's controls for a date and a checkbox: a chip that opens a calendar, which can also clear the date,
    /// and a switch. A date property without a date gets the chip too, when the vault types it as a date.
    static func phoneValueEditor(for property: NoteProperty, declaredType: PropertyType?, commit: @escaping (PropertyValue) -> Void) -> AnyView? {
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

    /// The text a value shows while the panel only shows the note; nil for values drawn the same either way (links,
    /// lists, dates, checkboxes, nested YAML).
    static func readOnlyText(of value: PropertyValue) -> String? {
        switch value {
        case .text(let text): PropertyItems.linkTarget(in: text) == nil ? text : nil
        case .empty, .number: value.displayText
        case .list, .checkbox, .date, .dateTime, .unsupported: nil
        }
    }
}
