/**
 * File: FileListEmptyStates.swift
 * -------------------------------
 * Layer: UI
 * Description: What the file list shows when it has nothing to list: an empty vault says so (on the phone it offers New
 *              Note), one whose folder is gone too, and on the phone a filter that matches no name offers to search
 *              inside the notes instead.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

import GraphiteCore
import SwiftUI

/// The words of the phone's file list when it lists nothing, written for someone who has never made a note.
enum FileListEmptyWords {
    static let emptyVaultTitle = "No Notes Yet"
    static let emptyVaultDetail = "Notes you make are kept here, in this vault, as ordinary files."

    static func noNameMatchesTitle(filterText: String) -> String {
        "No Names Contain “\(filterText.trimmingCharacters(in: .whitespaces))”"
    }

    static let noNameMatchesDetail = "The filter looks at the names of files and folders. Search looks inside the notes."
}

/// What the file list says beside a document when it has no file to show: that the vault is empty, or that its folder is
/// gone, thrown out in another app or on a disk taken out. "This vault is empty. Create a note…" told someone whose vault
/// was gone that it was still there.
struct EmptyVaultText: View {
    let store: VaultStore?
    /// Changes with the files listed (`WorkspaceModel.structureVersion`): the folder is looked for again.
    let listingVersion: Int
    @State private var isFolderGone = false

    var body: some View {
        Group {
            if isFolderGone {
                Text("The vault's folder is no longer where it was, so there are no files to show.")
            } else {
                Text("This vault is empty. Create a note with the \(Image(systemName: "square.and.pencil")) button.")
            }
        }
        .foregroundStyle(.secondary).wrappingInList()
        .task(id: listingVersion) { isFolderGone = await Self.isFolderGone(of: store) }
    }

    /// Off the main actor: a disk that has gone may take its time to say so.
    @concurrent
    nonisolated static func isFolderGone(of store: VaultStore?) async -> Bool {
        guard let store else { return false }
        return !FileManager.default.fileExists(atPath: store.root.path)
    }
}

/// The row of an empty vault in the phone's file list, with New Note, the button the bottom bar also has.
struct PhoneEmptyVaultRow: View {
    let newNote: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        PhoneEmptyStateRow(systemImage: "note.text", title: FileListEmptyWords.emptyVaultTitle, detail: FileListEmptyWords.emptyVaultDetail) {
            Button(action: newNote) {
                // Not a Label: the list's rows draw labels as icons alone.
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil")
                    Text("New Note")
                }
                .font(.headline)
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 20)
                .frame(height: GraphiteChrome.minimumTarget)
                .background(accent, in: Capsule())
                .contentShape(Capsule())
            }
            // Drawn by hand: a prominent bordered button in the list's row grew to the row's height and lost its words.
            .buttonStyle(.plain)
            .accessibilityIdentifier("emptyVaultNewNote")
        }
    }
}

/// The row of a filter that matches no name, with a button that searches inside the notes for the same words.
struct PhoneNoNameMatchesRow: View {
    let filterText: String
    let searchInsideNotes: () -> Void

    var body: some View {
        PhoneEmptyStateRow(systemImage: "magnifyingglass", title: FileListEmptyWords.noNameMatchesTitle(filterText: filterText),
                           detail: FileListEmptyWords.noNameMatchesDetail) {
            Button(action: searchInsideNotes) {
                Text("Search Inside Notes").padding(.horizontal, 8).frame(minHeight: GraphiteChrome.minimumTarget)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("noNameMatchesSearch")
        }
    }
}

/// A symbol, a title, a line of explanation and one button, centred in a row of the list that is not a file.
private struct PhoneEmptyStateRow<Action: View>: View {
    let systemImage: String
    let title: String
    let detail: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 40)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(GraphiteChrome.explanatoryText).multilineTextAlignment(.center)
            action().fixedSize().padding(.top, 6)
        }
        .padding(.horizontal, 24)
        .phoneEmptyStateRow()
    }
}

private extension View {
    /// A row of the list that is not a file: no selection, separator or background of its own.
    func phoneEmptyStateRow() -> some View {
        frame(maxWidth: .infinity)
            .padding(.top, 24)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .selectionDisabled()
    }
}
