/**
 * File: PhoneBackButton.swift
 * ---------------------------
 * Layer: UI
 * Description: The iPhone's Back in a document's navigation bar: it goes back where the person came from, as the
 *              system's Back does: to the note a link was followed from, or to the file list from the note opened
 *              there, and its long press lists the way back.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 03/12/2026
 */

import Foundation
import GraphiteCore
import SwiftUI

/// Where the phone's Back goes: back where the person came from, as the system's Back does (decided 2026-12-03, in
/// place of the browser's Back with a Files button beside it chosen 2026-12-01). From a note opened by a link or Find
/// it is the note before; from the note opened while the file list was in front, the file list, even when the tab's
/// history holds notes from before (`NavigationHistory.stepsBackToFileListOpening`).
enum PhoneBackTarget: Equatable {
    case previousNote(VaultPath)
    case fileList

    init(history: NavigationHistory) {
        if history.stepsBackToFileListOpening > 0, let previous = history.entry(steps: -1) {
            self = .previousNote(previous)
        } else {
            self = .fileList
        }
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

/// The back button's menu, as the system's Back lists the way back on a long press: the documents Back goes back
/// through, the nearest first, then the file list, then those ahead of the one shown under "Forward". At most `limit`
/// each way, as a menu longer than a phone's screen would scroll.
struct PhoneHistoryMenuContent: Equatable {
    let backEntries: [PhoneHistoryMenuEntry]
    let forwardEntries: [PhoneHistoryMenuEntry]

    static let limit = 12

    init(history: NavigationHistory, title: (VaultPath) -> String) {
        func entry(_ step: (steps: Int, path: VaultPath)) -> PhoneHistoryMenuEntry {
            PhoneHistoryMenuEntry(steps: step.steps, title: title(step.path), systemImage: DocumentKind(path: step.path).systemImage)
        }
        backEntries = history.backEntries(limit: min(Self.limit, history.stepsBackToFileListOpening)).map(entry)
        forwardEntries = history.forwardEntries(limit: Self.limit).map(entry)
    }

    var isEmpty: Bool { backEntries.isEmpty && forwardEntries.isEmpty }

    /// The rows before Forward: the earlier notes, the nearest first, then Files, which is always there.
    var backItems: [PhoneBackMenuItem] { backEntries.map(PhoneBackMenuItem.note) + [.files] }
}

#if canImport(UIKit)
/// What the phone's Back asks of the window.
struct PhoneBackActions {
    /// Moves that many steps in the tab's history (back when negative).
    let moveInHistory: (Int) -> Void
    /// Back to the file list, from the note opened there or from the menu's Files: brings the list to the front and
    /// closes the file once it is there (`WorkspaceModel.leaveDocumentForFileList`, HUNT-401), as going back to a list
    /// leaves the page that was on it.
    let leaveForFileList: () -> Void
}

/// The phone's Back: a tap goes to `target`, a long press lists the way back, as the system's Back does. Where the bar
/// has room it names the previous note ("‹ Restaurants"); going to the file list it is the chevron alone. Upright and at
/// accessibility text sizes the bar has no room for the name beside the title and the view buttons, so Back is the
/// chevron alone (`showsName`).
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
                case .files: Button("Files", systemImage: "folder") { PhoneBackButton.act(actions.leaveForFileList) }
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
        // over the button beside it.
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

/// The phone's navigation bar leads with its own Back in place of the system's back button, which could only go to the
/// file list, and the column swipes back as Back goes (`PhoneBackSwipe`). The note's column is the one detail column
/// of the collapsed split view, with one editor per tab, so a followed link shows in the same column rather than
/// being pushed as a page of its own: Back walks the tab's history down to the note opened from the list, then goes
/// to the list, as the system's Back would through pushed pages. Applied in every width, with `isEnabled` false
/// outside the iPhone, so the document's views are never built again when it changes.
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
                    ToolbarItem(placement: .topBarLeading) {
                        PhoneBackButton(target: target, menu: PhoneHistoryMenuContent(history: history, title: displayName),
                                        displayName: displayName, actions: actions, columnWidth: columnWidth)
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
#endif
