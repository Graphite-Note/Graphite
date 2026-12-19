/**
 * File: EditorMenuEntries.swift
 * -----------------------------
 * Layer: UI
 * Description: The editor's Format and Insert menus as SwiftUI menus (toolbar and Mac menu bar), drawn from the
 *              same entries as the context menu, and the place the focused note leaves them for the menu bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI
import Observation

/// Draws `EditorContextMenuEntry` values as the items of a SwiftUI menu: actions as buttons,
/// submenus as menus, and groups set apart from what comes before them by a divider.
struct EditorMenuEntriesView: View {
    let entries: [EditorContextMenuEntry]
    /// Draws each submenu as a titled section of this menu: the phone's note menu (•••) already shows these entries in
    /// its Format submenu, and a submenu inside a submenu is hard to find on a phone.
    var showsSubmenusInline = false

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { entryIndex, entry in
            switch entry.content {
            case .action(let isEnabled, let perform):
                Button(action: perform) {
                    if let highlightSwatch = entry.highlightSwatch {
                        Label { Text(entry.title) } icon: { highlightSwatch.swatchSwiftUIImage }
                    } else if let swatchHex = entry.swatchHex {
                        Label { Text(entry.title) } icon: { ColorSwatch.image(hex: swatchHex) }
                    } else if let systemImage = entry.systemImage {
                        MenuItemLabel(title: entry.title, systemImage: systemImage)
                    } else {
                        Text(entry.title)
                    }
                }
                .disabled(!isEnabled)
            case .submenu(let submenuEntries) where showsSubmenusInline:
                Section(entry.title) { EditorMenuEntriesView(entries: submenuEntries) }
            case .submenu(let submenuEntries):
                Menu {
                    EditorMenuEntriesView(entries: submenuEntries)
                } label: {
                    if let systemImage = entry.systemImage { MenuItemLabel(title: entry.title, systemImage: systemImage) } else { Text(entry.title) }
                }
            case .group(let groupEntries):
                if entryIndex > 0 { Divider() }
                EditorMenuEntriesView(entries: groupEntries, showsSubmenusInline: showsSubmenusInline)
            }
        }
    }
}

/// The items of the Format and Insert menus of the menu bar, made for the note being edited.
struct EditorMenuEntries {
    let format: [EditorContextMenuEntry]
    let insert: [EditorContextMenuEntry]

    /// The menus' items with nothing to act on, which the menu bar shows dimmed while no note is being edited.
    @MainActor static var withoutANote: EditorMenuEntries { withoutANote(colors: nil) }

    /// - Parameter colors: The vault's palette while the Colors feature is on, so Format keeps its dimmed Color menu as the
    ///   Format menu of a note being edited has it; nil while the feature is off, which has no Color menu.
    @MainActor static func withoutANote(colors: [PaletteColor]?) -> EditorMenuEntries {
        let actions = EditorContextMenuActions(run: { _ in }, noteState: { ("" as NSString, NSRange(location: 0, length: 0)) }, apply: { _ in },
                                               insertBlock: { _ in }, colors: colors, insertColor: { _, _ in }, linkToNote: {}, template: nil)
        return EditorMenuEntries(format: EditorContextMenuContent.formatMenuEntries(actions: actions),
                                 insert: EditorContextMenuContent.insertMenuEntries(actions: actions, editorActions: EditorActions()))
    }
}

/// The note being edited in the focused side of the window. The menu bar, which sits outside
/// every pane, asks it for the Format and Insert menus; nothing is registered while the focused
/// side shows no note or reads one, which dims both menus.
@MainActor
@Observable
final class EditorMenuRegistry {
    private struct Registration {
        let tabID: UUID
        let makeEntries: () -> EditorMenuEntries
    }

    private var registration: Registration?

    /// The menus' items for the registered note; nil when no note is being edited.
    var entries: EditorMenuEntries? { registration?.makeEntries() }

    /// A tab's note pane takes over, as it is focused and shows the note for editing.
    func register(tabID: UUID, makeEntries: @escaping () -> EditorMenuEntries) {
        registration = Registration(tabID: tabID, makeEntries: makeEntries)
    }

    /// A tab's pane lets go; another pane that registered since keeps its menus.
    func unregister(tabID: UUID) {
        guard registration?.tabID == tabID else { return }
        registration = nil
    }
}

/// What the Format and Insert menus of the menu bar depend on in a note's pane: when it changes,
/// the pane makes them again.
struct EditorMenuRegistrationKey: Equatable {
    var isEditingInFocusedSide: Bool
    var session: ObjectIdentifier
    var colors: [PaletteColor]?
    var offersTemplates: Bool
    var offersProperties = false
}
