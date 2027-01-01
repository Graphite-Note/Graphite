/**
 * File: LibraryTileNameField.swift
 * --------------------------------
 * Layer: UI
 * Description: Renaming a library tile in place, as the Finder renames an icon: Return on a highlighted tile, File ›
 *              Rename… and the tile's Rename… put its name in a field under the picture, with the file tree's rules.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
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
    /// Ends the open field as a click elsewhere does, with the name typed in it so far.
    @ObservationIgnored private var leaveField: (() -> Void)?
    /// Renaming the tile named last.
    @ObservationIgnored private var workOfLatestNaming: Task<Void, Never>?

    func beginNaming(_ request: FileTreeNamingRequest) -> Bool {
        guard case .rename(let path) = request, listedPaths().contains(path) else { return false }
        // A name typed for another tile is kept, as when its field is left by a click elsewhere.
        if path != renamingPath { leaveField?() }
        renamingPath = path
        return true
    }

    func keepNameBeingTyped() async {
        leaveField?()
        await workOfLatestNaming?.value
    }

    var canNameInRows: Bool { !listedPaths().isEmpty }

    /// Ends a rename whose tile is no longer listed: another folder shows, or the file went meanwhile. Its field left with
    /// the tile and says nothing, and the grid's keys would keep waiting for it.
    func keepListed(_ orderedPaths: [VaultPath]) {
        guard let renamingPath, !orderedPaths.contains(renamingPath) else { return }
        self.renamingPath = nil
        leaveField = nil
    }
}

extension LibraryTileNaming {
    /// The field that renames `entry` in its tile, with the names of its folder's other items. `rename` renames the item;
    /// `ended` is told the item's path after the rename, nil when the field ended without one.
    func renaming(of entry: VaultEntry, namesInFolder: [String], rename: @escaping (VaultPath, String) async -> Void,
                  ended: @escaping (VaultPath?) -> Void) -> LibraryTileRenaming {
        let draft = FileTreeNameDraft(subject: .existingItem(entry.path, isFolder: entry.isDirectory), namesInFolder: namesInFolder)
        let finish = { [weak self] (outcome: FileTreeNamingOutcome) in
            // The field says so once more as it goes, after its name was kept for it.
            guard let self, renamingPath == entry.path else { return }
            renamingPath = nil
            leaveField = nil
            guard case .rename(let path, let name) = outcome else { return ended(nil) }
            workOfLatestNaming = Task { await rename(path, name) }
            let fileExtension = (path.name as NSString).pathExtension
            let fileName = entry.isDirectory || fileExtension.isEmpty ? name : name + "." + fileExtension
            ended(try? path.parent.appending(fileName)) // A name the store refuses leaves no path.
        }
        return LibraryTileRenaming(draft: draft, typedNameDidChange: { [weak self] typed in
            self?.leaveField = { finish(draft.outcome(typed: typed, endedBy: .focusLeft) ?? .cancel) }
        }, finish: finish)
    }
}

/// What renaming a tile in place needs: the name's rules and what the field's end asks for.
struct LibraryTileRenaming {
    let draft: FileTreeNameDraft
    /// Told the name as it is typed, which is kept when the field goes before it is left, as with its vault.
    let typedNameDidChange: (String) -> Void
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
                    #if os(macOS)
                    // The command Escape becomes: the key itself SwiftUI offers to the grid's keyboard alone, whose tiles are AppKit views.
                    .onExitCommand { end(.escapeKey) }
                    #endif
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
        .onChange(of: text) { _, typed in renaming.typedNameDidChange(typed) }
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
