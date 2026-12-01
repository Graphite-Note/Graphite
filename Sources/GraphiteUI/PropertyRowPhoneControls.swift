/**
 * File: PropertyRowPhoneControls.swift
 * ------------------------------------
 * Layer: UI
 * Description: The phone's controls of a property row: one menu on its name (Rename, Change Type, Remove), a date
 *              chip that opens a calendar and can clear the date, and Change and Remove on the icon and the cover.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

/// What a row of the panel needs on the phone, beyond what every row has.
struct PropertyRowPhoneControls {
    /// Where the panel asks a row to take the keyboard for its value.
    let entry: PropertyEntryRequest?
    /// The cover's and the icon's Change; nil leaves those rows as other properties.
    let pageLookActions: NoteAdditionActions?
    /// Renames the row's property.
    let rename: (String) -> Void
}

/// The property's type icon and name, which open its menu with one tap: Rename, the types to change to with their
/// icons in the same menu, and Remove, which acts at once (Undo takes it back).
struct PropertyNameMenu<NameLabel: View>: View {
    let property: NoteProperty
    let label: NameLabel
    let commit: (PropertyValue) -> Void
    let remove: () -> Void
    let beginRenaming: () -> Void

    var body: some View {
        Menu {
            Button("Rename", systemImage: "pencil", action: beginRenaming)
            // Nested YAML has no type to change to without losing it.
            if let currentKind = PropertyValueKind(property.value) {
                Picker("Change Type", selection: Binding(get: { currentKind }, set: { chosenKind in
                    if let convertedValue = PropertyValueKind.converted(property.value, to: chosenKind) { commit(convertedValue) }
                })) {
                    ForEach(PropertyValueKind.allCases.filter { kind in kind == currentKind || PropertyValueKind.converted(property.value, to: kind) != nil },
                            id: \.self) { kind in
                        Label(kind.title, systemImage: kind.systemImage).tag(kind)
                    }
                }
                .pickerStyle(.inline)
            }
            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
        } label: {
            label.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        case cover(name: String)
    }

    private let shown: Shown
    private let actions: NoteAdditionActions
    private let remove: () -> Void

    /// Nil for any other property, and for an icon or cover Graphite cannot read, which stays a text row to fix.
    init?(property: NoteProperty, actions: NoteAdditionActions, remove: @escaping () -> Void) {
        let key = property.key.lowercased()
        if key == NoteIcon.propertyKey, let icon = NoteIconEditing.icon(in: [property]) {
            shown = .icon(icon)
        } else if key == NoteBanner.propertyKey, let banner = NoteBanner(properties: [property]) {
            switch banner.source {
            case .vaultFile(let linkTarget): shown = .cover(name: (linkTarget as NSString).lastPathComponent)
            case .webAddress(let address): shown = .cover(name: address.host() ?? address.absoluteString)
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
        case .cover(let name):
            Label(name, systemImage: "photo").lineLimit(1).truncationMode(.middle).accessibilityLabel("Cover, \(name)")
        }
    }
}
