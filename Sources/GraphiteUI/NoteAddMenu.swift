/**
 * File: NoteAddMenu.swift
 * -----------------------
 * Layer: UI
 * Description: The iPhone's Add menu, the first button of the bar above the keyboard: one menu of one level that opens
 *              iOS's own pickers (Photos, the camera, the document scanner, Files) and inserts a link, a table or a
 *              drawing. The same entries open a `/` list and the reading view's Add.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 01/12/2026
 */

import Foundation

/// One entry of the iPhone's Add menu. Each opens a system picker or runs an insertion the
/// editor already has; none opens a submenu.
enum NoteAddMenuEntry: CaseIterable, Equatable {
    case photos, takePhoto, scanDocument, files
    case linkToNote, table, base, drawing

    var title: String {
        switch self {
        case .photos: "Photos"
        case .takePhoto: "Take Photo"
        case .scanDocument: "Scan Document"
        case .files: "Files"
        case .linkToNote: "Link to Note"
        case .table: "Table"
        case .base: "Base"
        case .drawing: "Drawing"
        }
    }

    var systemImage: String {
        switch self {
        case .photos: "photo.on.rectangle"
        case .takePhoto: "camera"
        case .scanDocument: "doc.viewfinder"
        case .files: "folder"
        case .linkToNote: "link"
        case .table: "tablecells"
        case .base: "tablecells.badge.ellipsis"
        case .drawing: "pencil.tip.crop.circle.badge.plus"
        }
    }

    /// The menu's sections, in order, with a divider between them: what comes from outside the
    /// note (pictures, scans and files), then what is written into it. An entry whose action the
    /// pane does not offer is left out: Take Photo and Scan Document where there is no camera (the
    /// simulator), Drawing while the Drawings feature is off.
    static func sections(for actions: EditorActions) -> [[NoteAddMenuEntry]] {
        let fromOutside: [NoteAddMenuEntry] = [
            actions.choosePhoto.map { _ in .photos },
            actions.takePhoto.map { _ in .takePhoto },
            actions.scanDocument.map { _ in .scanDocument },
            actions.attach.map { _ in .files },
        ].compactMap { entry in entry }
        let writtenIn: [NoteAddMenuEntry] = [.linkToNote, .table] + (actions.offersBase ? [.base] : [])
            + (actions.draw == nil ? [] : [.drawing])
        return [fromOutside, writtenIn].filter { section in !section.isEmpty }
    }

    /// The item of the note's Insert menu that does what this entry does: the phone's `/` list
    /// shows this entry, first, in its place.
    var insertMenuTitle: String {
        switch self {
        case .photos: "Photo Library…"
        case .takePhoto: "Take Photo…"
        case .scanDocument: "Scan Document…"
        case .files: "Attachment…"
        case .linkToNote: "Link to Note…"
        case .table: "Table"
        case .base: "Base"
        case .drawing: "Draw"
        }
    }

    /// Opens the entry's picker from `actions`, or inserts through `insertLink` (`[[`, where the
    /// link suggestions open), `insertTable` and `insertBase`.
    @MainActor func perform(actions: EditorActions, insertLink: () -> Void, insertTable: () -> Void, insertBase: () -> Void) {
        switch self {
        case .photos: actions.choosePhoto?()
        case .takePhoto: actions.takePhoto?()
        case .scanDocument: actions.scanDocument?()
        case .files: actions.attach?()
        case .linkToNote: insertLink()
        case .table: insertTable()
        case .base: insertBase()
        case .drawing: actions.draw?()
        }
    }

    /// The first entries of a `/` list on the phone: the Add menu's, in its order, each run once
    /// the `/query` is taken out, so typing `/` offers what the Add button offers.
    @MainActor static func slashEntries(for actions: EditorActions, perform: @escaping @MainActor (NoteAddMenuEntry) -> Void) -> [SlashCommandEntry] {
        sections(for: actions).joined().map { entry in
            SlashCommandEntry(identifier: "add-" + entry.title, title: entry.title, systemImage: entry.systemImage, action: .command({ perform(entry) }))
        }
    }

    /// The Insert menu's items the phone's `/` list leaves out, as its Add entries do the same.
    static var insertMenuTitlesReplacedOnThePhone: Set<String> { Set(allCases.map(\.insertMenuTitle)) }
}

#if canImport(UIKit)
import UIKit

/// The Add button of the iPhone's keyboard bar (`PhoneKeyboardBar`).
@MainActor
enum NoteAddMenuButton {
    /// The Add button: tinted with the accent colour as the bar's primary action, a menu of
    /// one level when tapped.
    static func make(actions: EditorActions, run: @escaping (EditorCommand) -> Void, inserted: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "plus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .regular))
        configuration.baseForegroundColor = .tintColor
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = "Add"
        button.accessibilityHint = "Adds photos, files, a scan, a link, a table, a base or a drawing."
        button.toolTip = "Add"
        button.showsMenuAsPrimaryAction = true
        // Photos stays at the top, as listed, though the menu opens upwards from the keyboard.
        button.preferredMenuElementOrder = .fixed
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44), button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        button.menu = addMenu(actions: actions, run: run, inserted: inserted)
        return button
    }

    /// The Add menu for the pane's current actions: its sections one after another, divided by
    /// a line, never nested.
    static func addMenu(actions: EditorActions, run: @escaping (EditorCommand) -> Void, inserted: @escaping () -> Void) -> UIMenu {
        let sections = NoteAddMenuEntry.sections(for: actions).map { entries in
            UIMenu(options: .displayInline, children: entries.map { entry in
                UIAction(title: entry.title, image: UIImage(systemName: entry.systemImage)) { _ in
                    perform(entry, actions: actions, run: run, inserted: inserted)
                }
            })
        }
        return UIMenu(title: "", children: sections)
    }

    private static func perform(_ entry: NoteAddMenuEntry, actions: EditorActions, run: (EditorCommand) -> Void, inserted: () -> Void) {
        // `[[` with the cursor inside, where the link suggestions list the vault's notes.
        entry.perform(actions: actions, insertLink: { run(.insertWikilink) }, insertTable: {
            run(.insertTable)
            inserted()
        }, insertBase: {
            run(.insertBase)
            inserted()
        })
    }
}
#endif
