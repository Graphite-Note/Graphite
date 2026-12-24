/**
 * File: PhoneBackButton.swift
 * ---------------------------
 * Layer: UI
 * Description: The iPhone's Back and Home in a document's navigation bar: Back goes to the previous note of the tab's
 *              history and its long press lists the way back and forward; Home brings the file list to the front at
 *              the vault's root, and its long press offers Show in File List, the note's place in the list.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
import SwiftUI

/// Where the phone's Back goes: the previous note of the tab's history, one step, as a browser's Back does, whether the
/// note in front was opened from the file list, a link or Find (decided 2026-12-04: "back is just the previous note").
/// The file list is Home's (`PhoneHomeButton`). With no previous note there is no Back: nil.
struct PhoneBackTarget: Equatable {
    let previousNote: VaultPath

    init?(history: NavigationHistory) {
        guard let previousNote = history.entry(steps: -1) else { return nil }
        self.previousNote = previousNote
    }

    /// The name Back shows: the previous note's.
    func title(displayName: (VaultPath) -> String) -> String { displayName(previousNote) }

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

/// The back button's menu, as the system's Back lists the way back on a long press: the documents Back goes back
/// through, the nearest first, then those ahead of the one shown under "Forward". At most `limit` each way, as a menu
/// longer than a phone's screen would scroll. The file list is Home's, so the menu has no row for it.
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
}

#if canImport(UIKit)
/// What the phone's Back and Home ask of the window.
struct PhoneBackActions {
    /// Moves that many steps in the tab's history (back when negative).
    let moveInHistory: (Int) -> Void
    /// Home: brings the file list to the front at the vault's root and closes the file once the list is there
    /// (`WorkspaceModel.showVaultRootForPhoneHome`, HUNT-401), as going back to a list leaves the page that was on it.
    let goHome: () -> Void
    /// Home's Show in File List: the list in front with the note's folders open and its row in view, the note kept open
    /// (`WorkspaceModel.revealCurrentFile`).
    let showInFileList: () -> Void
}

/// The phone's Back: a tap goes to the previous note, a long press lists the way back and forward, as the system's Back
/// does. Where the bar has room it names the previous note ("‹ Restaurants"). Upright and at accessibility text sizes
/// the bar has no room for the name beside Home, the title and the view buttons, so Back is the chevron alone
/// (`showsName`).
struct PhoneBackButton: View {
    let target: PhoneBackTarget
    let menu: PhoneHistoryMenuContent
    let displayName: (VaultPath) -> String
    let actions: PhoneBackActions
    /// The width of the window's document column, which decides whether the name fits beside the bar's other items.
    var columnWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.sideBarsEdge) private var sideBarsEdge

    /// The side of each button's touch area.
    static let side: CGFloat = 44
    /// The longest name Back shows before it truncates, so the title keeps its room.
    static let longestNameWidth: CGFloat = 160
    /// The narrowest column whose bar has room for the name beside Home, the title and the view buttons: a phone held
    /// sideways. Upright, even a 402-point-wide phone sent the view buttons into ••• and dropped the word count once
    /// Back named "Restaurants" beside a Files button (checked 2026-12-01), so Back is the chevron alone there and
    /// names the note to VoiceOver and in its long press.
    static let narrowestColumnShowingName: CGFloat = 560

    /// Whether Back names the note it goes to, or shows the chevron alone.
    static func showsName(columnWidth: CGFloat, isAccessibilityTextSize: Bool) -> Bool {
        !isAccessibilityTextSize && columnWidth >= narrowestColumnShowingName
    }

    var body: some View {
        Menu {
            ForEach(menu.backEntries) { entry in
                Button(entry.title, systemImage: entry.systemImage) { PhoneBackButton.act { actions.moveInHistory(entry.steps) } }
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
            PhoneBackButton.act { actions.moveInHistory(-1) }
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
        if sideBarsEdge != nil {
            // A title and a symbol, the one kind of label the system stands in its side column; Back drawn as a view of its
            // own kept a row above the note for itself.
            Label("Back", systemImage: "chevron.backward").labelStyle(.iconOnly)
        } else if Self.showsName(columnWidth: columnWidth, isAccessibilityTextSize: dynamicTypeSize.isAccessibilitySize) {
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

    /// Ends typing, then acts on the next turn of the main queue: the keyboard leaving in the middle of the change left
    /// the note on screen while the split view had gone back to the list (iPhone review, 2026-12-01).
    static func act(_ action: @escaping () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.async(execute: action)
    }
}

/// The phone's Home, beside Back: the file list at the vault's root, wherever the note in front was reached from, its
/// folders closed. A long press offers Show in File List, which shows the note in its folders instead, as Back's long
/// press lists the way back (chosen 2026-12-07 over the note's title, which the phone's bar does not show and whose
/// long press in the note selects text). The house alone, as the bar has no room for a word beside Back, the title and
/// the view buttons.
struct PhoneHomeButton: View {
    let actions: PhoneBackActions

    var body: some View {
        Menu {
            Button("Show in File List", systemImage: "list.bullet.indent") { PhoneBackButton.act(actions.showInFileList) }
        } label: {
            Label("Home", systemImage: "house")
        } primaryAction: {
            PhoneBackButton.act(actions.goHome)
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: PhoneBackButton.side, minHeight: PhoneBackButton.side)
        .contentShape(Rectangle())
        .tint(.primary)
        .accessibilityLabel("Home")
        // Its long press shows its menu, so it keeps that and gets the hint alone.
        .explained(.home, showsOnLongPress: false)
        .accessibilityIdentifier("phoneHomeButton")
    }
}

/// The phone's navigation bar leads with its own Back and Home in place of the system's back button, which could only
/// go to the file list, and the column's swipe from the left edge goes Home (`PhoneBackSwipe`). The note's column is the
/// one detail column of the collapsed split view, with one editor per tab, so a followed link shows in the same column
/// rather than being pushed as a page of its own: Back walks the tab's history, and Home takes the stack back to the
/// file list. Applied in every width, with `isEnabled` false outside the iPhone, so the document's views are never built
/// again when it changes.
struct PhoneBackNavigationBar: ViewModifier {
    let isEnabled: Bool
    let history: NavigationHistory
    let displayName: (VaultPath) -> String
    let actions: PhoneBackActions
    /// The file list's picture under the swipe, taken by the list itself (`PhoneFileListPicture`).
    let fileListSnapshot: PhoneFileListSnapshot
    @State private var columnWidth: CGFloat = 0

    func body(content: Content) -> some View {
        let target = PhoneBackTarget(history: history)
        content
            .onGeometryChange(for: CGFloat.self, of: { geometry in geometry.size.width }) { width in columnWidth = width }
            .navigationBarBackButtonHidden(isEnabled)
            .toolbar {
                if isEnabled {
                    if let target {
                        ToolbarItem(placement: .topBarLeading) {
                            PhoneBackButton(target: target, menu: PhoneHistoryMenuContent(history: history, title: displayName),
                                            displayName: displayName, actions: actions, columnWidth: columnWidth)
                        }
                        .keptInViewWhenNarrow()
                    }
                    ToolbarItem(placement: .topBarLeading) { PhoneHomeButton(actions: actions) }
                        .keptInViewWhenNarrow()
                }
            }
            .background {
                if isEnabled { PhoneBackSwipe(fileListSnapshot: fileListSnapshot, goHome: actions.goHome) }
            }
    }
}
#endif
