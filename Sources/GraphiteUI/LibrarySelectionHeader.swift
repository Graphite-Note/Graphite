/**
 * File: LibrarySelectionHeader.swift
 * ----------------------------------
 * Layer: UI
 * Description: The library's top row while several tiles are chosen, and the menu of what can be done with all of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

import SwiftUI

/// What the selection bar offers for the tiles chosen.
struct LibrarySelectionBarContent {
    let chosenCount: Int
    let hasChosenAll: Bool
    /// Whether files are chosen, and no folder, which cannot be shared.
    let canShare: Bool

    /// Why the chosen tiles cannot be shared; nil when they can.
    var shareUnavailableReason: String? {
        guard !canShare else { return nil }
        return chosenCount == 0 ? "Choose files to share." : "Folders cannot be shared. Choose files only."
    }
}

/// What the selection bar does.
struct LibrarySelectionBarActions {
    let toggleSelectAll: () -> Void
    let share: () -> Void
    let duplicate: () -> Void
    let move: () -> Void
    let delete: () -> Void
    let done: () -> Void
}

/// The library's top row while several tiles are chosen: how many, then Select All, Share,
/// Duplicate, Move, Delete and Done in the place of the view options, so it takes no row of its
/// own. A narrow window folds the four actions into one menu.
struct LibrarySelectionHeader: View {
    let content: LibrarySelectionBarContent
    let actions: LibrarySelectionBarActions
    let usesMenu: Bool

    // On the Mac the grid answers ⌘A and Escape itself while it has the keyboard (`LibraryGridKeyboard`): a button's shortcut
    // is asked before the text field being typed in, and took both keys from a tile's name, a palette and the sidebar's search.
    #if os(macOS)
    private static let selectAllShortcut: KeyboardShortcut? = nil
    private static let doneShortcut: KeyboardShortcut? = nil
    #else
    private static let selectAllShortcut: KeyboardShortcut? = KeyboardShortcut("a", modifiers: .command)
    private static let doneShortcut: KeyboardShortcut? = KeyboardShortcut(.escape, modifiers: [])
    #endif

    private var title: String {
        switch content.chosenCount {
        case 0: "Select Items"
        case 1: "1 Selected"
        default: "\(content.chosenCount) Selected"
        }
    }

    var body: some View {
        // The title shares the row with the actions while they fit; at large text sizes it takes a row of its own.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                titleText(lineLimit: 1).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                controls
            }
            VStack(alignment: .leading, spacing: 0) {
                titleText(lineLimit: 2)
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    controls
                }
            }
        }
        .font(.title3)
        .buttonStyle(.borderless)
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
    }

    private func titleText(lineLimit: Int) -> some View {
        Text(title)
            .font(.title2.weight(.bold))
            .lineLimit(lineLimit)
            .contentTransition(.numericText(value: Double(content.chosenCount)))
            .animation(GraphiteMotion.animation(for: .control), value: content.chosenCount)
            .accessibilityAddTraits(.isHeader)
    }

    /// The symbols keep a size a finger can hit; only the title follows the text size beyond that.
    private var controls: some View {
        HStack(spacing: 4) {
            if usesMenu { actionsMenu } else { actionButtons }
            Button("Done", action: actions.done)
                .fontWeight(.semibold)
                .frame(minHeight: GraphiteChrome.minimumTarget)
                .keyboardShortcut(Self.doneShortcut)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var selectAllTitle: String { content.hasChosenAll ? "Deselect All" : "Select All" }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            Button(selectAllTitle, action: actions.toggleSelectAll)
                .font(.body)
                .keyboardShortcut(Self.selectAllShortcut)
                .padding(.horizontal, 8)
                .frame(minHeight: GraphiteChrome.minimumTarget)
            shareControl.labelStyle(.iconOnly).frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                .help("Share")
            Button(VaultEntryAction.copyTitle, systemImage: "plus.square.on.square", action: actions.duplicate)
                .help(VaultEntryAction.copyTitle)
                .labelStyle(.iconOnly).frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                .disabled(content.chosenCount == 0)
            Button("Move to…", systemImage: "folder", action: actions.move)
                .help("Move to…")
                .labelStyle(.iconOnly).frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                .disabled(content.chosenCount == 0)
            Button("Delete", systemImage: "trash", role: .destructive, action: actions.delete)
                .help("Delete")
                .labelStyle(.iconOnly).frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget)
                .disabled(content.chosenCount == 0)
        }
    }

    private var shareControl: LibrarySelectionShareButton { LibrarySelectionShareButton(content: content, share: actions.share) }

    private var actionsMenu: some View {
        Menu {
            Button(selectAllTitle, systemImage: "checkmark.circle", action: actions.toggleSelectAll)
                .keyboardShortcut(Self.selectAllShortcut)
            Divider()
            LibrarySelectionMenuItems(content: content, actions: actions)
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: GraphiteChrome.minimumTarget, height: GraphiteChrome.minimumTarget).contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for the Selection")
    }
}

/// What can be done with every chosen tile: the bar's menu in a narrow window, and a chosen tile's own menu on the Mac.
struct LibrarySelectionMenuItems: View {
    let content: LibrarySelectionBarContent
    let actions: LibrarySelectionBarActions
    var deletionTitle = "Delete"

    var body: some View {
        ForEach(items) { item in VaultEntryMenuButton(item: item) }
    }

    /// The entries as values, which the Mac's grid makes a menu of AppKit's from.
    var items: [VaultEntryMenuItem] {
        let hasChosen = content.chosenCount > 0
        return [VaultEntryMenuItem(.share, "Share…", systemImage: "square.and.arrow.up", isEnabled: content.canShare,
                                   unavailableReason: content.shareUnavailableReason, perform: { actions.share() }),
                VaultEntryMenuItem(.duplicateChosen, VaultEntryAction.copyTitle, systemImage: "plus.square.on.square", isEnabled: hasChosen,
                                   perform: { actions.duplicate() }),
                VaultEntryMenuItem(.moveChosen, "Move to…", systemImage: "folder", isEnabled: hasChosen, perform: { actions.move() }),
                VaultEntryMenuItem(.deleteChosen, deletionTitle, systemImage: "trash", isDestructive: true, isEnabled: hasChosen,
                                   perform: { actions.delete() })]
    }
}

/// Share needs files: with a folder chosen it says why it is off.
private struct LibrarySelectionShareButton: View {
    let content: LibrarySelectionBarContent
    let share: () -> Void

    var body: some View {
        if let shareUnavailableReason = content.shareUnavailableReason {
            Button("Share…", systemImage: "square.and.arrow.up") {}
                .disabled(true)
                .help(shareUnavailableReason)
                .accessibilityHint(shareUnavailableReason)
        } else {
            Button("Share…", systemImage: "square.and.arrow.up", action: share)
        }
    }
}
