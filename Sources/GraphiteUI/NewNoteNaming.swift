/**
 * File: NewNoteNaming.swift
 * -------------------------
 * Layer: UI
 * Description: The phone's New Note, as in Notes and Obsidian: the note is made at once as "Untitled" ("Untitled 1",
 *              "Untitled 2" when taken) in the folder for new notes, opens in Live Preview, and the cursor waits in its
 *              inline title with the name selected, so a name is typed only when wanted.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import Foundation
import GraphiteCore

/// Where a new note's name is typed.
enum NewNoteNaming {
    /// The name a note made by the phone's New Note starts with, as in Obsidian.
    static let untitledName = "Untitled"

    /// Whether a new item of `kind` is made at once and named in its inline title: a plain note on the phone. A
    /// notebook, a base, a canvas, a course and a note from a template keep their own sheet or list; the iPad and the
    /// Mac keep naming new notes in the file tree's row or the New Note sheet.
    static func namesInTitle(_ kind: CreationKind, device: SettingsDevice) -> Bool {
        switch device {
        case .phone: kind == .note
        case .pad, .mac: false
        }
    }
}

extension WorkspaceModel {
    /// Makes "Untitled" (numbered when taken) in `directory`, else the vault's folder for new notes (the folder of the
    /// note in front when the vault says so, else the vault's top), and opens it with the cursor in its title. Left
    /// without a name, it stays "Untitled", as in Obsidian.
    func createUntitledNote(in directory: VaultPath?) async {
        await createNote(named: NewNoteNaming.untitledName, in: directory, namesInTitle: true)
    }
}

extension MarkdownSession {
    /// Opens Live Preview, where the title can be typed in, and asks the editor to put the cursor in the title.
    func beginNamingInTitle() {
        if viewMode == .reading { viewMode = .livePreview }
        startsEditingWhenShown = false
        namesTitleWhenShown = true
    }
}
