/**
 * File: NoteAddMenu.swift
 * -----------------------
 * Layer: UI
 * Description: The iPhone's Add menu, the first button of the bar above the keyboard: one menu of one level that opens
 *              iOS's own pickers (Photos, the camera, the document scanner, Files) and inserts a link, a table or a
 *              drawing.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/12/2026
 */

import Foundation

/// One entry of the iPhone's Add menu. Each opens a system picker or runs an insertion the
/// editor already has; none opens a submenu.
enum NoteAddMenuEntry: CaseIterable, Equatable {
    case photos, takePhoto, scanDocument, files
    case linkToNote, table, drawing

    var title: String {
        switch self {
        case .photos: "Photos"
        case .takePhoto: "Take Photo"
        case .scanDocument: "Scan Document"
        case .files: "Files"
        case .linkToNote: "Link to Note"
        case .table: "Table"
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
        let writtenIn: [NoteAddMenuEntry] = [.linkToNote, .table] + (actions.draw == nil ? [] : [.drawing])
        return [fromOutside, writtenIn].filter { section in !section.isEmpty }
    }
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
        button.accessibilityHint = "Adds photos, files, a scan, a link, a table or a drawing."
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
        switch entry {
        case .photos: actions.choosePhoto?()
        case .takePhoto: actions.takePhoto?()
        case .scanDocument: actions.scanDocument?()
        case .files: actions.attach?()
        // `[[` with the cursor inside, where the link suggestions list the vault's notes.
        case .linkToNote: run(.insertWikilink)
        case .table:
            run(.insertTable)
            inserted()
        case .drawing: run(.draw)
        }
    }
}
#endif
