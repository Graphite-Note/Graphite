/**
 * File: PhoneBackButton.swift
 * ---------------------------
 * Layer: UI
 * Description: The iPhone's Back and Files buttons in a document's navigation bar: Back goes to the note before in the
 *              tab's history, as a browser's does, or to the file list when there is none, and its long press lists
 *              the history; Files opens the file list at any time.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 02/12/2026
 */

import Foundation
import GraphiteCore
import SwiftUI

/// Where the phone's Back goes (chosen 2026-12-01 after trying a prototype of three models): the note before the one
/// shown in the tab's history, or the file list when the note shown was the first one opened. The file list is not
/// part of the history.
enum PhoneBackTarget: Equatable {
    case previousNote(VaultPath)
    case fileList

    init(history: NavigationHistory) {
        if let previous = history.entry(steps: -1) { self = .previousNote(previous) } else { self = .fileList }
    }

    /// The name Back shows: the previous note's, or "Files".
    func title(displayName: (VaultPath) -> String) -> String {
        switch self {
        case .previousNote(let path): displayName(path)
        case .fileList: "Files"
        }
    }

    /// What VoiceOver reads for Back, which says where it goes.
    func accessibilityLabel(displayName: (VaultPath) -> String) -> String { "Back to " + title(displayName: displayName) }
}

/// One entry of the back button's menu: a document of the tab's history and how many steps away it is.
struct PhoneHistoryMenuEntry: Equatable, Identifiable {
    /// Back when negative.
    let steps: Int
    let title: String
    let systemImage: String
    var id: Int { steps }
}

/// A row of the back button's menu before its Forward section: an earlier note, or the file list after them.
enum PhoneBackMenuItem: Equatable, Identifiable {
    case note(PhoneHistoryMenuEntry)
    case files

    var id: Int {
        switch self {
        case .note(let entry): entry.steps
        case .files: 0
        }
    }
}

/// The back button's menu: the documents before the one shown, the nearest first, then the file list, then those ahead
/// of it under "Forward". At most `limit` each way, as a menu longer than a phone's screen would scroll.
struct PhoneHistoryMenuContent: Equatable {
    let backEntries: [PhoneHistoryMenuEntry]
    let forwardEntries: [PhoneHistoryMenuEntry]

    static let limit = 12

    init(history: NavigationHistory, title: (VaultPath) -> String) {
        func entry(_ step: (steps: Int, path: VaultPath)) -> PhoneHistoryMenuEntry {
            PhoneHistoryMenuEntry(steps: step.steps, title: title(step.path), systemImage: DocumentKind(path: step.path).systemImage)
        }
        backEntries = history.backEntries(limit: Self.limit).map(entry)
        forwardEntries = history.forwardEntries(limit: Self.limit).map(entry)
    }

    var isEmpty: Bool { backEntries.isEmpty && forwardEntries.isEmpty }

    /// The rows before Forward: the earlier notes, the nearest first, then Files, which is always there.
    var backItems: [PhoneBackMenuItem] { backEntries.map(PhoneBackMenuItem.note) + [.files] }
}

#if canImport(UIKit)
/// What the phone's Back and Files buttons ask of the window.
struct PhoneBackActions {
    /// Moves that many steps in the tab's history (back when negative).
    let moveInHistory: (Int) -> Void
    /// Brings the file list to the front, keeping the history.
    let showFileList: () -> Void
    /// Back from the tab's first file: brings the file list to the front and closes the file once it is there
    /// (`WorkspaceModel.leaveDocumentForFileList`, HUNT-401).
    let leaveForFileList: () -> Void
}

/// The phone's Back: a tap goes to `target`, a long press lists the history, as Safari's back button does. Where the
/// bar has room it names the previous note ("‹ Restaurants"); going to the file list it is the chevron alone, as the
/// system's Back was, since Files stands beside it. Upright and at accessibility text sizes the bar has no room for
/// the name beside Files, the title and the view buttons, so Back is the chevron alone (`showsName`).
struct PhoneBackButton: View {
    let target: PhoneBackTarget
    let menu: PhoneHistoryMenuContent
    let displayName: (VaultPath) -> String
    let actions: PhoneBackActions
    /// The width of the window's document column, which decides whether the name fits beside the bar's other items.
    var columnWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The side of each button's touch area.
    static let side: CGFloat = 44
    /// The longest name Back shows before it truncates, so the title keeps its room.
    static let longestNameWidth: CGFloat = 160
    /// The narrowest column whose bar has room for the name beside Files, the title and the view buttons: a phone
    /// held sideways. Upright, even a 402-point-wide phone sent the view buttons into ••• and dropped the word count
    /// once Back named "Restaurants" (checked 2026-12-01), so Back is the chevron alone there and names the note to
    /// VoiceOver and in its long press.
    static let narrowestColumnShowingName: CGFloat = 560

    /// Whether Back names the note it goes to, or shows the chevron alone.
    static func showsName(target: PhoneBackTarget, columnWidth: CGFloat, isAccessibilityTextSize: Bool) -> Bool {
        guard case .previousNote = target else { return false }
        return !isAccessibilityTextSize && columnWidth >= narrowestColumnShowingName
    }

    var body: some View {
        Menu {
            ForEach(menu.backItems) { item in
                switch item {
                case .note(let entry): Button(entry.title, systemImage: entry.systemImage) { PhoneBackButton.act { actions.moveInHistory(entry.steps) } }
                case .files: Button("Files", systemImage: "folder") { PhoneBackButton.act(actions.showFileList) }
                }
            }
            if !menu.forwardEntries.isEmpty {
                Section("Forward") {
                    ForEach(menu.forwardEntries) { entry in
                        Button(entry.title, systemImage: entry.systemImage) { PhoneBackButton.act { actions.moveInHistory(entry.steps) } }
                    }
                }
            }
        } label: {
            label
        } primaryAction: {
            PhoneBackButton.act(goBack)
        }
        .frame(minWidth: PhoneBackButton.side, minHeight: PhoneBackButton.side)
        .contentShape(Rectangle())
        // Its own width, the name capped at `longestNameWidth`: proposed the icon's width by the bar, the name ran
        // over Files.
        .fixedSize()
        .menuOrder(.fixed)
        .tint(.primary)
        .accessibilityLabel(target.accessibilityLabel(displayName: displayName))
        .accessibilityIdentifier("phoneBackButton")
    }

    @ViewBuilder private var label: some View {
        if Self.showsName(target: target, columnWidth: columnWidth, isAccessibilityTextSize: dynamicTypeSize.isAccessibilitySize) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.backward").fontWeight(.semibold)
                Text(target.title(displayName: displayName))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: Self.longestNameWidth, alignment: .leading)
            }
        } else {
            Image(systemName: "chevron.backward").fontWeight(.semibold)
        }
    }

    private func goBack() {
        switch target {
        case .previousNote: actions.moveInHistory(-1)
        case .fileList: actions.leaveForFileList()
        }
    }

    /// Ends typing, then acts on the next turn of the main queue: the keyboard leaving in the middle of the change left
    /// the note on screen while the split view had gone back to the list (iPhone review, 2026-12-01).
    static func act(_ action: @escaping () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.async(execute: action)
    }
}

/// The phone's navigation bar leads with its own Back and Files in place of the system's back button, which could only
/// go to the file list, and the column swipes back as Back goes (`PhoneBackSwipe`). Applied in every width, with
/// `isEnabled` false outside the iPhone, so the document's views are never built again when it changes.
struct PhoneBackNavigationBar: ViewModifier {
    let isEnabled: Bool
    let history: NavigationHistory
    let currentPath: VaultPath?
    let displayName: (VaultPath) -> String
    let actions: PhoneBackActions
    /// The pictures under the swipe, shared with the file list, which takes its own (`PhoneFileListPicture`).
    let pictures: PhoneNotePageSnapshots
    /// Moves one step back, for the swipe, which waits for the previous note to load.
    let goBack: @MainActor () async -> Void
    @State private var columnWidth: CGFloat = 0

    func body(content: Content) -> some View {
        let target = PhoneBackTarget(history: history)
        content
            .onGeometryChange(for: CGFloat.self, of: { geometry in geometry.size.width }) { width in columnWidth = width }
            .navigationBarBackButtonHidden(isEnabled)
            .toolbar {
                if isEnabled {
                    // One item, the two buttons side by side at 44 points: as two items the bar spread them over
                    // 104 points and the title's word count lost its room.
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 0) {
                            PhoneBackButton(target: target, menu: PhoneHistoryMenuContent(history: history, title: displayName),
                                            displayName: displayName, actions: actions, columnWidth: columnWidth)
                            PhoneFilesButton(showFileList: actions.showFileList)
                        }
                    }
                }
            }
            .background {
                if isEnabled {
                    PhoneBackSwipe(currentPath: currentPath, target: target, pictures: pictures,
                                   actions: PhoneBackSwipeActions(goBack: goBack, showFileList: actions.leaveForFileList))
                }
            }
    }
}

/// The phone's Files button, beside Back: the file list at any time, the history kept.
struct PhoneFilesButton: View {
    let showFileList: () -> Void

    var body: some View {
        Button("Files", systemImage: "folder") { PhoneBackButton.act(showFileList) }
            .labelStyle(.iconOnly)
            .frame(width: PhoneBackButton.side, height: PhoneBackButton.side)
            .contentShape(Rectangle())
            .tint(.primary)
            .accessibilityIdentifier("phoneFilesButton")
    }
}
#endif
