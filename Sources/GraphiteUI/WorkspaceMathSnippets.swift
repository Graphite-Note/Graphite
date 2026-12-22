/**
 * File: WorkspaceMathSnippets.swift
 * ---------------------------------
 * Layer: UI
 * Description: When a window reads its vault's math snippets, and their command in the command palette.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import GraphiteCore

extension WorkspaceModel {
    /// Reads the vault's snippets, or reads them again when their files changed: as a note
    /// takes the keyboard, as the window comes to the front, and when another app changed
    /// files. With Math Snippets off nothing is looked at.
    func readMathSnippetsIfChanged() {
        guard preferences.isEnabled(.mathSnippets), store != nil else { return }
        mathSnippets.prepare()
    }

    var mathSnippetCommands: [PaletteCommand] {
        guard preferences.isEnabled(.mathSnippets) else { return [] }
        let isPaused = mathSnippets.isPaused
        let title = isPaused ? "Math snippets: Turn on again" : "Math snippets: Turn off for now"
        return [PaletteCommand(id: "pause-math-snippets", command: .pauseMathSnippets, title: title,
                               systemImage: "function") { [mathSnippets] in mathSnippets.isPaused = !isPaused }]
    }
}
