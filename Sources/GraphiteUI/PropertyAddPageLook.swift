/**
 * File: PropertyAddPageLook.swift
 * -------------------------------
 * Layer: UI
 * Description: The icon and the cover as kinds of the phone's Add Property sheet and of the Mac's and the iPad's Add
 *              Property field, like any other kind: offered while the note has none, found by their names as they are
 *              typed, and written where Graphite and the cover plugins read them (`icon`, `banner`) through the icon picker
 *              and the cover's picture pickers.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// A property Graphite draws above the title rather than as a row of the Properties panel.
enum PageLookKind: CaseIterable, Identifiable, Hashable {
    case icon, cover

    var id: Self { self }

    var title: String {
        switch self {
        case .icon: "Icon"
        case .cover: "Banner"
        }
    }

    var systemImage: String {
        switch self {
        case .icon: "face.smiling"
        case .cover: "photo.artframe"
        }
    }

    /// What it is, under its name in the sheet.
    var subtitle: String {
        switch self {
        case .icon: "An emoji or a picture above the title"
        case .cover: "A picture across the top of the note"
        }
    }

    /// The property it is written as.
    var propertyKey: String {
        switch self {
        case .icon: NoteIcon.propertyKey
        case .cover: NoteBanner.propertyKey
        }
    }

    /// The words typed in the sheet's field that find it: its title, its property and what people call it.
    private var names: [String] {
        switch self {
        case .icon: ["icon", "emoji"]
        case .cover: ["banner", "cover"]
        }
    }

    /// Whether the sheet lists it for `typed`: always while nothing is typed, else when one of its names starts with it.
    func isFound(by typed: String) -> Bool {
        let query = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return query.isEmpty || names.contains { name in name.hasPrefix(query) }
    }

    /// Whether `typed` is exactly one of its names, so Return chooses it instead of adding a text property of that name.
    func isNamed(_ typed: String) -> Bool {
        names.contains(typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// The kinds a note with `properties` can still be given: those it has no value for.
    static func offered(for properties: [NoteProperty]) -> [PageLookKind] {
        allCases.filter { kind in
            !properties.contains { property in
                property.key.caseInsensitiveCompare(kind.propertyKey) == .orderedSame && !property.value.displayText.isEmpty
            }
        }
    }
}

/// What the Add Property sheet hands back.
enum PropertyAddChoice: Equatable {
    /// A property of its own name and kind, written in the Properties panel.
    case property(PropertyAddition)
    /// Every property of a set the note does not have yet.
    case set(PropertySet)
    /// The icon picker, whose choice becomes the note's `icon`.
    case icon
    /// The picker of `source`, whose picture becomes the note's `banner`.
    case cover(NoteCoverSource)

    /// What choosing `kind` does; a cover from Return, which names no place, comes from where `device` keeps most pictures.
    init(_ kind: PageLookKind, coverSource: NoteCoverSource = .chosenByReturn(on: .phone)) {
        switch kind {
        case .icon: self = .icon
        case .cover: self = .cover(coverSource)
        }
    }
}

extension NoteCoverSource {
    /// Where Return on the cover's name looks for its picture: Photos on the phone and the iPad, where most covers are,
    /// and the Mac's files (an Open panel), where a Mac keeps its pictures.
    static func chosenByReturn(on device: SettingsDevice) -> NoteCoverSource {
        device == .mac ? .files : .photos
    }
}

extension PropertyAddRows {
    /// What Return in the Mac's and the iPad's name field chooses before anything else: the icon or the cover whose name was
    /// typed, while the note can still be given it. Nil leaves Return to the suggestion moved to or the name typed.
    static func pageLookChoice(typed: String, pageLooks: [PageLookKind], on device: SettingsDevice) -> PropertyAddChoice? {
        pageLooks.first { kind in kind.isNamed(typed) }.map { kind in PropertyAddChoice(kind, coverSource: .chosenByReturn(on: device)) }
    }
}

/// A kind's chip in the sheet's row of kinds.
struct PropertyKindChipLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline)
            .padding(.horizontal, Self.horizontalPadding).frame(minHeight: Self.height)
            .background(.quaternary, in: Capsule())
            .frame(minHeight: GraphiteChrome.minimumTarget)
            .contentShape(Rectangle())
    }

    /// A finger's chip on a touch screen; on the Mac, as high as a control beside a field.
    #if os(macOS)
    static let height: CGFloat = 22
    static let horizontalPadding: CGFloat = 9
    #else
    static let height: CGFloat = 36
    static let horizontalPadding: CGFloat = 12
    #endif
}

/// The icon's or the cover's chip after the other kinds: the icon opens its picker, the cover a menu of where its
/// picture comes from, one level deep.
struct PropertyAddPageLookChip: View {
    let kind: PageLookKind
    let choose: (PropertyAddChoice) -> Void

    var body: some View {
        switch kind {
        case .icon:
            Button { choose(.icon) } label: { PropertyKindChipLabel(title: kind.title, systemImage: kind.systemImage) }
                .buttonStyle(.plain)
                .accessibilityLabel("Add an Icon")
        case .cover:
            Menu {
                PropertyAddCoverSources(choose: choose)
            } label: {
                PropertyKindChipLabel(title: kind.title, systemImage: kind.systemImage)
            }
            .plainMenuLabel()
            .accessibilityLabel("Add a Banner")
        }
    }
}

/// The icon and the cover under the Mac's and the iPad's Add Property field, as the phone's sheet lists them: those the
/// note can still be given and whose names start with what is typed. The cover's chip opens Photos, Files and From Vault.
struct PropertyAddPageLookChoices: View {
    let kinds: [PageLookKind]
    let choose: (PropertyAddChoice) -> Void

    var body: some View {
        if !kinds.isEmpty {
            HStack(spacing: 6) {
                ForEach(kinds) { kind in PropertyAddPageLookChip(kind: kind, choose: choose) }
            }
            .padding(.top, 6)
            .help("Adds the note's icon or banner, drawn above its title")
        }
    }
}

/// The icon or the cover listed with the vault's names, with what it is under its name.
struct PropertyAddPageLookRow: View {
    let kind: PageLookKind
    let choose: (PropertyAddChoice) -> Void

    var body: some View {
        switch kind {
        case .icon:
            Button { choose(.icon) } label: { label }.buttonStyle(.plain)
        case .cover:
            Menu { PropertyAddCoverSources(choose: choose) } label: { label }.buttonStyle(.plain)
        }
    }

    private var label: some View {
        HStack(spacing: 12) {
            Image(systemName: kind.systemImage).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).foregroundStyle(.primary)
                Text(kind.subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: GraphiteChrome.minimumTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Where a cover's picture comes from: Photos, Files or the vault.
private struct PropertyAddCoverSources: View {
    let choose: (PropertyAddChoice) -> Void

    var body: some View {
        ForEach(NoteCoverSource.allCases) { source in
            Button(source.title, systemImage: source.systemImage) { choose(.cover(source)) }
        }
    }
}
