/**
 * File: LinkMenuEntry.swift
 * -------------------------
 * Layer: UI
 * Description: The entries of the menu a long press or a right click on a link to a note shows: Open and Open in New Tab
 *              on the phone, with Open to the Right on the iPad, which shows a split, and on the Mac, as in Obsidian, Open Link,
 *              Open in New Tab, Open to the Right and Open in New Window, in Live Preview and in the reading view.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import Foundation

/// The entries of a link's menu, in order.
enum LinkMenuEntry: CaseIterable {
    case open, openInNewTab, openToTheRight, openInNewWindow

    var title: String {
        switch self {
        case .open: Self.openTitle
        case .openInNewTab: VaultEntryAction.openInNewTab.title(otherSideTitle: "")
        case .openToTheRight: "Open to the Right"
        case .openInNewWindow: "Open in New Window"
        }
    }

    /// Obsidian's Mac menu says Open Link; the iPad's and the phone's menus, on a link they show, say Open.
    private static var openTitle: String {
        #if os(macOS)
        "Open Link"
        #else
        "Open"
        #endif
    }

    var systemImage: String {
        switch self {
        case .open: "arrow.up.forward.square"
        case .openInNewTab: VaultEntryAction.openInNewTab.systemImage
        case .openToTheRight: VaultEntryAction.openOnOtherSide.systemImage
        case .openInNewWindow: "macwindow.badge.plus"
        }
    }

    /// Where the link opens: the tab in use, a new tab, the other side of the split, or a window of its own.
    var placement: TabPlacement {
        switch self {
        case .open: .currentTab
        case .openInNewTab: .newTab
        case .openToTheRight: .otherGroup
        case .openInNewWindow: .newWindow
        }
    }

    /// The entries a device offers. A phone shows no split, so Open to the Right would send the note to a side nobody sees
    /// (`WorkspaceModel.offersOtherSide`); the Mac's menu, as Obsidian's, also offers a window of its own.
    static func entries(offersOtherSide: Bool, offersNewWindow: Bool = false) -> [LinkMenuEntry] {
        allCases.filter { entry in
            switch entry {
            case .open, .openInNewTab: true
            case .openToTheRight: offersOtherSide
            case .openInNewWindow: offersNewWindow
            }
        }
    }
}
