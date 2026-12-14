/**
 * File: NoteAddMenu.swift
 * -----------------------
 * Layer: UI
 * Description: The iPhone's Add menu, behind Attach, the first button of the bar above the keyboard: one menu of one
 *              level that opens iOS's own pickers (Photos, the camera, the document scanner, Files) and inserts a link,
 *              a table or a drawing. The same entries open a `/` list and the reading view's Add.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 03/12/2026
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

    /// The Insert menu's item that writes a new base into the note as a ```base block, which Base… no longer does.
    static let newInlineBaseTitle = "New Inline Base"

    /// The item of the note's Insert menu that does what this entry does: the phone's `/` list shows this entry, first, in its
    /// place. On a phone the item is named as the Add menu names it, so one action has one name wherever the person meets it
    /// (the Add menu said Photos, Files and Drawing where Insert said Photo Library…, Attachment… and Draw: the iPhone review
    /// of 2026-12-03); the iPad and the Mac keep the Insert menu's own names, with the ellipses their menus use.
    @MainActor var insertMenuTitle: String { insertMenuTitle(on: .current) }

    func insertMenuTitle(on device: SettingsDevice) -> String {
        device == .phone ? title : desktopInsertMenuTitle
    }

    private var desktopInsertMenuTitle: String {
        switch self {
        case .photos: "Photo Library…"
        case .takePhoto: "Take Photo…"
        case .scanDocument: "Scan Document…"
        case .files: "Attachment…"
        case .linkToNote: "Link to Note…"
        case .table: "Table"
        case .base: "Base…"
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
    static var insertMenuTitlesReplacedOnThePhone: Set<String> { Set(allCases.flatMap { entry in [entry.title, entry.desktopInsertMenuTitle] }) }
}

#if canImport(UIKit)
import UIKit

/// The menu of the iPhone's keyboard bar's Attach button (`PhoneKeyboardBar`).
@MainActor
enum NoteAddMenuButton {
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
