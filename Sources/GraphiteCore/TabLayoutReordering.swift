/**
 * File: TabLayoutReordering.swift
 * -------------------------------
 * Layer: Core
 * Description: Moving a tab to the place of another, as a card dropped on another card in the iPhone's tab overview.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import Foundation

extension TabLayout {
    /// Moves a tab to the place of another, as a card dropped on another in the tab overview: before it when it came
    /// from after it, after it when it came from before it. The tab in use, and each side's active tab, stay so.
    public mutating func moveTab(_ tabID: UUID, toPlaceOf targetTabID: UUID) {
        guard tabID != targetTabID, tab(withID: tabID) != nil, let targetGroup = group(containing: targetTabID),
              let targetIndex = targetGroup.tabs.firstIndex(where: { tab in tab.id == targetTabID }) else { return }
        let focusedTabID = activeTab.id
        let activeTabIDs = groups.map(\.activeTabID)
        let sourceIndex = group(containing: tabID)?.id == targetGroup.id ? targetGroup.tabs.firstIndex { tab in tab.id == tabID } : nil
        let isFromBefore = sourceIndex.map { sourceIndex in sourceIndex < targetIndex } ?? false
        moveTab(tabID, toGroup: targetGroup.id, at: isFromBefore ? targetIndex + 1 : targetIndex)
        for activeTabID in activeTabIDs where tab(withID: activeTabID) != nil { activateWithoutFocus(tabID: activeTabID) }
        if tab(withID: focusedTabID) != nil { focus(tabID: focusedTabID) }
    }
}
