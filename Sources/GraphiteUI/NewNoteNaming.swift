/**
 * File: NewNoteNaming.swift
 * -------------------------
 * Layer: UI
 * Description: New Note, as in Notes and Obsidian: the note is made at once as "Untitled" ("Untitled 1",
 *              "Untitled 2" when taken) in the folder for new notes and opens, and its name waits to be typed with
 *              "Untitled" selected: in its inline title on the phone and the iPad, in its row of the file tree on the
 *              Mac (whose title is a label) and on an iPad with the inline title off.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore

/// Where a new note's name is typed.
enum NewNoteNaming {
    /// The name a note made by New Note starts with, as in Obsidian.
    static let untitledName = "Untitled"

    /// Where a new note's name is typed once it is made and open.
    enum Place: Equatable {
        /// Its inline title, with the cursor in it.
        case title
        /// Its row of the file tree; while the tree is not on screen, the iPad's Rename sheet, and on the Mac no place.
        case fileTreeRow
    }

    /// Where a new item of `kind` made at once is named, or nil when it is named before it is made (a notebook, a base,
    /// a canvas, a course and a note from a template keep their own sheet or list). A plain note is made and opened at
    /// once on every device: the iPad and the Mac named it in the file tree's row first and kept the note in front open
    /// meanwhile, and Return was needed before the new note showed (reported 2026-12-13, #409).
    static func place(for kind: CreationKind, device: SettingsDevice, showsInlineTitle: Bool) -> Place? {
        guard kind == .note else { return nil }
        switch device {
        case .phone: return .title
        case .pad: return showsInlineTitle ? .title : .fileTreeRow
        case .mac: return .fileTreeRow
        }
    }
}

extension WorkspaceModel {
    /// Makes "Untitled" (numbered when taken) in `directory`, else the vault's folder for new notes (the folder of the
    /// note in front when the vault says so, else the vault's top), opens it, and starts naming it at `place`. Left
    /// without a name, it stays "Untitled", as in Obsidian. Returns the note made, nil when none was.
    @discardableResult
    func createUntitledNote(in directory: VaultPath?, namedIn place: NewNoteNaming.Place = .title) async -> VaultPath? {
        let focus: NewNoteFocus = place == .title ? .title : .none
        guard let path = await createNote(named: NewNoteNaming.untitledName, in: directory, focus: focus) else { return nil }
        if place == .fileTreeRow { await requestRenameOfNewItem(path) }
        return path
    }

    /// Renames `path`, made a moment ago, in its row of the file tree once the tree lists it, which takes a few turns of
    /// the main queue after the listing. When the tree is not on screen or never lists it, the note stays "Untitled" on the
    /// Mac, with the cursor in its text, as Notes and TextEdit start a document without asking for a name first; the iPad
    /// asks in the Rename sheet.
    func requestRenameOfNewItem(_ path: VaultPath) async {
        if let fileTreeNaming, fileTreeNaming.canNameInRows {
            openFolders(above: path) // A closed folder lists no row to name.
            for _ in 0..<40 {
                if fileTreeNaming.beginNaming(.rename(path)) { return }
                do { try await clock.sleep(for: .milliseconds(25)) } catch { return } // Cancelled: nothing is named.
                guard selection == path else { return } // Another file was opened meanwhile.
            }
        }
        #if os(macOS)
        returnKeyboardToActiveNote()
        #else
        requestRename(path)
        #endif
    }
}

/// Where the cursor waits in a note just made and opened.
enum NewNoteFocus {
    /// In its text, ready to type.
    case text
    /// In its inline title, with the name selected.
    case title
    /// Nowhere: the name is typed elsewhere (the file tree's row).
    case none
}

extension MarkdownSession {
    /// Opens Live Preview, where the title can be typed in, and asks the editor to put the cursor in the title.
    func beginNamingInTitle() {
        if viewMode == .reading { viewMode = .livePreview }
        startsEditingWhenShown = false
        namesTitleWhenShown = true
    }
}
