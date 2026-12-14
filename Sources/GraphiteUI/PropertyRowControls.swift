/**
 * File: PropertyRowControls.swift
 * -------------------------------
 * Layer: UI
 * Description: The controls of a property row beyond its value: one menu of the property (Rename, its type in every
 *              note, Move Up and Move Down, Clear Value, Remove), on the type icon's tap and the row's right click on
 *              the Mac; on the phone also a date chip that opens a calendar and can clear the
 *              date, Change and Remove on the icon and the cover, and whether the row is calm or open for editing.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 14/12/2026
 */

import SwiftUI
import GraphiteCore

/// What an editable row of the panel needs beyond its value: its menu's actions on every device, and on the phone its
/// keyboard requests, its calm or open look and the icon's and the cover's Change.
struct PropertyRowControls {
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
    /// Calm as in Reading or open for editing (`PropertyRowsMode`); always open on the iPad and the Mac.
    var presentation = PropertyRowPresentation.editing
    /// Opens this row for editing; the panel's other rows go calm.
    var activate: () -> Void = {}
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

/// The property's menu: Rename, its kind in every note with the kinds' icons in the same menu, Move Up and Move Down,
/// Clear Value, and Remove, which acts at once (Undo takes it back). The type icon's tap on every device and the row's
/// right click on the Mac.
struct PropertyNameMenuItems: View {
    let property: NoteProperty
    let currentKind: PropertyKind?
    let controls: PropertyRowControls
    let commit: (PropertyValue) -> Void
    let remove: () -> Void
    let beginRenaming: () -> Void

    var body: some View {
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
            #if os(macOS)
            // A control group is a "Move Up / Move Down" submenu on the Mac; plain items there.
            Divider()
            moveButtons
            Divider()
            #else
            ControlGroup { moveButtons }
            #endif
        }
        if let clearedValue = property.value.cleared {
            // The value goes, the property and its type stay: a date picker cannot be emptied otherwise on the iPad and the Mac.
            Button("Clear Value", systemImage: "eraser") { commit(clearedValue) }
        }
        Button("Remove", systemImage: "trash", role: .destructive, action: remove)
    }

    @ViewBuilder private var moveButtons: some View {
        Button("Move Up", systemImage: "arrow.up") { controls.moveUp?() }.disabled(controls.moveUp == nil)
        Button("Move Down", systemImage: "arrow.down") { controls.moveDown?() }.disabled(controls.moveDown == nil)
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

extension PropertyValue {
    /// The value with nothing in it and of the same kind where that kind has an empty form (an empty list); nil when
    /// there is nothing to clear, and for a checkbox and nested YAML, which have no empty form.
    var cleared: PropertyValue? {
        switch self {
        case .list(let items): items.isEmpty ? nil : .list([])
        case .text, .number, .date, .dateTime: displayText.isEmpty ? nil : .empty
        case .empty, .checkbox, .unsupported: nil
        }
    }
}

/// A date as a chip ("14 Mar 2027"), which opens a calendar where the date is changed in place or cleared: the phone's
/// and the Mac's dates (the Mac's date field read "17.12.2026" in a box, 2026-12-14), and an empty date everywhere.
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
                .frame(minHeight: Self.minimumTargetHeight)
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
                    .keyboardShortcut(.defaultAction)
            }
            .frame(minHeight: Self.minimumTargetHeight)
        }
        #if os(macOS)
        .padding(12)
        .fixedSize() // The Mac's calendar is small; the popover fits it rather than a phone's width.
        #else
        .padding(16)
        .frame(width: 330)
        #endif
    }

    /// A finger's 44 points on the iPhone and the iPad; the Mac's rows keep their height.
    private static var minimumTargetHeight: CGFloat? {
        #if os(macOS)
        nil
        #else
        44
        #endif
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
        // A date property without its date, as Clear Value leaves it, keeps its icon.
        case .empty where declaredType == .date: "calendar"
        case .empty where declaredType == .datetime: "clock"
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

    /// A date property without its date, when the vault types it as a date: a chip, "Add Date", that opens a calendar,
    /// on every device, rather than a field to type a date into. Nil for any other value.
    static func emptyDateEditor(for property: NoteProperty, declaredType: PropertyType?, commit: @escaping (PropertyValue) -> Void) -> PropertyDateChip? {
        guard case .empty = property.value else { return nil }
        switch declaredType {
        case .date: return PropertyDateChip(dateText: nil, includesTime: false, commit: commit)
        case .datetime: return PropertyDateChip(dateText: nil, includesTime: true, commit: commit)
        case .text, .multitext, .number, .checkbox, .tags, .aliases, nil: return nil
        }
    }

    /// The phone's controls for a date and a checkbox: a chip that opens a calendar, which can also clear the date,
    /// and a switch.
    static func phoneValueEditor(for property: NoteProperty, declaredType: PropertyType?, commit: @escaping (PropertyValue) -> Void) -> AnyView? {
        switch property.value {
        // A date the calendar cannot show, such as `2026-02-30`, stays text to fix.
        case .date(let dateText) where dateText.isEmpty || PropertyDateText.parse(dateText) != nil:
            AnyView(PropertyDateChip(dateText: dateText, includesTime: false, commit: commit))
        case .dateTime(let dateText) where dateText.isEmpty || PropertyDateText.parse(dateText) != nil:
            AnyView(PropertyDateChip(dateText: dateText, includesTime: true, commit: commit))
        case .checkbox(let isChecked):
            AnyView(Toggle(property.key, isOn: Binding(get: { isChecked }, set: { isOn in commit(.checkbox(isOn)) })).labelsHidden())
        case .empty, .text, .list, .number, .date, .dateTime, .unsupported: nil
        }
    }

    /// The text a value shows while the panel only shows the note; nil for values drawn the same either way (links,
    /// lists, dates, checkboxes, nested YAML).
    static func readOnlyText(of value: PropertyValue) -> String? {
        switch value {
        // A text with any link draws its links in the reading view too (an address was plain text there until 2026-12-14).
        case .text(let text): PropertyItems.linkTarget(in: text) == nil && !PropertyTextLinks.containsLink(text) ? text : nil
        case .empty, .number: value.displayText
        case .list, .checkbox, .date, .dateTime, .unsupported: nil
        }
    }
}
