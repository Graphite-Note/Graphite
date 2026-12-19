/**
 * File: MenuBarKeyEquivalents.swift
 * ---------------------------------
 * Layer: UI
 * Description: The shortcuts the Mac's menu bar answers, read from its items after macOS fitted them to the keyboard layout.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// The shortcuts the Mac's menu bar answers. macOS fits a menu item's key equivalent to the
/// keyboard layout (`allowsAutomaticKeyEquivalentLocalization`, on for SwiftUI's commands): on
/// Swiss French, where `[` is typed ⌥5, Back's ⌘[ becomes ⌘é. Only the menu bar's own items are
/// fitted, so the page reads them there to show the key that works.
enum MenuBarKeyEquivalents {
    /// Each item's shortcut by its title, the first item of a title winning; items without
    /// one are left out.
    @MainActor static func combinationsByTitle(in menu: NSMenu?) -> [String: KeyCombination] {
        var combinations: [String: KeyCombination] = [:]
        collect(from: menu, into: &combinations)
        return combinations
    }

    @MainActor private static func collect(from menu: NSMenu?, into combinations: inout [String: KeyCombination]) {
        for item in menu?.items ?? [] {
            if combinations[item.title] == nil,
               let combination = KeyCombination(menuItemKeyEquivalent: item.keyEquivalent, modifierMask: item.keyEquivalentModifierMask) {
                combinations[item.title] = combination
            }
            collect(from: item.submenu, into: &combinations)
        }
    }
}
#endif
