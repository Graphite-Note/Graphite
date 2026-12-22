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

    /// Whether the file can show on both sides at once: a note or a PDF, whose two views share one open document.
    public static func opensOnBothSides(_ path: VaultPath) -> Bool {
        switch DocumentKind(path: path) {
        case .markdown, .pdf: true
        case .image, .media, .base, .canvas, .other: false
        }
    }

    /// Whether a closed tab's file is open again where Reopen Closed Tab would open it: on the focused side, or on
    /// either for a file that shows once. A note still open on the other side can be opened again here.
    func isOpenWhereReopened(_ path: VaultPath) -> Bool {
        if Self.opensOnBothSides(path) { return tabID(showing: path, inGroup: focusedGroupID) != nil }
        return tabID(showing: path) != nil
    }

    /// Every tab showing `path`: one per side at most.
    public func tabIDs(showing path: VaultPath) -> [UUID] {
        allTabs.filter { tab in tab.path == path }.map(\.id)
    }
}
