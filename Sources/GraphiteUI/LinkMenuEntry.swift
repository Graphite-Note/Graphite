/**
 * File: LinkMenuEntry.swift
 * -------------------------
 * Layer: UI
 * Description: The entries of the menu a long press on a link to a note shows: Open and Open in New Tab on the phone, with
 *              Open to the Right on the iPad, which shows a split.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import Foundation

/// The entries of a link's long-press menu, in order.
enum LinkMenuEntry: CaseIterable {
    case open, openInNewTab, openToTheRight

    var title: String {
        switch self {
        case .open: "Open"
        case .openInNewTab: VaultEntryAction.openInNewTab.title(otherSideTitle: "")
        case .openToTheRight: "Open to the Right"
        }
    }

    var systemImage: String {
        switch self {
        case .open: "arrow.up.forward.square"
        case .openInNewTab: VaultEntryAction.openInNewTab.systemImage
        case .openToTheRight: VaultEntryAction.openOnOtherSide.systemImage
        }
    }

    /// Where the link opens: the tab in use, a new tab, or the other side of the split.
    var placement: TabPlacement {
        switch self {
        case .open: .currentTab
        case .openInNewTab: .newTab
        case .openToTheRight: .otherGroup
        }
    }

    /// The entries a device offers. A phone shows no split, so Open to the Right would send the note to a side nobody sees
    /// (`WorkspaceModel.offersOtherSide`).
    static func entries(offersOtherSide: Bool) -> [LinkMenuEntry] {
        offersOtherSide ? allCases : allCases.filter { entry in entry != .openToTheRight }
    }
}
