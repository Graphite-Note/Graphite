/**
 * File: TabLayoutFileTabs.swift
 * -----------------------------
 * Layer: Core
 * Description: Which tabs show a file: at most one on each side of a split, the focused side's first.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */

import Foundation

extension TabLayout {
    /// The tab showing `path`, if one does: on the focused side first, as the side the person is using.
    public func tabID(showing path: VaultPath) -> UUID? {
        tabID(showing: path, inGroup: focusedGroupID) ?? allTabs.first { tab in tab.path == path }?.id
    }

    /// The tab of the group `groupID` showing `path`, if one does.
    public func tabID(showing path: VaultPath, inGroup groupID: UUID) -> UUID? {
        groups.first { group in group.id == groupID }?.tabs.first { tab in tab.path == path }?.id
    }

    /// Every tab showing `path`: one per side at most.
    public func tabIDs(showing path: VaultPath) -> [UUID] {
        allTabs.filter { tab in tab.path == path }.map(\.id)
    }
}
