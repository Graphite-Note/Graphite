/**
 * File: ToolbarFallbacks.swift
 * ----------------------------
 * Layer: UI
 * Description: Toolbar parts the system has only from iOS 27 and macOS 26.1, with what iOS 26 and macOS 26.0 show instead:
 *              the More commands, items kept in view when the bar is narrow, and items folded first.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI

extension ToolbarContent {
    /// Kept in view when the bar is narrow, where the system can (iOS 27, macOS 26.1); earlier
    /// systems fold it like any other item.
    @ToolbarContentBuilder func keptInViewWhenNarrow() -> some ToolbarContent {
        if #available(iOS 27, macOS 26.1, *) {
            visibilityPriority(.high)
        } else {
            self
        }
    }

    /// Folded into the overflow menu (») before the bar's other items when the bar is narrow, where the system can.
    @ToolbarContentBuilder func foldedFirstWhenNarrow() -> some ToolbarContent {
        if #available(iOS 27, macOS 26.1, *) {
            visibilityPriority(.low)
        } else {
            self
        }
    }
}

#if os(iOS)
/// The bar's More commands: in the system's overflow menu (•••), which also takes the items a narrow bar has no room
/// for, and before iOS 27 in a More button of the bar's own.
struct MoreToolbarMenu<Items: View>: ToolbarContent {
    @ViewBuilder let items: () -> Items

    var body: some ToolbarContent {
        if #available(iOS 27, *) {
            ToolbarOverflowMenu { items() }
        } else {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") { items() }.tint(.primary)
            }
        }
    }
}
#endif
