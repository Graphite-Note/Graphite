/**
 * File: ToolbarFallbacks.swift
 * ----------------------------
 * Layer: UI
 * Description: Items kept in view when the bar is narrow, and items folded first, which macOS has only from 26.1:
 *              macOS 26.0 folds them like any other item.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import SwiftUI

extension ToolbarContent {
    /// Kept in view when the bar is narrow, where the system can (iOS 27, macOS 26.1); macOS 26.0
    /// folds it like any other item.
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
