/**
 * File: SidebarSearchFallbacks.swift
 * ----------------------------------
 * Layer: UI
 * Description: The iPad sidebar's search field and its suggestions as iOS 27 shows them, on iOS 26: the field stays while
 *              the list is scrolled, and the suggestions have the sidebar to themselves.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

#if canImport(UIKit)
import SwiftUI

extension SearchFieldPlacement {
    /// The sidebar's place for its search field. Before iOS 27 the iPad's field scrolled away with the list, so a sidebar
    /// opened on a file far down had no search at all.
    static func sidebarKeptInView(isPhoneList: Bool) -> SearchFieldPlacement {
        if #available(iOS 27, *) { return .sidebar }
        return isPhoneList ? .sidebar : .navigationBarDrawer(displayMode: .always)
    }
}

extension View {
    /// The sidebar's list, unseen while the search's suggestions are over them: before iOS 27 the system draws the
    /// iPad's suggestions with nothing behind them, over the rows.
    @ViewBuilder func hiddenBehindSearchSuggestions(_ showsSuggestions: Bool) -> some View {
        if #available(iOS 27, *) { self } else { opacity(showsSuggestions ? 0 : 1) }
    }
}
#endif
