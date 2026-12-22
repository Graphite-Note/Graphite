/**
 * File: LibraryTileNameField.swift
 * --------------------------------
 * Layer: UI
 * Description: Renaming a library tile in place, as the Finder renames an icon: Return on a highlighted tile, File ›
 *              Rename… and the tile's Rename… put its name in a field under the picture, with the file tree's rules.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import SwiftUI
import GraphiteCore

/// The library's side of naming in place: File › Rename… and a tile's Rename… rename a tile of the folder shown in its
/// caption, as the file tree renames in its row (`FileTreeNaming`); the workspace shows its sheet for anything else.
@MainActor @Observable final class LibraryTileNaming: FileTreeNaming {
    /// The tile whose name is a field, nil while none is renamed.
    var renamingPath: VaultPath?
    /// The tiles of the folder shown, which the library sets as it appears.
    @ObservationIgnored var listedPaths: () -> [VaultPath] = { [] }

    func beginNaming(_ request: FileTreeNamingRequest) -> Bool {
        guard case .rename(let path) = request, listedPaths().contains(path) else { return false }
        renamingPath = path
        return true
    }

    var canNameInRows: Bool { !listedPaths().isEmpty }

    /// Ends a rename whose tile is no longer listed: another folder shows, or the file went meanwhile. Its field left with
    /// the tile and says nothing, and the grid's keys would keep waiting for it.
    func keepListed(_ orderedPaths: [VaultPath]) {
        if let renamingPath, !orderedPaths.contains(renamingPath) { self.renamingPath = nil }
    }
}

extension LibraryTileNaming {
    /// The field that renames `entry` in its tile, with the names of its folder's other items. `rename` renames the item;
    /// `ended` is told the item's path after the rename, nil when the field ended without one.
    func renaming(of entry: VaultEntry, namesInFolder: [String], rename: @escaping (VaultPath, String) -> Void,
                  ended: @escaping (VaultPath?) -> Void) -> LibraryTileRenaming {
        let draft = FileTreeNameDraft(subject: .existingItem(entry.path, isFolder: entry.isDirectory), namesInFolder: namesInFolder)
        return LibraryTileRenaming(draft: draft) { [weak self] outcome in
            self?.renamingPath = nil
            guard case .rename(let path, let name) = outcome else { return ended(nil) }
            rename(path, name)
            let fileExtension = (path.name as NSString).pathExtension
            let fileName = entry.isDirectory || fileExtension.isEmpty ? name : name + "." + fileExtension
            ended(try? path.parent.appending(fileName)) // A name the store refuses leaves no path.
        }
    }
}

/// What renaming a tile in place needs: the name's rules and what the field's end asks for.
struct LibraryTileRenaming {
    let draft: FileTreeNameDraft
    let finish: (FileTreeNamingOutcome) -> Void
}

/// The tile's name as a field, its text selected: Return renames, Escape keeps the name, a click elsewhere keeps a usable
/// name, as the file tree's row does (`FileTreeNameDraft`). A name that cannot be used says why under the field.
struct LibraryTileNameField: View {
    let renaming: LibraryTileRenaming
    @State private var text = ""
    @State private var textSelection: TextSelection?
    @State private var hasEnded = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 1) {
                TextField("Name", text: $text, selection: $textSelection)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .font(.subheadline)
                    .literalTextEntry()
                    .focused($isFocused)
                    .onSubmit { end(.returnKey) }
                    .onFieldKeyPress(.escape) {
                        end(.escapeKey)
                        return .handled
                    }
                    .accessibilityLabel("Name")
                // A file keeps its extension, drawn muted after the field as the file tree's row draws it.
                if let suffix = renaming.draft.keptExtensionSuffix {
                    Text(suffix).font(.subheadline).foregroundStyle(.secondary).fixedSize()
                }
            }
            if let problem = renaming.draft.problem(typed: text) {
                Text(problem)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .task {
            text = renaming.draft.initialText
            // Focused once the field is in the window: asked for as it appears, the grid kept the keyboard.
            await Task.yield()
            isFocused = true
            textSelection = TextSelection(range: text.startIndex..<text.endIndex)
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { end(.focusLeft) }
        }
    }

    private func end(_ ending: FileTreeNamingEnd) {
        guard !hasEnded, let outcome = renaming.draft.outcome(typed: text, endedBy: ending) else { return }
        hasEnded = true
        renaming.finish(outcome)
    }
}
